//! lpkg: Lumen's package manager. One command for Arch's repositories (pacman), the AUR and Flathub (flatpak).
//!
//! Run as `pacman` (the /usr/local/bin/pacman link), it shows a short notice and becomes the real pacman: see
//! shim.rs.

mod aur;
mod flatpak;
mod pacman;
mod shim;
mod sys;
mod ui;

use std::collections::HashSet;
use sys::Res;

const HELP: &str = "\
lpkg: Lumen's package manager. Arch's repositories, the AUR and Flathub, in one command.

Usage: lpkg <command> [options] [names]

Commands:
  install, i NAME…   install: from Arch's repositories when they have it, otherwise the AUR, otherwise Flathub
  remove, rm NAME…   remove packages or Flatpak apps (with what nothing else needs any more)
  update, up         update everything: Arch's repositories, AUR packages and Flatpak apps
  search, s WORD…    search all three
  info NAME          details of a package or an app
  list, ls           what's installed: from the repositories (installed on purpose), the AUR, Flathub
  clean              free space: old package downloads, AUR build folders, unused Flatpak runtimes
  help               this

Options:
  -y, --yes          don't ask, take the default answers
  --repo, --aur, --flatpak
                     only that source (for install, search, update, list); several are allowed
  -V, --version      lpkg's version

Choose the source of one name with a prefix: repo/NAME (or extra/NAME…), aur/NAME, flatpak/NAME.
Flatpak apps can be named by ID (org.mozilla.firefox) or name (firefox).

Examples:
  lpkg install firefox               Arch's firefox
  lpkg install flatpak/firefox       Flathub's
  lpkg install visual-studio-code-bin   from the AUR (built on this computer; lpkg asks first)
  lpkg search video editor
  lpkg update

lpkg asks for your password (sudo) when it needs it. Run it as yourself, not as root: AUR packages
can't be built as root. pacman still works as always; a notice about lpkg appears when you run it in a
terminal (LPKG_NO_PACMAN_NOTICE=1 turns it off).";

#[derive(Clone, Copy, PartialEq, Eq, Hash, Debug)]
enum Source {
    Repo,
    Aur,
    Flatpak,
}

struct Opts {
    yes: bool,
    only: HashSet<Source>,
    names: Vec<String>,
}

impl Opts {
    fn wants(&self, s: Source) -> bool {
        self.only.is_empty() || self.only.contains(&s)
    }
}

/// `aur/foo` → (Aur, foo); `extra/foo` stays whole (pacman reads it).
fn split_source(name: &str) -> (Option<Source>, String) {
    match name.split_once('/') {
        Some(("aur", n)) => (Some(Source::Aur), n.to_string()),
        Some(("flatpak" | "flathub", n)) => (Some(Source::Flatpak), n.to_string()),
        Some(("repo", n)) => (Some(Source::Repo), n.to_string()),
        Some((_, _)) => (Some(Source::Repo), name.to_string()),
        None => (None, name.to_string()),
    }
}

// C's signal(): lpkg | head should stop quietly when head has had enough, like other commands
extern "C" {
    fn signal(sig: i32, handler: usize) -> usize;
}

fn main() {
    // SIGPIPE back to its default (Rust ignores it, so writing to a closed pipe would panic)
    unsafe {
        signal(13, 0);
    }
    let mut argv = std::env::args();
    let arg0 = argv.next().unwrap_or_default();
    let args: Vec<String> = argv.collect();
    if arg0.rsplit('/').next() == Some("pacman") {
        std::process::exit(shim::run(args));
    }
    let code = match cli(args) {
        Ok(()) => 0,
        Err(e) => {
            ui::error(&e);
            1
        }
    };
    std::process::exit(code);
}

fn cli(args: Vec<String>) -> Res<()> {
    let mut cmd = None;
    let mut o = Opts { yes: false, only: HashSet::new(), names: Vec::new() };
    let mut rest_are_names = false;
    for a in args {
        if rest_are_names {
            o.names.push(a);
            continue;
        }
        match a.as_str() {
            "--" => rest_are_names = true,
            "-y" | "--yes" | "--noconfirm" => o.yes = true,
            "--repo" => {
                o.only.insert(Source::Repo);
            }
            "--aur" => {
                o.only.insert(Source::Aur);
            }
            "--flatpak" | "--flathub" => {
                o.only.insert(Source::Flatpak);
            }
            "-h" | "--help" => cmd = cmd.or(Some("help".to_string())),
            "-V" | "--version" => cmd = Some("version".to_string()),
            s if s.starts_with('-') => return Err(format!("unknown option {s} (see lpkg help)")),
            _ if cmd.is_none() => cmd = Some(a),
            _ => o.names.push(a),
        }
    }
    let need_names = |what: &str| -> Res<()> {
        if o.names.is_empty() {
            Err(format!("what should lpkg {what}? (lpkg {what} NAME…)"))
        } else {
            Ok(())
        }
    };
    match cmd.as_deref().unwrap_or("help") {
        "install" | "i" | "add" | "get" => {
            need_names("install")?;
            install(&o)
        }
        "remove" | "rm" | "uninstall" | "delete" => {
            need_names("remove")?;
            remove(&o)
        }
        "update" | "up" | "upgrade" | "u" => update(&o),
        "search" | "s" | "find" => {
            need_names("search")?;
            search(&o)
        }
        "info" | "show" => {
            need_names("info")?;
            info(&o)
        }
        "list" | "ls" => list(&o),
        "clean" => clean(&o),
        "help" => {
            println!("{HELP}");
            Ok(())
        }
        "version" => {
            println!("lpkg {}", env!("CARGO_PKG_VERSION"));
            Ok(())
        }
        other => Err(format!("unknown command “{other}” (see lpkg help)")),
    }
}

fn no_aur_as_root() -> Res<()> {
    if sys::is_root() {
        return Err("AUR packages can't be built as root: run lpkg as yourself (it asks for your password when it needs it)".into());
    }
    Ok(())
}

/// The Flatpak app `word` names: by ID, or else by name (asking which when several match).
fn pick_flatpak(word: &str, yes: bool) -> Option<flatpak::App> {
    if !flatpak::available() {
        return None;
    }
    let mut hits = flatpak::find(word);
    if hits.is_empty() && flatpak::looks_like_id(word) {
        // not found by search (another remote?): let flatpak look for it by ID
        return Some(flatpak::App { id: word.to_string(), name: word.to_string(), version: String::new(), remote: String::new(), desc: String::new() });
    }
    if hits.len() <= 1 || yes {
        return hits.drain(..).next();
    }
    ui::step(&format!("Several Flatpak apps are called “{word}”:"));
    for (i, a) in hits.iter().enumerate() {
        println!("   {}  {} {}  {}", ui::paint(ui::BOLD, &(i + 1).to_string()), ui::paint(ui::GREEN, &a.id), a.version, ui::paint(ui::DIM, &a.desc));
    }
    let n: usize = ui::read_line("   Which one? (number, nothing for none) ").parse().ok()?;
    hits.get(n.checked_sub(1)?).cloned()
}

fn install(o: &Opts) -> Res<()> {
    if o.wants(Source::Repo) {
        pacman::ensure_synced()?;
    }
    let mut repo: Vec<String> = Vec::new();
    let mut aur_names: Vec<String> = Vec::new();
    let mut apps: Vec<flatpak::App> = Vec::new();
    for raw in &o.names {
        let (src, name) = split_source(raw);
        let src = src.or_else(|| (o.only.len() == 1).then(|| *o.only.iter().next().unwrap()));
        match src {
            Some(Source::Repo) => repo.push(name),
            Some(Source::Aur) => aur_names.push(name),
            Some(Source::Flatpak) => match pick_flatpak(&name, o.yes) {
                Some(a) => apps.push(a),
                None => return Err(format!("no Flatpak app called “{name}” (try: lpkg search --flatpak {name})")),
            },
            None => {
                if o.wants(Source::Repo) && pacman::in_repos(&name) {
                    repo.push(name);
                } else if o.wants(Source::Aur) && aur::info_one(&name).ok().flatten().is_some() {
                    aur_names.push(name);
                } else if let Some(a) = o.wants(Source::Flatpak).then(|| pick_flatpak(&name, o.yes)).flatten() {
                    apps.push(a);
                } else {
                    return Err(format!("nothing called “{name}” in Arch's repositories, the AUR or Flathub (try: lpkg search {name})"));
                }
            }
        }
    }

    if !repo.is_empty() {
        ui::step(&format!("From Arch's repositories: {}", repo.join(" ")));
        pacman::install(&repo, o.yes)?;
    }
    if !aur_names.is_empty() {
        no_aur_as_root()?;
        let pkgs = aur::info(&aur_names)?;
        if let Some(missing) = aur_names.iter().find(|n| !pkgs.iter().any(|p| &p.name == *n)) {
            return Err(format!("the AUR has no package called “{missing}”"));
        }
        let plan = aur::resolve(&pkgs)?;
        match aur::confirm(&plan, o.yes)? {
            Some(dirs) => aur::build_and_install(&plan, &dirs, o.yes)?,
            None => ui::note("Nothing built from the AUR."),
        }
    }
    for a in &apps {
        ui::step(&format!("From Flathub: {}{}", a.name, if a.name != a.id { format!(" ({})", a.id) } else { String::new() }));
        flatpak::install(a, o.yes)?;
    }
    Ok(())
}

fn remove(o: &Opts) -> Res<()> {
    let mut pkgs = Vec::new();
    let mut apps = Vec::new();
    let installed_apps = flatpak::installed();
    for raw in &o.names {
        let (src, name) = split_source(raw);
        let as_pkg = src != Some(Source::Flatpak) && pacman::is_installed(&name);
        if as_pkg {
            pkgs.push(name);
        } else if let Some(a) = (src.is_none() || src == Some(Source::Flatpak))
            .then(|| installed_apps.iter().find(|a| flatpak::names(a, &name)))
            .flatten()
        {
            apps.push(a.id.clone());
        } else {
            return Err(format!("“{name}” isn't installed (lpkg list shows what is)"));
        }
    }
    if !pkgs.is_empty() {
        ui::step(&format!("Removing packages: {}", pkgs.join(" ")));
        pacman::remove(&pkgs, o.yes)?;
    }
    for id in &apps {
        ui::step(&format!("Removing the Flatpak app {id}"));
        flatpak::uninstall(id, o.yes)?;
    }
    Ok(())
}

/// Lumen's own packages: from Lumen's repository, not the AUR, even when that repository isn't set up yet
fn lumens_own(name: &str) -> bool {
    matches!(name, "lpkg" | "liquid-desktop-git" | "lumen-installer") || name.starts_with("linux-lumen")
}

fn update(o: &Opts) -> Res<()> {
    if o.wants(Source::Repo) {
        ui::step("Arch's repositories");
        pacman::upgrade(o.yes)?;
    }
    if o.wants(Source::Aur) {
        let foreign: Vec<(String, String)> = pacman::foreign().into_iter().filter(|(n, _)| !lumens_own(n)).collect();
        if !foreign.is_empty() {
            ui::step("AUR packages");
            if sys::is_root() {
                ui::note("Skipped: AUR packages can't be built as root (run lpkg update as yourself).");
            } else {
                let names: Vec<String> = foreign.iter().map(|(n, _)| n.clone()).collect();
                let remote = aur::info(&names)?;
                let mut newer = Vec::new();
                for (name, local) in &foreign {
                    if let Some(p) = remote.iter().find(|p| &p.name == name) {
                        if pacman::vercmp(&p.version, local).is_gt() {
                            println!("   {} {local} → {}", ui::paint(ui::CYAN, &format!("aur/{name}")), ui::paint(ui::GREEN, &p.version));
                            newer.push(p.clone());
                        }
                    }
                }
                if newer.is_empty() {
                    ui::note("All up to date.");
                } else {
                    let plan = aur::resolve(&newer)?;
                    match aur::confirm(&plan, o.yes)? {
                        Some(dirs) => aur::build_and_install(&plan, &dirs, o.yes)?,
                        None => ui::note("AUR packages not updated."),
                    }
                }
            }
        }
    }
    if o.wants(Source::Flatpak) && flatpak::available() {
        ui::step("Flatpak apps");
        flatpak::update(o.yes)?;
    }
    Ok(())
}

fn search(o: &Opts) -> Res<()> {
    const MAX: usize = 25;
    let mut any = false;
    if o.wants(Source::Repo) {
        pacman::ensure_synced()?;
        for h in pacman::search(&o.names) {
            any = true;
            let mark = if h.installed { ui::paint(ui::GREEN, " [installed]") } else { String::new() };
            println!("{}{} {}{mark}", ui::paint(ui::MAGENTA, &format!("{}/", h.repo)), ui::paint(ui::BOLD, &h.name), h.version);
            println!("    {}", h.desc);
        }
    }
    if o.wants(Source::Aur) {
        match aur::search(&o.names) {
            Ok(hits) => {
                for p in hits.iter().take(MAX) {
                    any = true;
                    let mark = if pacman::is_installed(&p.name) { ui::paint(ui::GREEN, " [installed]") } else { String::new() };
                    let ood = if p.out_of_date { ui::paint(ui::YELLOW, " (out of date)") } else { String::new() };
                    println!(
                        "{}{} {} {}{ood}{mark}",
                        ui::paint(ui::CYAN, "aur/"),
                        ui::paint(ui::BOLD, &p.name),
                        p.version,
                        ui::paint(ui::DIM, &format!("(+{} votes)", p.votes))
                    );
                    println!("    {}", p.desc);
                }
                if hits.len() > MAX {
                    println!("{}", ui::paint(ui::DIM, &format!("    … and {} more in the AUR (be more specific, or: lpkg search --aur …)", hits.len() - MAX)));
                }
            }
            Err(e) => ui::warn(&format!("AUR search: {e}")),
        }
    }
    if o.wants(Source::Flatpak) {
        let installed: HashSet<String> = flatpak::installed().into_iter().map(|a| a.id).collect();
        let hits = flatpak::search(&o.names);
        for a in hits.iter().take(MAX) {
            any = true;
            let mark = if installed.contains(&a.id) { ui::paint(ui::GREEN, " [installed]") } else { String::new() };
            let remote = if a.remote.is_empty() { "flatpak" } else { a.remote.as_str() };
            println!("{}{} {} {}{mark}", ui::paint(ui::GREEN, &format!("{remote}/")), ui::paint(ui::BOLD, &a.id), a.version, ui::paint(ui::DIM, &format!("({})", a.name)));
            println!("    {}", a.desc);
        }
        if hits.len() > MAX {
            println!("{}", ui::paint(ui::DIM, &format!("    … and {} more on Flathub", hits.len() - MAX)));
        }
    }
    if !any {
        return Err(format!("nothing found for “{}”", o.names.join(" ")));
    }
    Ok(())
}

fn info(o: &Opts) -> Res<()> {
    pacman::ensure_synced()?;
    for raw in &o.names {
        let (src, name) = split_source(raw);
        let src = src.or_else(|| (o.only.len() == 1).then(|| *o.only.iter().next().unwrap()));
        let mut found = false;
        if matches!(src, None | Some(Source::Repo)) {
            if let Some(i) = pacman::info(&name) {
                print!("{i}");
                found = true;
            }
        }
        if !found && matches!(src, None | Some(Source::Aur)) {
            if let Some(p) = aur::info_one(&name)? {
                let row = |k: &str, v: &str| println!("{:<16}: {v}", k);
                row("Source", "AUR");
                row("Name", &p.name);
                row("Version", &p.version);
                row("Description", &p.desc);
                row("URL", &p.url);
                row("AUR page", &format!("https://aur.archlinux.org/packages/{}", p.name));
                row("Depends On", &if p.depends.is_empty() { "None".into() } else { p.depends.join("  ") });
                row("Make Deps", &if p.makedepends.is_empty() { "None".into() } else { p.makedepends.join("  ") });
                row("Votes", &p.votes.to_string());
                row("Maintainer", p.maintainer.as_deref().unwrap_or("None (orphaned)"));
                row("Out Of Date", if p.out_of_date { "Yes" } else { "No" });
                row("Installed", &pacman::installed_version(&p.name).unwrap_or_else(|| "No".into()));
                println!();
                found = true;
            }
        }
        if !found && matches!(src, None | Some(Source::Flatpak)) {
            if let Some(i) = pick_flatpak(&name, true).and_then(|a| flatpak::info(&a)) {
                println!("{i}");
                found = true;
            }
        }
        if !found {
            return Err(format!("nothing called “{name}” (try: lpkg search {name})"));
        }
    }
    Ok(())
}

fn list(o: &Opts) -> Res<()> {
    let foreign: Vec<(String, String)> = pacman::foreign();
    let foreign_names: HashSet<&str> = foreign.iter().map(|(n, _)| n.as_str()).collect();
    let row = |src: &str, colour: &str, name: &str, ver: &str| println!("{}{} {ver}", ui::paint(colour, src), ui::paint(ui::BOLD, name));
    if o.wants(Source::Repo) {
        for (n, v) in pacman::explicit().iter().filter(|(n, _)| !foreign_names.contains(n.as_str())) {
            row("repo/", ui::MAGENTA, n, v);
        }
    }
    if o.wants(Source::Aur) {
        for (n, v) in &foreign {
            let src = if lumens_own(n) { "lumen/" } else { "aur/" };
            row(src, ui::CYAN, n, v);
        }
    }
    if o.wants(Source::Flatpak) {
        for a in flatpak::installed() {
            let remote = if a.remote.is_empty() { "flatpak".to_string() } else { a.remote.clone() };
            println!("{}{} {} {}", ui::paint(ui::GREEN, &format!("{remote}/")), ui::paint(ui::BOLD, &a.id), a.version, ui::paint(ui::DIM, &format!("({})", a.name)));
        }
    }
    Ok(())
}

fn clean(o: &Opts) -> Res<()> {
    ui::step("Package downloads pacman keeps (of packages no longer installed)");
    pacman::clean(o.yes)?;
    ui::step("lpkg's AUR build folders");
    aur::clean()?;
    ui::note("Removed.");
    if flatpak::available() {
        ui::step("Flatpak runtimes no app uses");
        flatpak::clean(o.yes)?;
    }
    Ok(())
}
