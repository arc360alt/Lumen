//! `pacman`, through lpkg: /usr/local/bin/pacman is a link to lpkg, ahead of /usr/bin/pacman on PATH (sudo's
//! too). It shows a short notice about lpkg (the matching lpkg command, when there is one), then runs the real
//! pacman with the same arguments, so everything pacman does still works exactly as before.
//!
//! The notice is only for people: it's on standard error, only when that's a terminal, and nothing waits for a
//! key. Scripts, updaters and apps that run pacman (no terminal, or /usr/bin/pacman directly) never see it.
//! LPKG_NO_PACMAN_NOTICE=1 turns it off.

use crate::pacman::PACMAN;
use crate::ui::{paint_err, BOLD, DIM, YELLOW};
use std::io::IsTerminal;
use std::os::unix::process::CommandExt;
use std::process::Command;

/// pacman options that take a value (the value isn't a package name)
const WITH_VALUE: &[&str] = &[
    "--config", "--dbpath", "--root", "--cachedir", "--arch", "--hookdir", "--gpgdir", "--logfile",
    "--assume-installed", "--ignore", "--ignoregroup", "--overwrite", "--print-format", "--sysroot", "--color",
    "-b", "-r",
];

/// The lpkg command for what this pacman command does, if there's one.
pub fn suggestion(args: &[String]) -> Option<String> {
    let (mut op, mut mods) = (None::<char>, String::new());
    let mut targets = Vec::new();
    let mut skip = false;
    for a in args {
        if skip {
            skip = false;
            continue;
        }
        if WITH_VALUE.contains(&a.as_str()) {
            skip = true;
        } else if let Some(long) = a.strip_prefix("--") {
            match long {
                "sync" => op = Some('S'),
                "remove" => op = Some('R'),
                "query" => op = Some('Q'),
                "upgrade" => op = Some('U'),
                "search" => mods.push('s'),
                "info" => mods.push('i'),
                "sysupgrade" => mods.push('u'),
                "refresh" => mods.push('y'),
                _ => {}
            }
        } else if let Some(short) = a.strip_prefix('-').filter(|s| !s.is_empty()) {
            for c in short.chars() {
                if c.is_ascii_uppercase() {
                    op = Some(c);
                } else {
                    mods.push(c);
                }
            }
        } else {
            targets.push(a.as_str());
        }
    }
    let t = targets.join(" ");
    let with = |cmd: &str| if t.is_empty() { format!("lpkg {cmd}") } else { format!("lpkg {cmd} {t}") };
    match op? {
        'S' if mods.contains('s') => Some(with("search")),
        'S' if mods.contains('i') => Some(with("info")),
        'S' if mods.contains('c') => Some("lpkg clean".into()),
        'S' if mods.contains('u') || (mods.contains('y') && t.is_empty()) => Some("lpkg update".into()),
        'S' if !t.is_empty() => Some(with("install")),
        'R' if !t.is_empty() => Some(with("remove")),
        'Q' if mods.contains('i') && !t.is_empty() => Some(with("info")),
        'Q' if mods.contains('s') => Some(with("search")),
        'Q' if t.is_empty() && !mods.contains('q') => Some("lpkg list".into()),
        _ => None,
    }
}

fn notice(args: &[String]) {
    let tag = paint_err(YELLOW, "lpkg");
    eprintln!(
        "{tag}  Lumen has its own package manager: {} installs from Arch's repositories, the AUR and Flathub.",
        paint_err(BOLD, "lpkg")
    );
    match suggestion(args) {
        Some(s) => eprintln!("      Next time, try:  {}", paint_err(BOLD, &s)),
        None => eprintln!("      See what it can do:  {}", paint_err(BOLD, "lpkg help")),
    }
    eprintln!("      {}", paint_err(DIM, "(pacman works too: carrying on with pacman)"));
}

/// Show the notice (to a person), then become the real pacman. Only returns if pacman couldn't start.
pub fn run(args: Vec<String>) -> i32 {
    if std::io::stderr().is_terminal() && std::env::var_os("LPKG_NO_PACMAN_NOTICE").is_none() {
        notice(&args);
    }
    let err = Command::new(PACMAN).arg0("pacman").args(&args).exec();
    eprintln!("lpkg: couldn't start {PACMAN}: {err}");
    127
}

#[cfg(test)]
mod tests {
    use super::suggestion;

    fn s(cmd: &str) -> Option<String> {
        suggestion(&cmd.split_whitespace().map(String::from).collect::<Vec<_>>())
    }

    #[test]
    fn maps_pacman_to_lpkg() {
        assert_eq!(s("-S firefox"), Some("lpkg install firefox".into()));
        assert_eq!(s("-S --needed git base-devel"), Some("lpkg install git base-devel".into()));
        assert_eq!(s("-Syu"), Some("lpkg update".into()));
        assert_eq!(s("-Sy"), Some("lpkg update".into()));
        assert_eq!(s("-Syu firefox"), Some("lpkg update".into()));
        assert_eq!(s("-Ss video editor"), Some("lpkg search video editor".into()));
        assert_eq!(s("-Si vlc"), Some("lpkg info vlc".into()));
        assert_eq!(s("-Rns vlc"), Some("lpkg remove vlc".into()));
        assert_eq!(s("--sync --refresh --sysupgrade"), Some("lpkg update".into()));
        assert_eq!(s("--remove vlc"), Some("lpkg remove vlc".into()));
        assert_eq!(s("-Q"), Some("lpkg list".into()));
        assert_eq!(s("-Qi bash"), Some("lpkg info bash".into()));
        assert_eq!(s("-Sc"), Some("lpkg clean".into()));
        assert_eq!(s("--root /mnt -S vim"), Some("lpkg install vim".into()));
        assert_eq!(s("-U ./foo.pkg.tar.zst"), None);
        assert_eq!(s("-Qq"), None);
        assert_eq!(s("--version"), None);
        assert_eq!(s(""), None);
    }
}
