//! Arch's repositories, through pacman. Always /usr/bin/pacman itself: /usr/local/bin/pacman is lpkg's notice in
//! front of it, for people, not for lpkg.

use crate::sys::{self, output, quietly, Res};
use std::cmp::Ordering;
use std::process::Command;

pub const PACMAN: &str = "/usr/bin/pacman";

/// Have the repositories' package lists been downloaded? (Not yet on a fresh live system.)
fn synced() -> bool {
    std::fs::read_dir("/var/lib/pacman/sync")
        .map(|d| d.flatten().any(|e| e.file_name().to_string_lossy().ends_with(".db")))
        .unwrap_or(false)
}

/// Download the package lists first when there are none, so the repositories can be searched and installed from.
pub fn ensure_synced() -> Res<()> {
    if synced() {
        return Ok(());
    }
    crate::ui::step("Downloading the package lists of Arch's repositories first");
    sys::run(sys::privileged(PACMAN).arg("-Sy"))
}

/// Installed version of a package, if it's installed.
pub fn installed_version(name: &str) -> Option<String> {
    let out = output(PACMAN, &["-Q", "--", name])?;
    out.split_whitespace().nth(1).map(str::to_string)
}

pub fn is_installed(name: &str) -> bool {
    quietly(PACMAN, &["-Qq", "--", name])
}

/// Can the repositories install `target` (a package, a group, something a package provides, `name>=version`)?
pub fn in_repos(target: &str) -> bool {
    quietly(PACMAN, &["-Sp", "--print-format", "%n", "--", target])
}

/// Is a dependency (`name`, `name>=1.2`) already satisfied by an installed package?
pub fn satisfied(dep: &str) -> bool {
    quietly(PACMAN, &["-T", "--", dep])
}

fn pairs(out: Option<String>) -> Vec<(String, String)> {
    out.unwrap_or_default()
        .lines()
        .filter_map(|l| {
            let mut it = l.split_whitespace();
            Some((it.next()?.to_string(), it.next()?.to_string()))
        })
        .collect()
}

/// Installed packages that no repository has (from the AUR, or built by hand): name, version.
pub fn foreign() -> Vec<(String, String)> {
    pairs(output(PACMAN, &["-Qm"]))
}

/// Packages installed on purpose (not only as something else's dependency): name, version.
pub fn explicit() -> Vec<(String, String)> {
    pairs(output(PACMAN, &["-Qe"]))
}

pub struct Hit {
    pub repo: String,
    pub name: String,
    pub version: String,
    pub desc: String,
    pub installed: bool,
}

/// `pacman -Ss`, read into hits.
pub fn search(terms: &[String]) -> Vec<Hit> {
    let mut args = vec!["-Ss".to_string(), "--".to_string()];
    args.extend(terms.iter().cloned());
    let out = output(PACMAN, &args).unwrap_or_default();
    let mut hits: Vec<Hit> = Vec::new();
    for line in out.lines() {
        if let Some(desc) = line.strip_prefix("    ") {
            if let Some(h) = hits.last_mut() {
                h.desc = desc.trim().to_string();
            }
            continue;
        }
        // extra/firefox 133.0-1 (group) [installed]
        let mut it = line.split_whitespace();
        let (Some(rn), Some(ver)) = (it.next(), it.next()) else { continue };
        let Some((repo, name)) = rn.split_once('/') else { continue };
        hits.push(Hit {
            repo: repo.to_string(),
            name: name.to_string(),
            version: ver.to_string(),
            desc: String::new(),
            installed: line.contains("[installed"),
        });
    }
    hits
}

/// What `pacman -Si` (the repositories) or else `pacman -Qi` (installed) says about a package.
pub fn info(name: &str) -> Option<String> {
    output(PACMAN, &["-Si", "--", name]).or_else(|| output(PACMAN, &["-Qi", "--", name]))
}

/// pacman's own version comparison (vercmp): the order of `a` and `b`.
pub fn vercmp(a: &str, b: &str) -> Ordering {
    match output("vercmp", &[a, b]).and_then(|s| s.trim().parse::<i32>().ok()) {
        Some(n) if n < 0 => Ordering::Less,
        Some(n) if n > 0 => Ordering::Greater,
        _ => Ordering::Equal,
    }
}

fn pacman_root(op: &[&str], yes: bool) -> Command {
    let mut c = sys::privileged(PACMAN);
    c.args(op);
    if yes {
        c.arg("--noconfirm");
    }
    c
}

pub fn install(pkgs: &[String], yes: bool) -> Res<()> {
    let mut c = pacman_root(&["-S", "--needed"], yes);
    c.arg("--").args(pkgs);
    sys::run(&mut c)
}

/// Install package files (the AUR's, once built). `asdeps`: only as another package's dependency.
pub fn install_files(files: &[String], asdeps: bool, yes: bool) -> Res<()> {
    let mut c = pacman_root(&["-U"], yes);
    if asdeps {
        c.arg("--asdeps");
    }
    c.arg("--").args(files);
    sys::run(&mut c)
}

/// Remove packages, with the dependencies nothing else needs and their saved settings (-Rns).
pub fn remove(pkgs: &[String], yes: bool) -> Res<()> {
    let mut c = pacman_root(&["-Rns"], yes);
    c.arg("--").args(pkgs);
    sys::run(&mut c)
}

pub fn upgrade(yes: bool) -> Res<()> {
    sys::run(&mut pacman_root(&["-Syu"], yes))
}

/// Clear pacman's download cache of packages that aren't installed any more (-Sc).
pub fn clean(yes: bool) -> Res<()> {
    sys::run(&mut pacman_root(&["-Sc"], yes))
}
