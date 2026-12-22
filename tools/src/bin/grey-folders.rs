//! grey-folders - an icon theme for GTK and Qt: Papirus-Dark with grey folders.
//!
//! Writes ~/.local/share/icons/Papirus-Dark-Grey: links to Papirus's own grey folders and
//! nothing else, everything it does not have comes from Papirus-Dark. Needs no root, and is
//! only run again when Papirus gets new folder icons (install.sh runs it).

use std::fs;
use std::os::unix::fs::symlink;
use std::path::{Path, PathBuf};

const SOURCE: &str = "/usr/share/icons/Papirus-Dark";
const SIZES: [u32; 6] = [16, 22, 24, 32, 48, 64];

/// The grey icon that replaces an icon whose file is `target` ("folder-blue-music.svg")
fn grey(target: &str) -> Option<String> {
    let (kind, rest) = target.split_once("-blue")?;
    matches!(kind, "folder" | "user").then(|| format!("{kind}-grey{rest}"))
}

fn link_size(dir: &str, out: &Path) -> std::io::Result<usize> {
    let from = Path::new(SOURCE).join(dir).join("places");
    let to = out.join(dir).join("places");
    fs::create_dir_all(&to)?;
    let mut n = 0;
    for entry in fs::read_dir(&from)?.flatten() {
        let name = entry.file_name();
        let Ok(real) = fs::canonicalize(entry.path()) else { continue };
        let Some(icon) = real.file_name().and_then(|f| f.to_str()).and_then(grey) else { continue };
        let icon = real.with_file_name(icon);
        if name.to_string_lossy().contains("-blue") || !icon.exists() {
            continue;
        }
        symlink(icon, to.join(name))?;
        n += 1;
    }
    Ok(n)
}

fn index() -> String {
    let dirs = || SIZES.iter().flat_map(|&s| [(s, 1), (s, 2)]);
    let name = |(s, x): (u32, u32)| format!("{s}x{s}{}/places", if x == 2 { "@2x" } else { "" });
    let list: Vec<_> = dirs().map(name).collect();
    let mut text = format!(
        "[Icon Theme]\nName=Papirus-Dark-Grey\nComment=Papirus-Dark with grey folders (made by grey-folders)\n\
         Inherits=Papirus-Dark,hicolor\nFollowsColorScheme=true\nDirectories={}\n",
        list.join(",")
    );
    for (s, x) in dirs() {
        // the largest one also serves every bigger size
        let max = if s == 64 { 256 } else { s };
        text += &format!("\n[{}]\nContext=Places\nSize={s}\nScale={x}\nMinSize={s}\nMaxSize={max}\nType=Scalable\n", name((s, x)));
    }
    text
}

fn main() -> std::io::Result<()> {
    let home = std::env::var("HOME").expect("HOME is not set");
    let out = PathBuf::from(home).join(".local/share/icons/Papirus-Dark-Grey");
    if !Path::new(SOURCE).exists() {
        eprintln!("grey-folders: {SOURCE} not found (package papirus-icon-theme)");
        std::process::exit(1);
    }
    if out.exists() {
        fs::remove_dir_all(&out)?; // only ever holds what this program wrote
    }
    let mut n = 0;
    for s in SIZES {
        for suffix in ["", "@2x"] {
            n += link_size(&format!("{s}x{s}{suffix}"), &out)?;
        }
    }
    fs::write(out.join("index.theme"), index())?;
    println!("{} ({n} icons)", out.display());
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_blue_folders_are_replaced() {
        assert_eq!(grey("folder-blue-music.svg").as_deref(), Some("folder-grey-music.svg"));
        assert_eq!(grey("folder-blue.svg").as_deref(), Some("folder-grey.svg"));
        assert_eq!(grey("user-blue-home.svg").as_deref(), Some("user-grey-home.svg"));
        assert_eq!(grey("network-server.svg"), None);
        assert_eq!(grey("folder-red.svg"), None);
    }
}
