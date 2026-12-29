//! The AUR (Arch User Repository): looked up through its web interface (aurweb's RPC, with curl), built with
//! makepkg as the user who runs lpkg, installed with pacman.
//!
//! AUR packages are written by anyone: lpkg shows what it's going to build and asks first (with a look at the
//! PKGBUILDs on offer), unless --yes.

use crate::pacman;
use crate::sys::{self, output, Res};
use crate::ui;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::process::Command;

const RPC: &str = "https://aur.archlinux.org/rpc/v5";
const GIT: &str = "https://aur.archlinux.org";

#[derive(Clone, Debug)]
pub struct Pkg {
    pub name: String,
    pub base: String,
    pub version: String,
    pub desc: String,
    pub url: String,
    pub votes: u64,
    pub popularity: f64,
    pub out_of_date: bool,
    pub maintainer: Option<String>,
    pub depends: Vec<String>,
    pub makedepends: Vec<String>,
    pub provides: Vec<String>,
}

fn strings(v: &Value, key: &str) -> Vec<String> {
    v.get(key)
        .and_then(Value::as_array)
        .map(|a| a.iter().filter_map(Value::as_str).map(str::to_string).collect())
        .unwrap_or_default()
}

fn text(v: &Value, key: &str) -> String {
    v.get(key).and_then(Value::as_str).unwrap_or_default().to_string()
}

impl Pkg {
    fn from_json(v: &Value) -> Pkg {
        Pkg {
            name: text(v, "Name"),
            base: text(v, "PackageBase"),
            version: text(v, "Version"),
            desc: text(v, "Description"),
            url: text(v, "URL"),
            votes: v.get("NumVotes").and_then(Value::as_u64).unwrap_or(0),
            popularity: v.get("Popularity").and_then(Value::as_f64).unwrap_or(0.0),
            out_of_date: v.get("OutOfDate").is_some_and(|o| !o.is_null()),
            maintainer: v.get("Maintainer").and_then(Value::as_str).map(str::to_string),
            depends: strings(v, "Depends"),
            makedepends: strings(v, "MakeDepends"),
            provides: strings(v, "Provides"),
        }
    }
}

/// `foo>=1.2` → `foo`
pub fn dep_name(dep: &str) -> &str {
    dep.split(['<', '>', '=']).next().unwrap_or(dep)
}

fn encode(s: &str) -> String {
    let mut o = String::new();
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || b"-_.~".contains(&b) {
            o.push(b as char);
        } else {
            o.push_str(&format!("%{b:02X}"));
        }
    }
    o
}

fn get(url: &str) -> Res<Vec<Value>> {
    let agent = concat!("lpkg/", env!("CARGO_PKG_VERSION"));
    let body = output("curl", &["-fsSL", "--compressed", "--max-time", "30", "-A", agent, url])
        .ok_or("couldn't reach the AUR (aur.archlinux.org): are you online?")?;
    let v: Value = serde_json::from_str(&body).map_err(|e| format!("the AUR sent something unexpected: {e}"))?;
    if v.get("type").and_then(Value::as_str) == Some("error") {
        return Err(format!("the AUR: {}", text(&v, "error")));
    }
    Ok(v.get("results").and_then(Value::as_array).cloned().unwrap_or_default())
}

/// Full details (with dependencies) of the packages with these exact names; the ones the AUR doesn't have are
/// left out.
pub fn info(names: &[String]) -> Res<Vec<Pkg>> {
    let mut all = Vec::new();
    for chunk in names.chunks(100) {
        let q: Vec<String> = chunk.iter().map(|n| format!("arg[]={}", encode(n))).collect();
        all.extend(get(&format!("{RPC}/info?{}", q.join("&")))?.iter().map(Pkg::from_json));
    }
    Ok(all)
}

pub fn info_one(name: &str) -> Res<Option<Pkg>> {
    Ok(info(&[name.to_string()])?.into_iter().find(|p| p.name == name))
}

/// Search names and descriptions; the most popular first.
pub fn search(terms: &[String]) -> Res<Vec<Pkg>> {
    // the AUR searches for one term; the longest narrows it most, the others filter here
    let Some(main) = terms.iter().max_by_key(|t| t.len()) else { return Ok(Vec::new()) };
    let mut hits: Vec<Pkg> = get(&format!("{RPC}/search/{}?by=name-desc", encode(main)))?
        .iter()
        .map(Pkg::from_json)
        .filter(|p| {
            let hay = format!("{} {}", p.name, p.desc).to_lowercase();
            terms.iter().all(|t| hay.contains(&t.to_lowercase()))
        })
        .collect();
    hits.sort_by(|a, b| b.popularity.total_cmp(&a.popularity));
    Ok(hits)
}

/// An AUR package that provides `name` (for a dependency no package is called): the one named so, or else the
/// most popular.
fn provider(name: &str) -> Res<Option<Pkg>> {
    let mut hits: Vec<Pkg> = get(&format!("{RPC}/search/{}?by=provides", encode(name)))?.iter().map(Pkg::from_json).collect();
    hits.sort_by(|a, b| (b.name == name).cmp(&(a.name == name)).then(b.popularity.total_cmp(&a.popularity)));
    match hits.first() {
        Some(p) => info_one(&p.name),
        None => Ok(None),
    }
}

/// What to build, in order (dependencies first), and which of it was asked for (the rest is installed only as
/// their dependency).
pub struct Plan {
    pub order: Vec<Pkg>,
    pub wanted: HashSet<String>,
}

impl Plan {
    pub fn bases(&self) -> Vec<String> {
        let mut seen = HashSet::new();
        self.order.iter().filter(|p| seen.insert(p.base.clone())).map(|p| p.base.clone()).collect()
    }
}

/// Work out everything the AUR has to build for `targets`: their dependencies that no installed package and no
/// repository provides come from the AUR too (and theirs, and so on).
pub fn resolve(targets: &[Pkg]) -> Res<Plan> {
    struct Walk {
        order: Vec<Pkg>,
        planned: HashSet<String>, // names and what they provide
        visiting: HashSet<String>,
        looked_up: HashMap<String, Option<Pkg>>,
    }
    impl Walk {
        fn add(&mut self, p: &Pkg) -> Res<()> {
            if self.planned.contains(&p.name) || !self.visiting.insert(p.name.clone()) {
                return Ok(());
            }
            // makepkg --nocheck: check dependencies aren't needed
            for dep in p.depends.iter().chain(&p.makedepends) {
                let name = dep_name(dep);
                if self.planned.contains(name) || self.visiting.contains(name) {
                    continue;
                }
                if pacman::satisfied(dep) || pacman::in_repos(dep) {
                    continue; // makepkg -s installs it from the repositories
                }
                let found = match self.looked_up.get(name) {
                    Some(f) => f.clone(),
                    None => {
                        let f = match info_one(name)? {
                            Some(f) => Some(f),
                            None => provider(name)?,
                        };
                        self.looked_up.insert(name.to_string(), f.clone());
                        f
                    }
                };
                match found {
                    Some(d) => self.add(&d)?,
                    None => {
                        return Err(format!(
                            "{} needs {dep}, which isn't installed, in the repositories, or in the AUR",
                            p.name
                        ))
                    }
                }
            }
            self.visiting.remove(&p.name);
            self.planned.insert(p.name.clone());
            for pr in &p.provides {
                self.planned.insert(dep_name(pr).to_string());
            }
            self.order.push(p.clone());
            Ok(())
        }
    }
    let mut w = Walk { order: Vec::new(), planned: HashSet::new(), visiting: HashSet::new(), looked_up: HashMap::new() };
    for t in targets {
        w.add(t)?;
    }
    Ok(Plan { order: w.order, wanted: targets.iter().map(|t| t.name.clone()).collect() })
}

fn build_dir() -> PathBuf {
    sys::cache_dir().join("aur")
}

/// The package's AUR git repository in ~/.cache/lpkg/aur/<pkgbase>, cloned or brought up to date.
fn fetch(base: &str) -> Res<PathBuf> {
    let dir = build_dir().join(base);
    if dir.join(".git").is_dir() {
        let d = dir.to_string_lossy().into_owned();
        let ok = sys::quietly("git", &["-C", &d, "fetch", "-q", "origin"])
            && sys::quietly("git", &["-C", &d, "reset", "-q", "--hard", "origin/HEAD"]);
        if ok {
            return Ok(dir);
        }
        let _ = std::fs::remove_dir_all(&dir); // broken: clone it again
    }
    std::fs::create_dir_all(build_dir()).map_err(|e| format!("couldn't make {}: {e}", build_dir().display()))?;
    let url = format!("{GIT}/{base}.git");
    sys::run(Command::new("git").args(["clone", "-q", &url]).arg(&dir))
        .map_err(|_| format!("couldn't download {base} from the AUR ({url})"))?;
    Ok(dir)
}

fn show_pkgbuild(dir: &Path) {
    let pager = std::env::var("PAGER").ok().filter(|p| !p.is_empty()).unwrap_or_else(|| "less".into());
    let file = dir.join("PKGBUILD");
    let ok = Command::new("sh").arg("-c").arg(format!("{pager} \"$1\"")).arg("sh").arg(&file).status().is_ok_and(|s| s.success());
    if !ok {
        if let Ok(s) = std::fs::read_to_string(&file) {
            println!("{s}");
        }
    }
}

/// Show the plan and ask. Returns the downloaded build folders, or None when the answer was no.
pub fn confirm(plan: &Plan, yes: bool) -> Res<Option<Vec<(String, PathBuf)>>> {
    ui::step(&format!("From the AUR ({} to build)", plan.order.len()));
    for p in &plan.order {
        let role = if plan.wanted.contains(&p.name) { String::new() } else { ui::paint(ui::DIM, "  (needed by the others)") };
        let mut flags = String::new();
        if p.out_of_date {
            flags.push_str(&ui::paint(ui::YELLOW, "  out of date"));
        }
        if p.maintainer.is_none() {
            flags.push_str(&ui::paint(ui::YELLOW, "  no maintainer"));
        }
        println!("   {} {}{role}{flags}", ui::paint(ui::CYAN, &format!("aur/{}", p.name)), p.version);
    }
    ui::note(&ui::paint(ui::DIM, "AUR packages are made by other users, not by Arch or Lumen: build only what you trust."));
    let mut dirs = Vec::new();
    for base in plan.bases() {
        dirs.push((base.clone(), fetch(&base)?));
    }
    if yes {
        return Ok(Some(dirs));
    }
    loop {
        let a = ui::read_line(&format!(
            "{} Build and install? [Y]es / [n]o / [v]iew the PKGBUILDs ",
            ui::paint(ui::BLUE, "::")
        ));
        match a.to_lowercase().as_str() {
            "" | "y" | "yes" => return Ok(Some(dirs)),
            "v" | "view" => dirs.iter().for_each(|(_, d)| show_pkgbuild(d)),
            _ => return Ok(None),
        }
    }
}

/// Package files makepkg made for this build folder: pkgname → path.
fn built_files(dir: &Path) -> HashMap<String, String> {
    let list = Command::new("makepkg").arg("--packagelist").current_dir(dir).output().ok();
    let mut m = HashMap::new();
    for path in list.map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default().lines() {
        let file = path.rsplit('/').next().unwrap_or(path);
        let stem = file.split(".pkg.tar").next().unwrap_or(file);
        // name-version-release-arch (the name can have dashes in it)
        let parts: Vec<&str> = stem.rsplitn(4, '-').collect();
        if parts.len() == 4 && Path::new(path).exists() {
            m.insert(parts[3].to_string(), path.to_string());
        }
    }
    m
}

/// Build every package of the plan (dependencies first) and install each as soon as it's built.
pub fn build_and_install(plan: &Plan, dirs: &[(String, PathBuf)], yes: bool) -> Res<()> {
    for (base, dir) in dirs {
        let names: Vec<&Pkg> = plan.order.iter().filter(|p| &p.base == base).collect();
        ui::step(&format!("Building {base}"));
        let mut mk = Command::new("makepkg");
        mk.args(["--syncdeps", "--force", "--clean", "--nocheck"]).current_dir(dir);
        // makepkg installs what building needs with pacman: the real one, without lpkg's notice
        mk.env("PACMAN", pacman::PACMAN);
        if yes {
            mk.arg("--noconfirm");
        }
        sys::run(&mut mk).map_err(|e| format!("building {base}: {e}"))?;
        let files = built_files(dir);
        let mut wanted = Vec::new();
        let mut deps = Vec::new();
        for p in names {
            let f = files.get(&p.name).ok_or(format!("makepkg didn't make {} (in {})", p.name, dir.display()))?;
            if plan.wanted.contains(&p.name) || pacman::is_installed(&p.name) {
                wanted.push(f.clone()); // asked for, or an update: keeps how it was installed
            } else {
                deps.push(f.clone());
            }
        }
        if !deps.is_empty() {
            pacman::install_files(&deps, true, yes)?;
        }
        if !wanted.is_empty() {
            pacman::install_files(&wanted, false, yes)?;
        }
    }
    Ok(())
}

/// Remove lpkg's AUR build folders.
pub fn clean() -> Res<()> {
    let d = build_dir();
    if d.exists() {
        std::fs::remove_dir_all(&d).map_err(|e| format!("couldn't remove {}: {e}", d.display()))?;
    }
    Ok(())
}
