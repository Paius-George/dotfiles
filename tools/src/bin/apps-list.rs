//! apps-list - installed apps for the launcher (popups/launcher.qml).
//!
//!   apps-list                  JSON [{id, name, desc, exec, icon, terminal, search}], recent first
//!   apps-list --launch ID      remember it as recent and start it through uwsm
//!
//! The .desktop files are read again only when one of their folders changed; the list is kept
//! in ~/.cache/launcher/apps.json (windows-list takes its icons from there).

use serde_json::{Value, json};
use std::collections::{HashMap, HashSet};
use std::fs;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio, exit};
use std::time::UNIX_EPOCH;

const APPS: &[&str] = &[
    "~/.local/share/applications",
    "~/.local/share/flatpak/exports/share/applications",
    "/usr/local/share/applications",
    "/var/lib/flatpak/exports/share/applications",
    "/usr/share/applications",
];
const ICONS: &[&str] = &[
    "~/.local/share/icons/Papirus-Dark",
    "/usr/share/icons/Papirus-Dark",
    "/usr/share/icons/Papirus",
    "~/.local/share/icons/hicolor",
    "/usr/share/icons/hicolor",
];
const SIZES: &[&str] = &[
    "48x48/apps", "64x64/apps", "scalable/apps", "32x32/apps", "128x128/apps",
    "256x256/apps", "48x48/categories", "48x48/places", "48x48/mimetypes",
];
const RECENT: usize = 40;

fn home(path: &str) -> PathBuf {
    match path.strip_prefix("~/") {
        Some(rest) => PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(rest),
        None => path.into(),
    }
}

/// Sorted file names of a folder; empty when there is none
fn names(dir: &Path) -> Vec<String> {
    let mut out: Vec<String> =
        fs::read_dir(dir).into_iter().flatten().flatten().filter_map(|e| e.file_name().into_string().ok()).collect();
    out.sort();
    out
}

/// Icon name -> file, the first folder wins
fn icons() -> HashMap<String, PathBuf> {
    let mut dirs: Vec<PathBuf> = ICONS.iter().flat_map(|r| SIZES.iter().map(|s| home(r).join(s))).collect();
    dirs.push("/usr/share/pixmaps".into());
    let mut out = HashMap::new();
    for dir in dirs {
        for name in names(&dir) {
            if let Some((stem, "svg" | "png" | "xpm")) = name.rsplit_once('.') {
                out.entry(stem.to_string()).or_insert_with(|| dir.join(&name));
            }
        }
    }
    out
}

/// The [Desktop Entry] section; translated keys (Name[ro]) stay apart under their full name
fn entry(text: &str) -> HashMap<&str, &str> {
    text.lines()
        .map(str::trim)
        .skip_while(|l| *l != "[Desktop Entry]")
        .skip(1)
        .take_while(|l| !l.starts_with('['))
        .filter(|l| !l.starts_with('#'))
        .filter_map(|l| l.split_once('='))
        .map(|(k, v)| (k.trim(), v.trim()))
        .collect()
}

/// Exec without its field codes (%U, %f ...)
fn clean(exec: &str) -> String {
    let mut out = String::new();
    let mut chars = exec.chars();
    while let Some(c) = chars.next() {
        match c {
            '%' => out.extend(chars.next().filter(|c| *c == '%')),
            c => out.push(c),
        }
    }
    out.trim().to_string()
}

/// Splits a command like a shell does: quotes and backslashes
fn split(command: &str) -> Vec<String> {
    let (mut out, mut word, mut started, mut quote) = (Vec::new(), String::new(), false, None);
    let mut chars = command.chars().peekable();
    while let Some(c) = chars.next() {
        match (quote, c) {
            (Some(q), c) if c == q => quote = None,
            (Some('"'), '\\') if matches!(chars.peek(), Some('"' | '\\' | '$' | '`')) => word.extend(chars.next()),
            (Some(_), c) => word.push(c),
            (None, '"' | '\'') => (quote, started) = (Some(c), true),
            (None, '\\') => {
                word.extend(chars.next());
                started = true;
            }
            (None, c) if c.is_whitespace() => {
                if started {
                    out.push(std::mem::take(&mut word));
                }
                started = false;
            }
            (None, c) => {
                word.push(c);
                started = true;
            }
        }
    }
    if started {
        out.push(word);
    }
    out
}

fn scan() -> Vec<Value> {
    let icons = icons();
    let (mut seen, mut out) = (HashSet::new(), Vec::new());
    for dir in APPS.iter().map(|d| home(d)) {
        for id in names(&dir) {
            let Some(stem) = id.strip_suffix(".desktop") else { continue };
            let Ok(bytes) = fs::read(dir.join(&id)) else { continue };
            let text = String::from_utf8_lossy(&bytes);
            let e = entry(&text);
            let get = |k: &str| e.get(k).copied().unwrap_or("");
            let yes = |k: &str| get(k).eq_ignore_ascii_case("true");
            if seen.contains(&id) || get("Type") != "Application" {
                continue;
            }
            // a hidden entry in the user's folder also hides the system's one
            let hidden = yes("NoDisplay") || yes("Hidden");
            let (name, exec) = (get("Name"), clean(get("Exec")));
            if !hidden && (name.is_empty() || exec.is_empty()) {
                continue;
            }
            seen.insert(id.clone());
            if hidden {
                continue;
            }
            let desc = if get("Comment").is_empty() { get("GenericName") } else { get("Comment") };
            let icon = get("Icon");
            let icon = if icon.starts_with('/') && Path::new(icon).is_file() {
                icon.to_string()
            } else {
                let file = icons.get(icon).or_else(|| icons.get(&icon.to_lowercase()));
                file.map(|f| f.to_string_lossy().into_owned()).unwrap_or_default()
            };
            let words = [name, desc, &get("Keywords").replace(';', " "), &get("Categories").replace(';', " "), stem].join(" ");
            out.push(json!({
                "id": id, "name": name, "desc": desc, "exec": exec, "icon": icon,
                "terminal": yes("Terminal"), "search": words.to_lowercase(),
            }));
        }
    }
    out
}

fn save(path: &Path, text: &str) {
    let tmp = path.with_extension(format!("tmp{}", std::process::id()));
    if fs::write(&tmp, text).is_ok() {
        let _ = fs::rename(tmp, path);
    }
}

fn apps(cache: &Path) -> Vec<Value> {
    let sig: Vec<String> = APPS
        .iter()
        .map(|d| home(d))
        .filter_map(|d| {
            let time = fs::metadata(&d).ok()?.modified().ok()?.duration_since(UNIX_EPOCH).ok()?;
            Some(format!("{}:{}", d.display(), time.as_nanos()))
        })
        .collect();
    let sig = sig.join("|");
    let old = fs::read(cache.join("apps.json")).ok().and_then(|b| serde_json::from_slice::<Value>(&b).ok());
    if let Some(mut old) = old.filter(|o| o["sig"] == sig.as_str())
        && let Value::Array(apps) = old["apps"].take()
    {
        return apps;
    }
    let apps = scan();
    let _ = fs::create_dir_all(cache);
    save(&cache.join("apps.json"), &json!({ "sig": sig, "apps": apps }).to_string());
    apps
}

fn main() {
    let cache = home("~/.cache/launcher");
    let mut apps = apps(&cache);
    let recent = fs::read_to_string(cache.join("history")).unwrap_or_default();
    let recent: Vec<&str> = recent.lines().map(str::trim).filter(|l| !l.is_empty()).collect();

    let args: Vec<String> = std::env::args().skip(1).collect();
    if let [flag, id] = &args[..]
        && flag == "--launch"
    {
        let Some(app) = apps.iter().find(|a| a["id"] == id.as_str()) else { exit(1) };
        let argv = split(app["exec"].as_str().unwrap_or(""));
        if argv.is_empty() {
            exit(1);
        }
        let list: Vec<&str> = std::iter::once(id.as_str()).chain(recent.into_iter().filter(|r| r != id)).take(RECENT).collect();
        save(&cache.join("history"), &(list.join("\n") + "\n"));
        let mut run = Command::new("uwsm");
        run.args(["app", "--"]);
        if app["terminal"] == true {
            run.args(["kitty", "-e"]);
        }
        run.args(argv).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).process_group(0);
        exit(i32::from(run.spawn().is_err()));
    }

    apps.sort_by_cached_key(|a| {
        let rank = recent.iter().position(|r| a["id"] == *r).unwrap_or(usize::MAX);
        (rank, a["name"].as_str().unwrap_or("").to_lowercase())
    });
    println!("{}", Value::Array(apps));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exec_lines() {
        assert_eq!(clean("zen %U"), "zen");
        assert_eq!(clean("a 100%% %f b"), "a 100%  b");
        assert_eq!(split(r#"sh -c "echo \"a b\"" 'c d' e\ f """#), ["sh", "-c", "echo \"a b\"", "c d", "e f", ""]);
    }

    #[test]
    fn only_the_main_section() {
        let e = entry("# x\n[Desktop Entry]\nName=App\nName[ro]=Alt\nExec=a --b=c\n[Desktop Action new]\nName=Other\n");
        assert_eq!((e["Name"], e["Exec"], e["Name[ro]"]), ("App", "a --b=c", "Alt"));
    }
}
