//! clip-list - clipboard history (cliphist) for popups/clipboard.qml, as JSON
//! [{line, id, text, image, thumb}]. Images are decoded once into ~/.cache/cliphist/thumbs;
//! the files of removed entries are deleted.

use serde_json::{Value, json};
use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

const IMAGES: &[&str] = &["png", "jpg", "jpeg", "webp", "gif", "bmp"];

/// "[[ binary data 12 KiB png 640x480 ]]" -> the description and the file extension
fn image(body: &str) -> Option<(&str, String)> {
    let about = body.strip_prefix("[[ binary data ")?.strip_suffix(" ]]")?;
    let ext = about.split_whitespace().map(str::to_lowercase).find(|w| IMAGES.contains(&w.as_str()));
    Some((about, ext.unwrap_or("img".into())))
}

fn decode(id: &str, to: &Path) -> bool {
    if to.exists() {
        return true;
    }
    let Ok(out) = Command::new("cliphist").args(["decode", id]).output() else { return false };
    let tmp = to.with_extension("tmp");
    out.status.success() && fs::write(&tmp, out.stdout).is_ok() && fs::rename(tmp, to).is_ok()
}

fn main() {
    let dir = PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".cache/cliphist/thumbs");
    let list = match Command::new("cliphist").arg("list").output() {
        Ok(out) if out.status.success() => out.stdout,
        _ => return println!("[]"), // keep the thumbnails: the history may still be there
    };
    let _ = fs::create_dir_all(&dir);
    let mut live = HashSet::new();
    let mut entries = Vec::new();
    for line in String::from_utf8_lossy(&list).split('\n') {
        let Some((id, body)) = line.split_once('\t') else { continue };
        let (mut text, mut thumb, mut is_image) = (String::new(), String::new(), false);
        if let Some((about, ext)) = image(body).filter(|_| id.bytes().all(|b| b.is_ascii_digit())) {
            let name = format!("{id}.{ext}");
            let file = dir.join(&name);
            if decode(id, &file) {
                thumb = file.to_string_lossy().into_owned();
            }
            live.insert(name);
            (text, is_image) = (format!("Image · {about}"), true);
        } else {
            for word in body.split_whitespace() {
                text += if text.is_empty() { "" } else { " " };
                text += word;
            }
        }
        entries.push(json!({ "line": line, "id": id, "image": is_image, "text": text, "thumb": thumb }));
    }
    for old in fs::read_dir(&dir).into_iter().flatten().flatten() {
        if !old.file_name().to_str().is_some_and(|n| live.contains(n)) {
            let _ = fs::remove_file(old.path());
        }
    }
    println!("{}", Value::Array(entries));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn images() {
        assert_eq!(image("[[ binary data 12 KiB png 640x480 ]]"), Some(("12 KiB png 640x480", "png".into())));
        assert_eq!(image("[[ binary data 3 B ]]"), Some(("3 B", "img".into())));
        assert_eq!(image("plain png text"), None);
    }
}
