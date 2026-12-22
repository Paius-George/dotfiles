//! decrypt - shows text from stdin as cipher first, then lets it resolve into the real one.
//!
//!   fastfetch --pipe false | decrypt
//!
//! A picture or logo before the text (fastfetch prints it first, then jumps back up) is left
//! alone. Only letters, digits and punctuation are ciphered: lines, blocks and icons hold the
//! layout. Every frame is one synchronized update, so nothing flickers; what you type
//! meanwhile waits for the prompt. Without a terminal the text just passes through.

use std::io::{IsTerminal, Read, Write, stdin, stdout};
use std::thread::sleep;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const FRAMES: u32 = 16;
const FRAME: Duration = Duration::from_millis(22);
const CIPHER: &[u8] = b"!#$%&*+-/0123456789:;<=>?@ABCDEFGHJKLMNPQRSTUVWXYZ[]^abcdefghknopqrsuvxyz{}~";

enum Part<'a> {
    Escape(&'a str),
    Char(char),
}

/// Splits off escape sequences: CSI (ESC [ ... letter), strings (ESC _ ... ESC \) and ESC + one.
fn parts(text: &str) -> Vec<Part<'_>> {
    let mut out = Vec::new();
    let mut rest = text;
    while let Some(c) = rest.chars().next() {
        if c != '\x1b' {
            out.push(Part::Char(c));
            rest = &rest[c.len_utf8()..];
            continue;
        }
        let body = &rest[1..];
        let len = match body.chars().next() {
            Some('[') => body[1..].find(|c: char| ('@'..='~').contains(&c)).map(|i| i + 3),
            Some('_' | ']' | 'P' | '^') => body.find("\x1b\\").map(|i| i + 3),
            Some(c) => Some(1 + c.len_utf8()),
            None => None,
        }
        .unwrap_or(rest.len());
        out.push(Part::Escape(&rest[..len]));
        rest = &rest[len..];
    }
    out
}

/// The text starts where fastfetch jumps back up beside the logo (ESC [ n A), if it does.
fn text_start(all: &str) -> usize {
    let mut at = 0;
    for p in parts(all) {
        match p {
            Part::Escape(e) if e.starts_with("\x1b[") && e.ends_with('A') => return at,
            Part::Escape(e) => at += e.len(),
            Part::Char(c) => at += c.len_utf8(),
        }
    }
    0
}

/// How many rows lower the cursor ends up.
fn rows(parts: &[Part]) -> i32 {
    let moved = |e: &str, end: char| e.strip_prefix("\x1b[").and_then(|e| e.strip_suffix(end)).map(|n| n.parse().unwrap_or(1));
    parts.iter().fold(0, |sum, p| match p {
        Part::Char('\n') => sum + 1,
        Part::Escape(e) => sum - moved(e, 'A').unwrap_or(0) + moved(e, 'B').unwrap_or(0),
        _ => sum,
    })
}

struct Random(u64);

impl Random {
    fn next(&mut self) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0
    }
}

fn main() -> std::io::Result<()> {
    let mut bytes = Vec::new();
    stdin().read_to_end(&mut bytes)?;
    let mut out = stdout().lock();
    let all = match std::str::from_utf8(&bytes) {
        Ok(text) if out.is_terminal() => text,
        _ => return out.write_all(&bytes),
    };
    let (logo, text) = all.split_at(text_start(all));
    out.write_all(logo.as_bytes())?;

    let parts = parts(text);
    let down = rows(&parts);
    let seed = SystemTime::now().duration_since(UNIX_EPOCH).map_or(1, |t| t.as_nanos() as u64) | 1;
    let mut random = Random(seed);
    // the frame in which each character resolves: at random, a little earlier at the top
    let count = parts.len().max(1) as u32;
    let clear: Vec<u32> = (0..count).map(|i| (random.next() % 11) as u32 + 1 + i * 4 / count).collect();

    for frame in 0..=FRAMES {
        let mut screen = String::with_capacity(text.len() + 64);
        screen.push_str("\x1b[?2026h");
        if frame > 0 && down > 0 {
            screen.push_str(&format!("\x1b[{down}A"));
        }
        if frame > 0 {
            screen.push('\r');
        }
        for (p, clear) in parts.iter().zip(&clear) {
            match p {
                Part::Escape(e) => screen.push_str(e),
                Part::Char(c) if c.is_ascii_graphic() && frame < FRAMES && frame < *clear => {
                    screen.push(CIPHER[random.next() as usize % CIPHER.len()] as char);
                }
                Part::Char(c) => screen.push(*c),
            }
        }
        screen.push_str("\x1b[?2026l");
        out.write_all(screen.as_bytes())?;
        out.flush()?;
        if frame < FRAMES {
            sleep(FRAME);
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = "\x1b[2C\x1b_Ga=T;AAA=\x1b\\\n\n\x1b[2A\x1b[37Cos\x1b[m Arch\r\n\x1b[37Cwm\r\n";

    #[test]
    fn logo_is_kept_apart() {
        let at = text_start(SAMPLE);
        assert_eq!(&SAMPLE[at..at + 9], "\x1b[2A\x1b[37C".get(..9).unwrap());
        assert!(SAMPLE[..at].contains("\x1b_G"));
        assert_eq!(text_start("no logo\n"), 0);
    }

    #[test]
    fn rows_and_round_trip() {
        let p = parts(&SAMPLE[text_start(SAMPLE)..]);
        assert_eq!(rows(&p), 0);
        assert_eq!(rows(&parts("a\nb\n")), 2);
        let back: String = parts(SAMPLE).iter().map(|p| match p { Part::Escape(e) => e.to_string(), Part::Char(c) => c.to_string() }).collect();
        assert_eq!(back, SAMPLE);
    }
}
