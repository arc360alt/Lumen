//! Flathub (and any other Flatpak remote), through the flatpak command. System-wide installs, like Lumen's
//! App Store: flatpak asks for permission itself (polkit) when it needs to.

use crate::sys::{self, output, Res};
use std::process::Command;

pub fn available() -> bool {
    sys::have("flatpak")
}

#[derive(Clone)]
pub struct App {
    pub id: String,
    pub name: String,
    pub version: String,
    pub remote: String,
    pub desc: String,
}

fn rows(out: Option<String>) -> Vec<Vec<String>> {
    out.unwrap_or_default()
        .lines()
        .filter(|l| l.contains('\t'))
        .map(|l| l.split('\t').map(|c| c.trim().to_string()).collect())
        .collect()
}

fn col(r: &[String], i: usize) -> String {
    r.get(i).cloned().unwrap_or_default()
}

pub fn search(terms: &[String]) -> Vec<App> {
    if !available() {
        return Vec::new();
    }
    let hits = search_once(terms);
    if !hits.is_empty() {
        return hits;
    }
    // nothing: perhaps the remotes' app lists (appstream) were never downloaded (a fresh system); once more after that
    if sys::quietly("flatpak", &["update", "--appstream"]) {
        return search_once(terms);
    }
    hits
}

fn search_once(terms: &[String]) -> Vec<App> {
    // flatpak searches for one text: the words together
    let args = ["search".to_string(), "--columns=application,name,version,remotes,description".to_string(), terms.join(" ")];
    let mut seen = std::collections::HashSet::new();
    rows(output("flatpak", &args))
        .iter()
        .filter(|r| seen.insert(col(r, 0))) // one row per app (not per branch or architecture)
        .map(|r| App {
            id: col(r, 0),
            name: col(r, 1),
            version: col(r, 2),
            remote: col(r, 3).split(',').next().unwrap_or("").to_string(),
            desc: col(r, 4),
        })
        .collect()
}

/// Installed apps (not runtimes).
pub fn installed() -> Vec<App> {
    if !available() {
        return Vec::new();
    }
    rows(output("flatpak", &["list", "--app", "--columns=application,name,version,origin"]))
        .iter()
        .map(|r| App { id: col(r, 0), name: col(r, 1), version: col(r, 2), remote: col(r, 3), desc: String::new() })
        .collect()
}

/// Does `word` name this app? Its ID (org.mozilla.firefox), its name (Firefox), or the end of its ID (firefox).
pub fn names(app: &App, word: &str) -> bool {
    let w = word.to_lowercase();
    app.id.to_lowercase() == w
        || app.name.to_lowercase() == w
        || app.id.rsplit('.').next().is_some_and(|last| last.to_lowercase() == w)
}

/// Looks like an app ID (reverse domain: org.example.App)?
pub fn looks_like_id(word: &str) -> bool {
    word.matches('.').count() >= 2 && !word.contains('/')
}

/// The apps on the remotes that `word` names.
pub fn find(word: &str) -> Vec<App> {
    search(&[word.to_string()]).into_iter().filter(|a| names(a, word)).collect()
}

pub fn install(app: &App, yes: bool) -> Res<()> {
    let mut c = Command::new("flatpak");
    c.arg("install");
    if yes {
        c.arg("-y");
    }
    if !app.remote.is_empty() {
        c.arg(&app.remote);
    }
    c.arg(&app.id);
    sys::run(&mut c)
}

pub fn uninstall(id: &str, yes: bool) -> Res<()> {
    let mut c = Command::new("flatpak");
    c.arg("uninstall");
    if yes {
        c.arg("-y");
    }
    c.arg(id);
    sys::run(&mut c)
}

pub fn update(yes: bool) -> Res<()> {
    let mut c = Command::new("flatpak");
    c.arg("update");
    if yes {
        c.arg("-y");
    }
    sys::run(&mut c)
}

/// What flatpak says about an app: installed (flatpak info), or else on a remote (flatpak remote-info).
pub fn info(app: &App) -> Option<String> {
    output("flatpak", &["info", &app.id]).or_else(|| {
        let remote = if app.remote.is_empty() { "flathub" } else { &app.remote };
        output("flatpak", &["remote-info", remote, &app.id])
    })
}

/// Remove runtimes no installed app uses any more.
pub fn clean(yes: bool) -> Res<()> {
    let mut c = Command::new("flatpak");
    c.args(["uninstall", "--unused"]);
    if yes {
        c.arg("-y");
    }
    sys::run(&mut c)
}
