//! windows-list - open windows for the switcher and the overview (popups/windows.qml, overview.qml).
//!
//!   windows-list                   JSON, last used first
//!   windows-list --focus ADDRESS   go to it
//!   windows-list --close ADDRESS   close it

use serde_json::{Value, json};
use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::path::{Path, PathBuf};
use std::process::exit;
use std::time::Duration;

const PAPIRUS: &str = "/usr/share/icons/Papirus-Dark/48x48/apps";
/// Window classes whose .desktop file has another name
const ICONS: &[(&str, &str)] = &[
    ("zen", "zen-browser"),
    ("kitty", "kitty"),
    ("tui-float", "utilities-terminal"),
    ("thunar", "org.xfce.thunar"),
    ("mpv", "mpv"),
    ("virt-manager", "virt-manager"),
];

fn hyprland(request: &str) -> Option<Vec<u8>> {
    let dir = PathBuf::from(std::env::var_os("XDG_RUNTIME_DIR")?).join("hypr").join(std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE")?);
    let mut s = UnixStream::connect(dir.join(".socket.sock")).ok()?;
    s.set_read_timeout(Some(Duration::from_secs(2))).ok()?;
    s.write_all(request.as_bytes()).ok()?;
    let mut out = Vec::new();
    s.read_to_end(&mut out).ok()?;
    Some(out)
}

/// (name in lower case, icon file): the fixed ones, then the launcher's list
fn icons() -> Vec<(String, String)> {
    let mut out: Vec<(String, String)> = ICONS
        .iter()
        .map(|(class, icon)| (class.to_string(), format!("{PAPIRUS}/{icon}.svg")))
        .filter(|(_, file)| Path::new(file).is_file())
        .collect();
    let cache = PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join(".cache/launcher/apps.json");
    let apps = std::fs::read(cache).ok().and_then(|b| serde_json::from_slice::<Value>(&b).ok()).unwrap_or_default();
    for a in apps["apps"].as_array().into_iter().flatten() {
        let get = |k: &str| a[k].as_str().unwrap_or("").to_lowercase();
        let icon = a["icon"].as_str().unwrap_or("");
        for name in [get("id").trim_end_matches(".desktop").to_string(), get("name")] {
            if !icon.is_empty() && !name.is_empty() {
                out.push((name, icon.to_string()));
            }
        }
    }
    out
}

fn icon(class: &str, icons: &[(String, String)]) -> String {
    let c = class.to_lowercase();
    let exact = icons.iter().find(|(name, _)| *name == c);
    exact.or_else(|| icons.iter().find(|(name, _)| name.contains(&c) || c.contains(name.as_str()))).map_or(String::new(), |i| i.1.clone())
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if let [flag, address] = &args[..] {
        // it ends up inside a Lua expression: only a window address may pass
        let valid = address.strip_prefix("0x").is_some_and(|a| !a.is_empty() && a.bytes().all(|b| b.is_ascii_hexdigit()));
        let call = match flag.as_str() {
            "--focus" if valid => "focus",
            "--close" if valid => "window.close",
            _ => exit(1),
        };
        let done = hyprland(&format!(r#"/dispatch hl.dsp.{call}({{ window = "address:{address}" }})"#));
        exit(i32::from(done.as_deref() != Some(b"ok")));
    }

    let ask = |what| hyprland(what).and_then(|b| serde_json::from_slice::<Value>(&b).ok()).unwrap_or_default();
    let (clients, active) = (ask("j/clients"), ask("j/activewindow"));
    let icons = icons();
    let mut out: Vec<Value> = clients
        .as_array()
        .into_iter()
        .flatten()
        .filter(|c| c["mapped"] != false)
        .map(|c| {
            let text = |k: &str| c[k].as_str().filter(|s| !s.is_empty());
            let class = text("class").or(text("initialClass")).unwrap_or("window");
            let title = text("title").unwrap_or(class);
            let id = c["workspace"]["id"].as_i64().unwrap_or(0);
            let special = c["workspace"]["name"].as_str().is_some_and(|n| n.starts_with("special:"));
            let ws = if special { "S".to_string() } else { id.to_string() };
            json!({
                "address": c["address"], "cls": class, "title": title, "ws": ws, "wsId": id,
                "active": c["address"] == active["address"],
                "floating": c["floating"] == true,
                "focusId": c["focusHistoryID"].as_i64().unwrap_or(999),
                "icon": icon(class, &icons),
                "search": format!("{title} {class} {ws}").to_lowercase(),
            })
        })
        .collect();
    out.sort_by_key(|w| w["focusId"].as_i64());
    println!("{}", Value::Array(out));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exact_icon_before_similar() {
        let list = [("kitty-extra", "a"), ("kitty", "b"), ("org.gnome.files", "c")].map(|(n, i)| (n.to_string(), i.to_string()));
        assert_eq!(icon("kitty", &list), "b");
        assert_eq!(icon("Files", &list), "c");
        assert_eq!(icon("nothing", &list), "");
    }
}
