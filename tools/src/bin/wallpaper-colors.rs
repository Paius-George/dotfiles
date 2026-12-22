//! wallpaper-colors - the wallpapers in ~/Pictures/Wallpapers as JSON for the picker
//! (config/quickshell/island/wallpicker): [{name, path, thumb, video, hex, bucket}].
//!
//! Every image and video gets a small thumbnail once, so the picker never decodes a 6K
//! original, and the same accent the desktop would take from it (wallpaper-palette), so the
//! color filters agree with the theme. Both live in one file, ~/.cache/wallpaper/thumbs/
//! NAME.MTIME.ACCENT.jpg; files of removed or changed wallpapers are deleted.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::UNIX_EPOCH;

const IMAGES: &[&str] = &["jpg", "jpeg", "png", "webp", "gif"];
const VIDEOS: &[&str] = &["mp4", "webm", "mkv"];
const JOBS: usize = 4; // decoding a 6K image takes ~100 MB
const NEUTRAL: &str = "e6e6e6"; // wallpaper-palette's accent for black-and-white images

struct Wall {
    name: String,
    path: PathBuf,
    video: bool,
    /// NAME.MTIME, the start of the thumbnail's file name
    key: String,
}

/// 2.jpg before 10.png
fn order(name: &str) -> (u64, String) {
    let digits: String = name.chars().take_while(char::is_ascii_digit).collect();
    (digits.parse().unwrap_or(u64::MAX), name.to_lowercase())
}

fn walls(dir: &Path) -> Vec<Wall> {
    let mut out: Vec<Wall> = fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|e| {
            let path = e.path();
            let ext = path.extension()?.to_str()?.to_lowercase();
            let video = VIDEOS.contains(&ext.as_str());
            let meta = fs::metadata(&path).ok()?;
            if !meta.is_file() || !(video || IMAGES.contains(&ext.as_str())) {
                return None;
            }
            let name = e.file_name().into_string().ok()?;
            let time = meta.modified().ok()?.duration_since(UNIX_EPOCH).ok()?.as_secs();
            Some(Wall { key: format!("{name}.{time}"), name, path, video })
        })
        .collect();
    out.sort_by_cached_key(|w| order(&w.name));
    out
}

/// NAME.MTIME.ACCENT.jpg -> (NAME.MTIME, ACCENT)
fn parse(file: &str) -> Option<(&str, &str)> {
    let (key, hex) = file.strip_suffix(".jpg")?.rsplit_once('.')?;
    (hex.len() == 6 && hex.bytes().all(|b| b.is_ascii_hexdigit()) && !key.starts_with(".tmp-")).then_some((key, hex))
}

fn accent(image: &Path) -> Option<String> {
    let tool = std::env::current_exe().ok()?.with_file_name("wallpaper-palette");
    let out = Command::new(tool).arg(image).arg("dark").output().ok()?.stdout;
    let json = String::from_utf8(out).ok()?;
    let (_, rest) = json.split_once(r##""primary":{"default":{"color":"#"##)?;
    rest.get(..6).map(str::to_string)
}

/// The file name of the new thumbnail
fn make(wall: &Wall, dir: &Path) -> Option<String> {
    let tmp = dir.join(format!(".tmp-{}-{}.jpg", std::process::id(), wall.key));
    let done = Command::new("ffmpeg")
        .args(["-v", "error", "-y", "-i"])
        .arg(&wall.path)
        .args(["-frames:v", "1", "-vf", "scale=960:540:force_original_aspect_ratio=increase:flags=area,format=yuvj420p"])
        .args(["-q:v", "3", "-update", "1"])
        .arg(&tmp)
        .status()
        .is_ok_and(|s| s.success());
    let file = done.then(|| format!("{}.{}.jpg", wall.key, accent(&tmp).unwrap_or(NEUTRAL.into())));
    match file {
        Some(file) if fs::rename(&tmp, dir.join(&file)).is_ok() => Some(file),
        _ => {
            let _ = fs::remove_file(&tmp);
            None
        }
    }
}

fn bucket(hex: &str) -> &'static str {
    let v = u32::from_str_radix(hex, 16).unwrap_or(0);
    let [r, g, b] = [v >> 16, v >> 8, v].map(|c| f64::from(c & 255));
    let (max, min) = (r.max(g).max(b), r.min(g).min(b));
    if max - min < max * 0.15 || max == 0.0 {
        return "Monochrome";
    }
    let d = max - min;
    let hue = 60.0 * if max == r { ((g - b) / d).rem_euclid(6.0) } else if max == g { (b - r) / d + 2.0 } else { (r - g) / d + 4.0 };
    match hue {
        h if !(15.0..345.0).contains(&h) => "Red",
        h if h < 42.0 => "Orange",
        h if h < 65.0 => "Yellow",
        h if h < 170.0 => "Green",
        h if h < 250.0 => "Blue",
        h if h < 290.0 => "Purple",
        _ => "Pink",
    }
}

fn quote(s: &str) -> String {
    let mut out = String::from("\"");
    for c in s.chars() {
        match c {
            '"' | '\\' => out.extend(['\\', c]),
            c if c < ' ' => out += &format!("\\u{:04x}", c as u32),
            c => out.push(c),
        }
    }
    out + "\""
}

fn main() {
    let home = PathBuf::from(std::env::var_os("HOME").unwrap_or_default());
    let dir = home.join(".cache/wallpaper/thumbs");
    let _ = fs::create_dir_all(&dir);
    let walls = walls(&home.join("Pictures/Wallpapers"));

    let files: Vec<String> =
        fs::read_dir(&dir).into_iter().flatten().flatten().filter_map(|e| e.file_name().into_string().ok()).collect();
    let mut have: HashMap<String, String> =
        files.iter().filter_map(|f| parse(f).map(|(key, _)| (key.to_string(), f.clone()))).collect();

    let missing: Vec<&Wall> = walls.iter().filter(|w| !have.contains_key(&w.key)).collect();
    let next = AtomicUsize::new(0);
    let made: Vec<(String, String)> = std::thread::scope(|s| {
        let work = || {
            let mut out = Vec::new();
            while let Some(w) = missing.get(next.fetch_add(1, Ordering::Relaxed)) {
                out.extend(make(w, &dir).map(|file| (w.key.clone(), file)));
            }
            out
        };
        let jobs: Vec<_> = (0..JOBS.min(missing.len())).map(|_| s.spawn(work)).collect();
        jobs.into_iter().flat_map(|j| j.join().unwrap_or_default()).collect()
    });
    have.extend(made);

    let live: HashSet<&String> = walls.iter().filter_map(|w| have.get(&w.key)).collect();
    // another run may still be writing its .tmp- files
    for old in files.iter().filter(|f| !live.contains(f) && !f.starts_with(".tmp-")) {
        let _ = fs::remove_file(dir.join(old));
    }

    let items: Vec<String> = walls
        .iter()
        .map(|w| {
            let file = have.get(&w.key);
            let hex = file.and_then(|f| parse(f)).map_or(NEUTRAL, |(_, hex)| hex);
            let thumb = match file {
                Some(f) => dir.join(f).to_string_lossy().into_owned(),
                None if w.video => String::new(),
                None => w.path.to_string_lossy().into_owned(),
            };
            format!(
                r##"{{"name":{},"path":{},"thumb":{},"video":{},"hex":"#{hex}","bucket":"{}"}}"##,
                quote(&w.name),
                quote(&w.path.to_string_lossy()),
                quote(&thumb),
                w.video,
                bucket(hex)
            )
        })
        .collect();
    println!("[{}]", items.join(","));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn thumbnail_names() {
        assert_eq!(parse("a.b.jpg.17.dd6556.jpg"), Some(("a.b.jpg.17", "dd6556")));
        assert_eq!(parse("13.mp4.1796850163.jpg"), None); // made by the old script: 10 digits
        assert_eq!(parse(".tmp-1-a.jpg.17.dd6556.jpg"), None);
    }

    #[test]
    fn buckets_and_order() {
        for (hex, name) in [("dd6556", "Red"), ("a9b938", "Green"), ("4495da", "Blue"), (NEUTRAL, "Monochrome")] {
            assert_eq!(bucket(hex), name, "{hex}");
        }
        assert!(order("2.jpg") < order("10.png") && order("10.png") < order("a.png"));
        assert_eq!(quote("a\"b\\\n"), r#""a\"b\\\u000a""#);
    }
}
