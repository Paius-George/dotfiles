//! wallpaper-palette IMAGE dark|light [ACCENT] - the desktop's colors, as JSON that matugen merges
//! over its own (`matugen image ... --import-json-string "$(wallpaper-palette ...)"`), so
//! every template gets them through the usual {{colors.<role>.default.hex}}.
//!
//! Matte greys and one accent. Matugen washes every accent out to a pastel and falls back
//! to a fixed blue on black-and-white images; this picks the hue that stands out the most
//! (a small red gate on a grey sea counts more than the sea) and keeps it saturated.
//! Black-and-white wallpapers get a neutral accent, or ACCENT: one of the names that
//! `wallpaper-palette --accents dark|light` prints with their colors (the control center
//! offers them). It is ignored when the image has a color of its own.
//!
//! Extra keys: {{clock_ink}}, the desktop clock's color, dark on a bright wallpaper;
//! {{neutral}}, "yes" for a black-and-white image.
//! ffmpeg does the decoding, so every image and video format works.

use std::process::{Command, exit};

const W: usize = 128;
const H: usize = 80; // the screen's 16:10, cropped like awww does

/// Fixed roles: (matugen name, dark, light). Tertiary and secondary are greys on purpose.
const ROLES: &[(&str, &str, &str)] = &[
    ("background", "#0d0d0f", "#f4f4f5"),
    ("surface", "#0d0d0f", "#f4f4f5"),
    ("surface_dim", "#0d0d0f", "#e4e4e7"),
    ("surface_bright", "#2c2c31", "#ffffff"),
    ("surface_container_lowest", "#09090a", "#ffffff"),
    ("surface_container_low", "#121214", "#f9f9fa"),
    ("surface_container", "#17171a", "#ebebed"),
    ("surface_container_high", "#222226", "#e0e0e3"),
    ("surface_container_highest", "#2c2c31", "#d4d4d9"),
    ("surface_variant", "#222226", "#e0e0e3"),
    ("on_background", "#ececee", "#141416"),
    ("on_surface", "#ececee", "#141416"),
    ("on_surface_variant", "#8f8f97", "#5c5c64"),
    ("outline", "#5e5e66", "#8f8f97"),
    ("outline_variant", "#2c2c30", "#d0d0d5"),
    ("inverse_surface", "#ececee", "#141416"),
    ("inverse_on_surface", "#0d0d0f", "#f4f4f5"),
    ("on_primary", "#0d0d0f", "#ffffff"),
    ("secondary", "#a4a4ac", "#5c5c64"),
    ("on_secondary", "#0d0d0f", "#ffffff"),
    ("secondary_container", "#2c2c31", "#d4d4d9"),
    ("on_secondary_container", "#ececee", "#141416"),
    ("tertiary", "#c6c6cc", "#3f3f46"),
    ("on_tertiary", "#0d0d0f", "#ffffff"),
    ("error", "#e5484d", "#c62a2f"),
    ("on_error", "#0d0d0f", "#ffffff"),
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

/// None for a black-and-white image
fn accent(px: &[Lch], light: bool) -> Option<Accent> {
    let colored: Vec<Lch> = px.iter().copied().filter(|p| p.c > 0.05 && p.l > 0.15 && p.l < 0.95).collect();
    if colored.is_empty() || (colored.len() as f64) < px.len() as f64 * 0.003 {
        return None;
    }
    // strongest 10-degree hue bin; the cube makes vivid pixels outweigh large dull areas
    let mut bins = [0.0; 36];
    for p in &colored {
        bins[(p.h / 10.0) as usize % 36] += p.c.powi(3);
    }
    let score = |i: usize| bins[(i + 35) % 36] * 0.5 + bins[i] + bins[(i + 1) % 36] * 0.5;
    let top = (0..36).max_by(|&a, &b| score(a).total_cmp(&score(b))).unwrap_or(0) as f64 * 10.0 + 5.0;

    let mut near: Vec<Lch> = colored.into_iter().filter(|p| hue_distance(p.h, top) <= 15.0).collect();
    if near.is_empty() {
        return None;
    }
    let (x, y) = near.iter().fold((0.0, 0.0), |(x, y), p| {
        let w = p.c * p.c;
        (x + w * p.h.to_radians().cos(), y + w * p.h.to_radians().sin())
    });
    let h = y.atan2(x).to_degrees().rem_euclid(360.0);
    near.sort_by(|a, b| a.c.total_cmp(&b.c));
    let vivid = near[near.len() * 9 / 10].c;

    Some(tinted(h, (vivid * 1.4).clamp(0.13, 0.2), light))
}

/// Text color for a part of the screen (fractions of its size)
fn ink(px: &[Lch], x: (f64, f64), y: (f64, f64)) -> &'static str {
    let at = |f: f64, n: usize| (f * n as f64) as usize;
    let (mut sum, mut n) = (0.0, 0.0);
    for row in at(y.0, H)..at(y.1, H) {
        for p in &px[row * W + at(x.0, W)..row * W + at(x.1, W)] {
            sum += p.l;
            n += 1.0;
        }
    }
    if sum / n > 0.68 { "#141416" } else { "#f2f2f4" }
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
    let args: Vec<String> = std::env::args().skip(1).collect();
    let (path, light, choice) = match args.iter().map(String::as_str).collect::<Vec<_>>()[..] {
        ["--accents", mode] => {
            let light = mode == "light";
            println!("gray {}", neutral(light).primary);
            for (name, _) in ACCENTS {
                println!("{name} {}", chosen(name, light).map_or(String::new(), |a| a.primary));
            }
            return;
        }
        [path] | [path, "dark"] => (path, false, ""),
        [path, "light"] => (path, true, ""),
        [path, mode @ ("dark" | "light"), choice] => (path, mode == "light", choice),
        _ => {
            eprintln!("usage: wallpaper-palette IMAGE [dark|light [ACCENT]] | --accents dark|light");
            exit(1);
        }
    };
    // unreadable image: neutral colors, so a theme can still be generated
    let px = pixels(path).unwrap_or_default();
    let own = accent(&px, light);
    let is_neutral = if own.is_none() { "yes" } else { "no" };
    let accent = own.or_else(|| chosen(choice, light)).unwrap_or_else(|| neutral(light));
    let clock = if px.is_empty() { "#f2f2f4" } else { ink(&px, (0.02, 0.26), (0.7, 0.97)) };

    let mut roles: Vec<(&str, &str)> = ROLES.iter().map(|&(name, d, l)| (name, if light { l } else { d })).collect();
    let on_container = if light { "#141416" } else { "#ececee" };
    roles.extend([
        ("primary", accent.primary.as_str()),
        ("source_color", &accent.primary),
        ("surface_tint", &accent.primary),
        ("primary_container", &accent.container),
        ("on_primary_container", on_container),
    ]);
    // the palette is made for one mode, so all three matugen variants get the same value
    let colors: Vec<String> = roles
        .iter()
        .map(|(name, hex)| {
            let v = format!(r#"{{"color":"{hex}"}}"#);
            format!(r#""{name}":{{"default":{v},"dark":{v},"light":{v}}}"#)
        })
        .collect();
    println!(r#"{{"clock_ink":"{clock}","neutral":"{is_neutral}","colors":{{{}}}}}"#, colors.join(","));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn grey_images_take_the_chosen_accent() {
        let grey = vec![from_rgb(&[90, 90, 90]); 100];
        assert!(accent(&grey, false).is_none());
        assert!(accent(&vec![from_rgb(&[200, 40, 30]); 100], false).is_some());
        for (name, _) in ACCENTS {
            assert!(chosen(name, false).is_some_and(|a| a.primary != neutral(false).primary));
        }
        assert!(chosen("gray", false).is_none() && chosen("", true).is_none());
    }
}
