//! Running other programs: pacman, makepkg, git, curl, flatpak.

use std::ffi::OsStr;
use std::os::unix::fs::MetadataExt;
use std::path::PathBuf;
use std::process::{Command, Stdio};

pub type Res<T> = Result<T, String>;

/// Running as root? (/proc/self belongs to the effective user.)
pub fn is_root() -> bool {
    std::fs::metadata("/proc/self").map(|m| m.uid() == 0).unwrap_or(false)
}

/// Is `cmd` a program on PATH?
pub fn have(cmd: &str) -> bool {
    std::env::var_os("PATH")
        .map(|p| std::env::split_paths(&p).any(|d| d.join(cmd).is_file()))
        .unwrap_or(false)
}

/// Standard output of a command that succeeded; None when it failed or couldn't start. Its errors are hidden.
pub fn output<S: AsRef<OsStr>>(cmd: &str, args: &[S]) -> Option<String> {
    let out = Command::new(cmd).args(args).stdin(Stdio::null()).stderr(Stdio::null()).output().ok()?;
    out.status.success().then(|| String::from_utf8_lossy(&out.stdout).into_owned())
}

/// Did a command succeed? Quietly: nothing it prints is shown.
pub fn quietly<S: AsRef<OsStr>>(cmd: &str, args: &[S]) -> bool {
    Command::new(cmd)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

/// Run a command on the terminal (it can ask questions); Err when it fails.
pub fn run(cmd: &mut Command) -> Res<()> {
    let name = cmd.get_program().to_string_lossy().into_owned();
    match cmd.status() {
        Ok(s) if s.success() => Ok(()),
        Ok(s) => Err(match s.code() {
            Some(c) => format!("{name} failed (exit code {c})"),
            None => format!("{name} was stopped"),
        }),
        Err(e) => Err(format!("couldn't start {name}: {e}")),
    }
}

/// A command that needs root: as is when lpkg already runs as root, otherwise through sudo (which asks for the
/// password when it needs it).
pub fn privileged(program: &str) -> Command {
    if is_root() {
        Command::new(program)
    } else {
        let mut c = Command::new("sudo");
        c.arg(program);
        c
    }
}

/// lpkg's own folder in the user's cache: ~/.cache/lpkg (or $XDG_CACHE_HOME/lpkg).
pub fn cache_dir() -> PathBuf {
    let base = std::env::var_os("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".cache")))
        .unwrap_or_else(|| PathBuf::from("/tmp"));
    base.join("lpkg")
}
