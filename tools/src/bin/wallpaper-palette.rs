//! wallpaper-palette IMAGE dark|light [ACCENT] - color the whole desktop from the wallpaper.
//!
//! Like pywal, the colors come from the image itself: the backgrounds take its tint and the
//! terminal's 16 colors are its strongest hues. Unlike pywal, every color is moved to a
//! lightness that can be read on the background, and red and green stay red and green
//! (errors, diffs). The strongest hue is the accent: a small red gate on a grey sea counts
//! more than the sea. Black-and-white wallpapers get greys and ACCENT: one of the names that
//! `wallpaper-palette --accents dark|light` prints with their colors (the control center
//! offers them). It is ignored when the image has a color of its own.
//!
//! The colors are written into the templates listed in ~/.config/theme/targets.conf, which
//! also explains their syntax. Prints "yes" for a black-and-white image, else "no".
//! ffmpeg does the decoding, so every image and video format works.
//!   --print   show the colors instead of writing anything

use std::collections::HashMap;
use std::path::PathBuf;
use std::process::{Command, exit};
use std::{env, fs};

const W: usize = 128;
const H: usize = 80; // the screen's 16:10, cropped like awww does

/// Greys: (name, dark, light, how much of the wallpaper's tint they take)
const GREYS: &[(&str, &str, &str, f64)] = &[
    ("surface", "#0d0d0f", "#f4f4f5", 1.0),
    ("surface_container_lowest", "#09090a", "#ffffff", 0.8),
    ("surface_container_low", "#121214", "#f9f9fa", 1.0),
    ("surface_container", "#17171a", "#ebebed", 1.1),
    ("surface_container_high", "#222226", "#e0e0e3", 1.2),
    ("surface_container_highest", "#2c2c31", "#d4d4d9", 1.3),
    ("on_surface", "#ececee", "#141416", 0.4),
    ("on_surface_variant", "#8f8f97", "#5c5c64", 0.9),
    ("outline", "#5e5e66", "#8f8f97", 1.1),
    ("outline_variant", "#2c2c30", "#d0d0d5", 1.3),
    ("inverse_surface", "#ececee", "#141416", 0.4),
    ("inverse_on_surface", "#0d0d0f", "#f4f4f5", 1.0),
    ("on_primary", "#0d0d0f", "#ffffff", 0.0),
    ("on_tertiary", "#0d0d0f", "#ffffff", 0.0),
    ("on_primary_container", "#ececee", "#141416", 0.0),
    ("secondary_container", "#2c2c31", "#d4d4d9", 1.3),
    ("on_secondary_container", "#ececee", "#141416", 0.4),
];

/// Never from the wallpaper: they mean something, or are plain black
const FIXED: &[(&str, &str, &str)] = &[
    ("shadow", "#000000", "#000000"),
    ("error", "#e5484d", "#c62a2f"),
    ("on_error", "#0d0d0f", "#ffffff"),
    ("color1", "#e5484d", "#c92a2a"),
    ("color9", "#f2777a", "#a61e4d"),
    ("color2", "#8fb573", "#2b8a3e"),
    ("color10", "#a9cc8f", "#237032"),
];

/// Used where the wallpaper has nothing to offer (black-and-white): yellow stays yellow, the
/// rest is grey
const PLAIN: &[(&str, &str, &str)] = &[
    ("secondary", "#a4a4ac", "#5c5c64"),
    ("tertiary", "#c6c6cc", "#3f3f46"),
    ("color3", "#d6a950", "#b06c00"),
    ("color11", "#e6c27a", "#8f5600"),
    ("color5", "#9d9da6", "#5c5c64"),
    ("color13", "#b9b9c1", "#44444b"),
    ("color6", "#b0b0b8", "#6a6a72"),
    ("color14", "#cfcfd5", "#505058"),
];

/// Accents to choose from for black-and-white wallpapers, with their hue
const ACCENTS: &[(&str, f64)] =
    &[("red", 25.0), ("orange", 55.0), ("yellow", 90.0), ("green", 140.0), ("cyan", 200.0), ("blue", 250.0), ("violet", 300.0)];

/// Lightness, chroma, hue (degrees)
#[derive(Clone, Copy)]
struct Lch {
    l: f64,
    c: f64,
    h: f64,
}

fn from_rgb(p: &[u8]) -> Lch {
    let lin = |v: u8| {
        let v = f64::from(v) / 255.0;
        if v <= 0.04045 { v / 12.92 } else { ((v + 0.055) / 1.055).powf(2.4) }
    };
    let (r, g, b) = (lin(p[0]), lin(p[1]), lin(p[2]));
    let l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b).cbrt();
    let m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b).cbrt();
    let s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b).cbrt();
    let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
    let b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
    Lch {
        l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        c: a.hypot(b),
        h: b.atan2(a).to_degrees().rem_euclid(360.0),
    }
}

fn from_hex(hex: &str) -> Lch {
    let v = u32::from_str_radix(hex.trim_start_matches('#'), 16).unwrap_or(0);
    from_rgb(&[(v >> 16) as u8, (v >> 8) as u8, v as u8])
}

/// None when the color is outside the screen's gamut
fn to_hex(Lch { l, c, h }: Lch) -> Option<String> {
    let (a, b) = (c * h.to_radians().cos(), c * h.to_radians().sin());
    let x = (l + 0.3963377774 * a + 0.2158037573 * b).powi(3);
    let y = (l - 0.1055613458 * a - 0.0638541728 * b).powi(3);
    let z = (l - 0.0894841775 * a - 1.2914855480 * b).powi(3);
    let mut out = String::from("#");
    for v in [
        4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z,
        -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z,
        -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z,
    ] {
        if !(-0.0005..=1.0005).contains(&v) {
            return None;
        }
        let v = v.clamp(0.0, 1.0);
        let v = if v <= 0.0031308 { 12.92 * v } else { 1.055 * v.powf(1.0 / 2.4) - 0.055 };
        out += &format!("{:02x}", (v * 255.0).round() as u8);
    }
    Some(out)
}

fn hue_distance(a: f64, b: f64) -> f64 {
    ((a - b + 180.0).rem_euclid(360.0) - 180.0).abs()
}

struct Accent {
    primary: String,
    /// a darker (dark mode) or paler (light mode) version for selections
    container: String,
}

/// Highest chroma up to `c` that the screen can show
fn fit(l: f64, mut c: f64, h: f64) -> String {
    loop {
        if let Some(hex) = to_hex(Lch { l, c, h }) {
            return hex;
        }
        c -= 0.004;
    }
}

fn neutral(light: bool) -> Accent {
    let (p, c) = if light { ("#26262a", "#d4d4d9") } else { ("#e6e6e6", "#34343a") };
    Accent { primary: p.into(), container: c.into() }
}

fn tinted(h: f64, c: f64, light: bool) -> Accent {
    // yellow to green need more light to look as bright as red or blue
    let l = match (light, h > 60.0 && h < 200.0) {
        (true, _) => 0.52,
        (false, true) => 0.75,
        (false, false) => 0.65,
    };
    Accent { primary: fit(l, c, h), container: fit(if light { 0.86 } else { 0.34 }, c * 0.45, h) }
}

fn chosen(name: &str, light: bool) -> Option<Accent> {
    ACCENTS.iter().find(|(n, _)| *n == name).map(|&(_, h)| tinted(h, 0.16, light))
}

/// Direction and strength of a set of colors, averaged around the hue circle
fn mean_hue<'a>(px: impl Iterator<Item = &'a Lch>) -> (f64, f64) {
    let (x, y, n) = px.fold((0.0, 0.0, 0.0), |(x, y, n), p| {
        let w = p.c * p.c;
        (x + w * p.h.to_radians().cos(), y + w * p.h.to_radians().sin(), n + w)
    });
    (y.atan2(x).to_degrees().rem_euclid(360.0), if n > 0.0 { x.hypot(y) / n } else { 0.0 })
}

/// Up to four hues of the image that are clearly apart, the one that stands out most first.
/// Each with the chroma of its vivid pixels. Empty for a black-and-white image.
fn hues(px: &[Lch]) -> Vec<(f64, f64)> {
    let colored: Vec<Lch> = px.iter().copied().filter(|p| p.c > 0.05 && p.l > 0.15 && p.l < 0.95).collect();
    if colored.is_empty() || (colored.len() as f64) < px.len() as f64 * 0.003 {
        // pale all over, but clearly of one color (a photo in teal haze) is not black-and-white
        let (h, agreement) = mean_hue(px.iter());
        let average = px.iter().map(|p| p.c).sum::<f64>() / px.len().max(1) as f64;
        return if agreement > 0.8 && average > 0.018 { vec![(h, average)] } else { Vec::new() };
    }
    // 10-degree hue bins; the cube makes vivid pixels outweigh large dull areas
    let mut bins = [0.0; 36];
    for p in &colored {
        bins[(p.h / 10.0) as usize % 36] += p.c.powi(3);
    }
    let score = |i: usize| bins[(i + 35) % 36] * 0.5 + bins[i] + bins[(i + 1) % 36] * 0.5;
    let center = |i: usize| i as f64 * 10.0 + 5.0;

    let mut found: Vec<(f64, f64)> = Vec::new();
    let mut strongest = 0.0;
    while found.len() < 4 {
        let free = (0..36).filter(|&i| found.iter().all(|&(h, _)| hue_distance(h, center(i)) >= 35.0));
        let Some(top) = free.max_by(|&a, &b| score(a).total_cmp(&score(b))) else { break };
        if found.is_empty() {
            strongest = score(top);
        }
        let mut near: Vec<Lch> = colored.iter().copied().filter(|p| hue_distance(p.h, center(top)) <= 15.0).collect();
        // a few stray pixels are not a color of the wallpaper
        if near.is_empty() || score(top) < strongest * 0.01 {
            break;
        }
        let h = mean_hue(near.iter()).0;
        near.sort_by(|a, b| a.c.total_cmp(&b.c));
        found.push((h, near[near.len() * 9 / 10].c));
    }
    found
}

/// Hue and chroma for the backgrounds: what the whole image leans towards
fn tint(px: &[Lch]) -> (f64, f64) {
    let (h, agreement) = mean_hue(px.iter());
    let average = px.iter().map(|p| p.c).sum::<f64>() / px.len().max(1) as f64;
    (h, (average * agreement * 0.45).clamp(0.008, 0.026))
}

type Colors = HashMap<String, String>;

fn palette(px: &[Lch], light: bool, choice: &str) -> (Colors, bool) {
    let found = hues(px);
    let pick = |d: &str, l: &str| if light { l.to_string() } else { d.to_string() };
    let mut out: Colors = FIXED.iter().map(|&(n, d, l)| (n.into(), pick(d, l))).collect();

    let (tint_h, tint_c) = if found.is_empty() { (0.0, 0.0) } else { tint(px) };
    for &(name, d, l, share) in GREYS {
        let hex = pick(d, l);
        let base = from_hex(&hex);
        let c = tint_c * share * if light { 0.5 } else { 1.0 };
        out.insert(name.into(), if c > 0.0 && base.l < 0.999 { fit(base.l, c, tint_h) } else { hex });
    }

    let accent = match found.first() {
        Some(&(h, vivid)) => tinted(h, (vivid * 1.4).clamp(if vivid > 0.05 { 0.13 } else { 0.08 }, 0.2), light),
        None => chosen(choice, light).unwrap_or_else(|| neutral(light)),
    };
    if found.is_empty() {
        out.extend(PLAIN.iter().map(|&(n, d, l)| (n.to_string(), pick(d, l))));
    } else {
        // three more colors. An image with fewer hues gets relatives of the accent.
        let (h0, c0) = found[0];
        let mut rest: Vec<(f64, f64)> = found[1..].to_vec();
        for turn in [28.0, -28.0, 56.0] {
            if rest.len() == 3 {
                break;
            }
            let h = (h0 + turn).rem_euclid(360.0);
            if rest.iter().all(|&(r, _)| hue_distance(r, h) >= 20.0) {
                rest.push((h, c0 * 0.6));
            }
        }
        while rest.len() < 3 {
            rest.push((h0, c0 * 0.35));
        }
        let normal = |(h, c): (f64, f64)| fit(if light { 0.5 } else { 0.74 }, (c * 1.1).clamp(0.05, 0.14), h);
        let bright = |(h, c): (f64, f64)| fit(if light { 0.42 } else { 0.83 }, (c * 0.9).clamp(0.04, 0.11), h);
        out.insert("secondary".into(), normal(rest[0]));
        out.insert("tertiary".into(), normal(rest[1]));
        // each goes where a terminal expects something close: yellow, magenta, cyan
        let slots = [(3, 90.0), (5, 330.0), (6, 200.0)];
        let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]];
        let far = |o: &[usize; 3]| (0..3).map(|i| hue_distance(rest[o[i]].0, slots[i].1)).sum::<f64>();
        let best = orders.iter().min_by(|a, b| far(a).total_cmp(&far(b))).unwrap_or(&orders[0]);
        for (i, (slot, _)) in slots.iter().enumerate() {
            out.insert(format!("color{slot}"), normal(rest[best[i]]));
            out.insert(format!("color{}", slot + 8), bright(rest[best[i]]));
        }
    }
    for (name, from) in [("color0", "surface_container_high"), ("color8", "outline"), ("color7", "on_surface_variant"), ("color15", "on_surface")] {
        let v = out[from].clone();
        out.insert(name.into(), v);
    }
    for name in ["primary", "color4", "color12"] {
        out.insert(name.into(), accent.primary.clone());
    }
    out.insert("primary_container".into(), accent.container);
    (out, found.is_empty())
}

/// Replaces {{name}}, {{name.strip}}, {{name.red}}... Err: the first name it does not know.
fn fill(template: &str, vars: &Colors) -> Result<String, String> {
    let (mut out, mut rest) = (String::with_capacity(template.len()), template);
    while let Some(start) = rest.find("{{") {
        out += &rest[..start];
        let Some(len) = rest[start..].find("}}") else { break };
        let key = &rest[start + 2..start + len];
        let (name, form) = key.split_once('.').unwrap_or((key, ""));
        let value = vars.get(name).ok_or_else(|| key.to_string())?;
        let part = |i: usize| value.get(i..i + 2).and_then(|v| u8::from_str_radix(v, 16).ok()).map(|v| v.to_string());
        out += &match form {
            "" => Some(value.clone()),
            "strip" => Some(value.trim_start_matches('#').to_string()),
            "red" => part(1),
            "green" => part(3),
            "blue" => part(5),
            _ => None,
        }
        .ok_or_else(|| key.to_string())?;
        rest = &rest[start + len + 2..];
    }
    Ok(out + rest)
}

/// Fills every template of targets.conf, then runs the commands listed there, each once.
/// Returns false if something could not be written; the others are still done.
fn write_all(dir: &str, vars: &Colors) -> bool {
    let home = env::var("HOME").unwrap_or_default();
    let path = |p: &str| PathBuf::from(p.trim().replacen('~', &home, 1));
    let Ok(list) = fs::read_to_string(format!("{dir}/targets.conf")) else {
        eprintln!("wallpaper-palette: cannot read {dir}/targets.conf");
        return false;
    };
    let (mut ok, mut hooks) = (true, Vec::new());
    for line in list.lines().map(str::trim).filter(|l| !l.is_empty() && !l.starts_with('#')) {
        if let Some(hook) = line.strip_prefix('!') {
            hooks.push(hook.trim().to_string());
            continue;
        }
        let (optional, line) = line.strip_prefix('?').map_or((false, line), |l| (true, l));
        let Some((name, target)) = line.split_once("->") else {
            eprintln!("wallpaper-palette: targets.conf: not a target: {line}");
            ok = false;
            continue;
        };
        let target = path(target);
        let parent = target.parent().unwrap_or(&target);
        if optional && !parent.exists() {
            continue;
        }
        let done = fs::read_to_string(format!("{dir}/templates/{}", name.trim()))
            .map_err(|e| e.to_string())
            .and_then(|t| fill(&t, vars).map_err(|k| format!("unknown color {{{{{k}}}}}")))
            .and_then(|text| {
                // the same text again would only make programs reload for nothing
                if fs::read_to_string(&target).is_ok_and(|old| old == text) {
                    return Ok(());
                }
                fs::create_dir_all(parent).and_then(|()| fs::write(&target, text)).map_err(|e| e.to_string())
            });
        if let Err(e) = done {
            eprintln!("wallpaper-palette: {}: {e}", name.trim());
            ok = false;
        }
    }
    for hook in hooks {
        let _ = Command::new("sh").args(["-c", &hook]).status();
    }
    ok
}

fn pixels(path: &str) -> Option<Vec<Lch>> {
    let vf = format!("scale={W}:{H}:force_original_aspect_ratio=increase:flags=area,crop={W}:{H}");
    let out = Command::new("ffmpeg")
        .args(["-loglevel", "error", "-i", path, "-frames:v", "1", "-vf", &vf])
        .args(["-f", "rawvideo", "-pix_fmt", "rgb24", "-"])
        .output()
        .ok()?;
    (out.stdout.len() == W * H * 3).then(|| out.stdout.chunks_exact(3).map(from_rgb).collect())
}

fn main() {
    let mut args: Vec<String> = env::args().skip(1).collect();
    let print = args.iter().position(|a| a == "--print").map(|i| args.remove(i)).is_some();
    let (path, mode, choice) = match args.iter().map(String::as_str).collect::<Vec<_>>()[..] {
        ["--accents", mode] => {
            let light = mode == "light";
            println!("gray {}", neutral(light).primary);
            for (name, _) in ACCENTS {
                println!("{name} {}", chosen(name, light).map_or(String::new(), |a| a.primary));
            }
            return;
        }
        [path, mode @ ("dark" | "light")] => (path, mode, ""),
        [path, mode @ ("dark" | "light"), choice] => (path, mode, choice),
        _ => {
            eprintln!("usage: wallpaper-palette [--print] IMAGE dark|light [ACCENT] | --accents dark|light");
            exit(1);
        }
    };
    // unreadable image: neutral colors, so a theme can still be made
    let (mut vars, grey) = palette(&pixels(path).unwrap_or_default(), mode == "light", choice);
    if print {
        let mut list: Vec<_> = vars.iter().collect();
        list.sort();
        list.iter().for_each(|(name, hex)| println!("{name} {hex}"));
        return;
    }
    vars.insert("image".into(), path.into());
    vars.insert("mode".into(), mode.into());
    let dir = env::var("THEME_DIR").unwrap_or_else(|_| format!("{}/.config/theme", env::var("HOME").unwrap_or_default()));
    let ok = write_all(&dir, &vars);
    println!("{}", if grey { "yes" } else { "no" });
    exit(i32::from(!ok));
}

#[cfg(test)]
mod tests {
    use super::*;

    /// WCAG contrast
    fn contrast(a: &str, b: &str) -> f64 {
        let y = |hex: &str| {
            let v = u32::from_str_radix(&hex[1..], 16).unwrap();
            let lin = |v: u32| ((f64::from(v & 255) / 255.0 + 0.055) / 1.055).powf(2.4);
            0.2126 * lin(v >> 16) + 0.7152 * lin(v >> 8) + 0.0722 * lin(v)
        };
        let (a, b) = (y(a), y(b));
        (a.max(b) + 0.05) / (a.min(b) + 0.05)
    }

    #[test]
    fn grey_images_take_the_chosen_accent() {
        let grey = vec![from_rgb(&[90, 90, 90]); 100];
        assert!(palette(&grey, false, "").1);
        assert!(!palette(&vec![from_rgb(&[200, 40, 30]); 100], false, "").1);
        assert!(!palette(&vec![from_rgb(&[120, 145, 140]); 100], false, "").1); // pale teal
        for (name, _) in ACCENTS {
            assert_ne!(palette(&grey, false, name).0["primary"], neutral(false).primary);
        }
        assert_eq!(palette(&grey, false, "gray").0["primary"], neutral(false).primary);
        assert_eq!(palette(&grey, false, "red").0["surface"], "#0d0d0f"); // no tint
    }

    #[test]
    fn every_wallpaper_gives_readable_colors() {
        for light in [false, true] {
            for (r, g, b) in [(200, 40, 30), (20, 60, 200), (230, 220, 40), (30, 160, 90), (150, 60, 200), (90, 90, 90)] {
                let mut px = vec![from_rgb(&[r, g, b]); 80];
                px.extend(vec![from_rgb(&[b, r, g]); 20]);
                let (v, _) = palette(&px, light, "");
                for i in (1..16).filter(|i| *i != 8) {
                    let c = contrast(&v[&format!("color{i}")], &v["surface"]);
                    assert!(c >= 3.0, "color{i} {} on {} is {c:.1}", v[&format!("color{i}")], v["surface"]);
                }
                assert!(contrast(&v["on_surface"], &v["surface"]) >= 10.0);
                assert!(contrast(&v["on_primary"], &v["primary"]) >= 3.0);
            }
        }
    }

    #[test]
    fn templates() {
        let vars = Colors::from([("a".into(), "#0a10ff".into())]);
        assert_eq!(fill("{#2;{{a.red}};{{a.blue}}} {{a}} {{a.strip}}{", &vars).unwrap(), "{#2;10;255} #0a10ff 0a10ff{");
        assert_eq!(fill("{{b}}", &vars), Err("b".into()));
    }
}
