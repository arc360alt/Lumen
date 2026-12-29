//! Terminal output: colours (only on a terminal, and not with NO_COLOR), messages and questions.

use std::io::{self, BufRead, IsTerminal, Write};

fn colour_out() -> bool {
    io::stdout().is_terminal() && std::env::var_os("NO_COLOR").is_none()
}

fn colour_err() -> bool {
    io::stderr().is_terminal() && std::env::var_os("NO_COLOR").is_none()
}

fn wrap(on: bool, code: &str, s: &str) -> String {
    if on {
        format!("\x1b[{code}m{s}\x1b[0m")
    } else {
        s.to_string()
    }
}

/// `s` in the SGR colour `code`, for standard output.
pub fn paint(code: &str, s: &str) -> String {
    wrap(colour_out(), code, s)
}

/// `s` in the SGR colour `code`, for standard error.
pub fn paint_err(code: &str, s: &str) -> String {
    wrap(colour_err(), code, s)
}

pub const BOLD: &str = "1";
pub const DIM: &str = "2";
pub const BLUE: &str = "1;34";
pub const GREEN: &str = "1;32";
pub const YELLOW: &str = "1;33";
pub const RED: &str = "1;31";
pub const CYAN: &str = "1;36";
pub const MAGENTA: &str = "1;35";

/// A step of the work: ":: Installing from the AUR".
pub fn step(msg: &str) {
    println!("{} {}", paint(BLUE, "::"), paint(BOLD, msg));
}

pub fn note(msg: &str) {
    println!("   {msg}");
}

pub fn warn(msg: &str) {
    eprintln!("{} {msg}", paint_err(YELLOW, "warning:"));
}

pub fn error(msg: &str) {
    eprintln!("{} {msg}", paint_err(RED, "error:"));
}

/// One line typed by the user (empty when standard input is closed).
pub fn read_line(prompt: &str) -> String {
    print!("{prompt}");
    let _ = io::stdout().flush();
    let mut s = String::new();
    let _ = io::stdin().lock().read_line(&mut s);
    s.trim().to_string()
}
