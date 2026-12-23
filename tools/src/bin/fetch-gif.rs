//! fetch-gif - an animated logo for fastfetch, made from any GIF (or short video).
//!
//!   fetch-gif FILE|URL [--blocks|--pixels] [--color] [--rows N] [--fps N]
//!       (default)   ASCII characters, shaded, in a gradient of the theme colors
//!       --blocks    small squares instead of characters
//!       --pixels    the GIF itself
//!       --color     the GIF's own colors instead of the theme's
//!       --rows N    lines of characters in the picture (10-40; default 22, whole scenes 34)
//!       --zoom N    closer to the middle, in percent (100-400)
//!       --fps N     smoothness (5-30, default 24): missing frames are filled in between
//!       --play N    seconds it moves before it rests (default 30, 0 = forever). Moving takes
//!                   about 6% of a core in all; at rest or on a hidden workspace nothing
//!   fetch-gif refresh   -> redraw in the current theme colors (wallpaper-palette runs this)
//!   fetch-gif off       -> the still logo (~/.config/fastfetch/logo.txt)
//!
//! The frames are drawn once, into one file. The logo is a few kitty graphics commands that
//! point to it: kitty loads the frames and animates them by itself, so nothing keeps running
//! and the picture scrolls with the text. One larger frame goes to the lock screen.
//! fastfetch prints it as its logo (type "raw").

use std::error::Error;
use std::fmt::Write as _;
use std::io::Write as _;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::{env, fs, process};

type Res<T> = Result<T, Box<dyn Error>>;

// Kitty's character cell in pixels (12 pt at scale 1.33). kitty scales the picture if it differs.
const CELL: (usize, usize) = (13, 29);
const LOGO_ROWS: usize = 10; // as tall as the info
const LOGO_COLS: usize = 32; // two terminals side by side still fit; same size in fastfetch.jsonc
const MAX_FRAMES: usize = 200;
const LOCK: (usize, usize, usize) = (900, 490, 13); // lock screen picture: size, character height
// each character is matched by shape, on a small grid of samples
const SUB: (usize, usize) = (4, 8);
// outlines and solid areas the way hand-drawn ASCII art does them
const CHARS: &str = " .,'`:;-_~\"^/\\|()<>+*=oOdbqpPYVLJTF7#%&$@8HM";
// inside the subject: only even, round characters, from shadow to light
const SOLID: &str = "=+*xoO%#8@M";

#[derive(Clone, Copy, PartialEq)]
enum Style {
    Ascii,
    Blocks,
    Pixels,
}

struct Options {
    style: Style,
    own_colors: bool,
    rows: Option<usize>, // None: by the kind of picture
    fps: f64,
    zoom: f64,
    play: usize,
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    if let Err(e) = run(&args) {
        eprintln!("fetch-gif: {e}");
        process::exit(1);
    }
}

fn run(args: &[String]) -> Res<()> {
    let home = PathBuf::from(env::var_os("HOME").ok_or("HOME is not set")?);
    let dir = home.join(".local/share/fetch-gif");
    match args.first().map(String::as_str) {
        None | Some("-h" | "--help") => {
            println!("usage: fetch-gif FILE|URL [--blocks|--pixels] [--color] [--rows N] [--zoom N] [--fps N] [--play N] | refresh | off");
            Ok(())
        }
        Some("off") => {
            fs::create_dir_all(&dir)?;
            for f in ["frames", "source", "options", "lock.png"] {
                let _ = fs::remove_file(dir.join(f));
            }
            replace(&dir.join("logo"), still(&home)?.as_bytes())
        }
        Some("refresh") => {
            let Ok(saved) = fs::read_to_string(dir.join("options")) else {
                fs::create_dir_all(&dir)?;
                return replace(&dir.join("logo"), still(&home)?.as_bytes());
            };
            let saved: Vec<String> = saved.split_whitespace().map(str::to_owned).collect();
            build(&home, &dir, &dir.join("source"), &parse(&saved)?)
        }
        Some(source) => {
            let options = parse(&args[1..])?;
            fs::create_dir_all(&dir)?;
            let new = dir.join("source.new");
            if source.starts_with("https://") || source.starts_with("http://") {
                let ok = Command::new("curl").args(["-sfL", "--max-filesize", "50M", "-o"]).arg(&new).arg("--").arg(source).status()?;
                if !ok.success() {
                    return Err("download failed".into());
                }
            } else {
                fs::copy(source, &new).map_err(|e| format!("{source}: {e}"))?;
            }
            let built = build(&home, &dir, &new, &options);
            if built.is_err() {
                let _ = fs::remove_file(&new);
                return built;
            }
            fs::rename(&new, dir.join("source"))?;
            fs::write(dir.join("options"), args[1..].join(" "))?;
            Ok(())
        }
    }
}

fn parse(args: &[String]) -> Res<Options> {
    let mut o = Options { style: Style::Ascii, own_colors: false, rows: None, fps: 24.0, zoom: 1.0, play: 30 };
    let mut it = args.iter();
    while let Some(a) = it.next() {
        let mut number = |low: usize, high: usize| -> Res<usize> {
            let n = it.next().and_then(|n| n.parse().ok()).filter(|n| (low..=high).contains(n));
            n.ok_or_else(|| format!("{a} needs a number, {low}-{high}").into())
        };
        match a.as_str() {
            "--blocks" => o.style = Style::Blocks,
            "--pixels" => o.style = Style::Pixels,
            "--color" => o.own_colors = true,
            "--rows" => o.rows = Some(number(10, 40)?),
            "--zoom" => o.zoom = number(100, 400)? as f64 / 100.0,
            "--play" => o.play = number(0, 3600)?,
            "--fps" => o.fps = number(5, 30)? as f64,
            other => return Err(format!("unknown option {other}").into()),
        }
    }
    Ok(o)
}

// ---- reading the GIF (ffmpeg) ----

/// Width, height and frames per second.
fn probe(file: &Path) -> Res<(f64, f64, f64)> {
    let out = Command::new("ffprobe")
        .args(["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height,avg_frame_rate", "-of", "default=nw=1:nk=1"])
        .arg(file)
        .output()?;
    let text = String::from_utf8_lossy(&out.stdout);
    let mut l = text.lines();
    let mut number = || l.next().and_then(|v| v.parse::<f64>().ok()).filter(|v| *v > 0.0);
    let (w, h) = number().zip(number()).ok_or("not a picture or video")?;
    let fps = l.next().and_then(|r| {
        let (a, b) = r.split_once('/')?;
        Some(a.parse::<f64>().ok()? / b.parse::<f64>().ok()?)
    });
    Ok((w, h, fps.filter(|f| f.is_finite() && *f > 0.0).unwrap_or(10.0)))
}

/// `crop`: x, y, width, height as fractions of the picture. `fps`: of the file, wanted.
fn decode(file: &Path, crop: [f64; 4], w: usize, h: usize, fps: (f64, f64), most: usize) -> Res<Vec<Vec<[u8; 4]>>> {
    let [cx, cy, cw, ch] = crop;
    let cut = format!("crop=iw*{cw}:ih*{ch}:iw*{cx}:ih*{cy}");
    let (has, want) = fps;
    // few frames: ffmpeg follows the motion and draws the ones in between. The GIF is played
    // three times and the middle one is kept, so the loop has no jump either.
    let between = has < want * 0.8;
    let filter = if between {
        // (transparency can't be followed, so such GIFs keep their own frames)
        format!("fps={has},{cut},scale='trunc(min(iw,480)/2)*2':-2,minterpolate=fps={want}:mi_mode=mci:mc_mode=aobmc:me_mode=bidir:vsbmc=1:scd=none,format=rgba,scale={w}:{h}:flags=area")
    } else {
        format!("fps={},format=rgba,{cut},scale={w}:{h}:flags=area", has.min(want))
    };
    let out = Command::new("ffmpeg")
        .args(["-v", "error", "-stream_loop", if between { "2" } else { "0" }, "-i"])
        .arg(file)
        .args(["-vf", &filter, "-frames:v", &(most * if between { 3 } else { 1 }).to_string()])
        .args(["-f", "rawvideo", "-pix_fmt", "rgba", "-"])
        .stderr(Stdio::inherit())
        .output()?;
    let mut frames: Vec<_> = out.stdout.chunks_exact(w * h * 4).map(|f| f.as_chunks::<4>().0.to_vec()).collect();
    if between {
        let once = (frames.len() + 2) / 3;
        frames = frames.split_off(once.min(frames.len().saturating_sub(once)));
        frames.truncate(once);
    }
    if frames.is_empty() { Err("no frames in it".into()) } else { Ok(frames) }
}

// ---- how much ink each spot gets ----

fn distance(a: [u8; 4], b: [f32; 3]) -> f32 {
    (0..3).map(|i| (a[i] as f32 - b[i]).powi(2)).sum::<f32>().sqrt()
}

fn luminance(p: [u8; 4]) -> f32 {
    0.2126 * p[0] as f32 + 0.7152 * p[1] as f32 + 0.0722 * p[2] as f32
}

fn percentile(values: &mut [f32], p: f32) -> f32 {
    if values.is_empty() {
        return 0.0;
    }
    let i = ((values.len() - 1) as f32 * p) as usize;
    *values.select_nth_unstable_by(i, f32::total_cmp).1
}

/// One pixel of the picture: how much it belongs to the subject, and how bright it is there.
#[derive(Clone, Copy, Default)]
struct Spot {
    ink: f32,
    tone: f32,
}

#[derive(Clone, Copy, PartialEq)]
enum Background {
    Plain,       // one color: everything that differs from it is the subject
    Transparent, // the subject is what is opaque
    Busy,        // a whole scene: all of it is drawn, light and shadow do the work
}

fn smooth(v: f32, low: f32, high: f32) -> f32 {
    let t = ((v - low) / (high - low).max(0.001)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

fn spots(frames: &[Vec<[u8; 4]>], w: usize, h: usize) -> (Background, Vec<Vec<Spot>>) {
    let edge: Vec<[u8; 4]> = frames
        .iter()
        .flat_map(|f| (0..w * h).filter(|i| i % w < 2 || i % w >= w - 2 || i / w < 2 || i / w >= h - 2).map(|i| f[i]))
        .collect();
    let solid: Vec<[u8; 4]> = edge.iter().copied().filter(|p| p[3] > 128).collect();
    let back = [0, 1, 2].map(|c| percentile(&mut solid.iter().map(|p| p[c] as f32).collect::<Vec<_>>(), 0.5));
    let spread = percentile(&mut solid.iter().map(|p| distance(*p, back)).collect::<Vec<_>>(), 0.6);
    let kind = if solid.len() * 2 < edge.len() {
        Background::Transparent
    } else if spread < 45.0 {
        Background::Plain
    } else {
        Background::Busy
    };

    let floor = spread * 1.3 + 8.0;
    let mut far: Vec<f32> = frames.iter().flatten().map(|p| distance(*p, back)).collect();
    let far = percentile(&mut far, 0.985).max(floor + 1.0);
    let mut out: Vec<Vec<Spot>> = frames
        .iter()
        .map(|f| {
            f.iter()
                .map(|p| {
                    let alpha = p[3] as f32 / 255.0;
                    let ink = match kind {
                        // a firm outline, only the last bit of the edge is soft
                        Background::Plain => smooth(distance(*p, back), floor, floor + (far - floor) * 0.45) * alpha,
                        Background::Transparent => alpha,
                        Background::Busy => alpha,
                    };
                    Spot { ink, tone: luminance(*p) }
                })
                .collect()
        })
        .collect();

    // stretch the light and shadow of the subject over the whole range
    let mut tones: Vec<f32> = out.iter().flatten().filter(|s| s.ink > 0.6).map(|s| s.tone).collect();
    let (dark, light) = (percentile(&mut tones, 0.03), percentile(&mut tones, 0.95));
    for s in out.iter_mut().flatten() {
        s.tone = if light - dark < 24.0 { 1.0 } else { ((s.tone - dark) / (light - dark)).clamp(0.0, 1.0).powf(0.8) };
    }
    if kind == Background::Busy {
        out.iter_mut().for_each(|f| local_contrast(f, w, h));
    }
    (kind, out)
}

/// Every area is compared with its surroundings, so a face in the shade gets its features back.
fn local_contrast(f: &mut [Spot], w: usize, h: usize) {
    // running sums, for the mean and the spread of any rectangle in one step
    let mut sums = vec![(0.0f64, 0.0f64); (w + 1) * (h + 1)];
    for y in 0..h {
        let mut row = (0.0, 0.0);
        for x in 0..w {
            let t = f[y * w + x].tone as f64;
            row = (row.0 + t, row.1 + t * t);
            let above = sums[y * (w + 1) + x + 1];
            sums[(y + 1) * (w + 1) + x + 1] = (above.0 + row.0, above.1 + row.1);
        }
    }
    let (rx, ry) = ((w / 9).max(2), (h / 6).max(2));
    for (i, s) in f.iter_mut().enumerate() {
        let (x, y) = (i % w, i / w);
        let (x0, y0, x1, y1) = (x.saturating_sub(rx), y.saturating_sub(ry), (x + rx + 1).min(w), (y + ry + 1).min(h));
        let at = |x: usize, y: usize| sums[y * (w + 1) + x];
        let n = ((x1 - x0) * (y1 - y0)) as f64;
        let area = |pick: fn((f64, f64)) -> f64| (pick(at(x1, y1)) - pick(at(x0, y1)) - pick(at(x1, y0)) + pick(at(x0, y0))) / n;
        let mean = area(|s| s.0);
        let spread = (area(|s| s.1) - mean * mean).max(0.0).sqrt() as f32;
        let local = 0.5 + (s.tone - mean as f32) / (spread * 3.2 + 0.12);
        s.tone = (0.5 * s.tone + 0.5 * local).clamp(0.0, 1.0);
    }
}

/// The part of the picture the subject moves in, so empty borders don't make it smaller.
fn subject(source: &Path, w: f64, h: f64, fps: f64) -> Res<(Background, [f64; 4])> {
    let whole = [0.0, 0.0, 1.0, 1.0];
    let (sw, sh) = (96, ((96.0 * h / w) as usize).clamp(8, 400));
    let (kind, spots) = spots(&decode(source, whole, sw, sh, (fps, fps), MAX_FRAMES)?, sw, sh);
    let (mut x0, mut y0, mut x1, mut y1) = (sw, sh, 0, 0);
    for (i, _) in spots.iter().flat_map(|f| f.iter().enumerate()).filter(|(_, s)| s.ink > 0.3) {
        (x0, y0, x1, y1) = (x0.min(i % sw), y0.min(i / sw), x1.max(i % sw + 1), y1.max(i / sw + 1));
    }
    if kind == Background::Busy || x1 <= x0 || y1 <= y0 {
        return Ok((kind, whole));
    }
    let (sw, sh) = (sw as f64, sh as f64);
    Ok((kind, [x0 as f64 / sw, y0 as f64 / sh, (x1 - x0) as f64 / sw, (y1 - y0) as f64 / sh]))
}

// ---- drawing characters ----

struct Glyph {
    solid: bool,
    mean: f32,
    pixels: Vec<f32>, // gw * gh, coverage
    shape: [f32; SUB.0 * SUB.1],
}

fn glyphs(gw: usize, gh: usize) -> Res<Vec<Glyph>> {
    let path = Command::new("fc-match").args(["-f", "%{file}", "JetBrainsMono Nerd Font:style=Bold"]).output()?.stdout;
    let bytes = fs::read(String::from_utf8(path)?)?;
    let font = fontdue::Font::from_bytes(bytes, fontdue::FontSettings::default())?;
    // as large as the cell allows, on a common baseline
    let size = (gw as f32 / font.metrics('M', 100.0).advance_width * 100.0).min(gh as f32 * 0.86);
    let base = (gh as f32 * 0.78).round() as i32;
    Ok(CHARS
        .chars()
        .map(|c| {
            let (m, cover) = font.rasterize(c, size);
            let mut g = Glyph { solid: SOLID.contains(c), mean: 0.0, pixels: vec![0.0; gw * gh], shape: [0.0; SUB.0 * SUB.1] };
            let left = m.xmin + ((gw as f32 - m.advance_width) / 2.0).round() as i32;
            for (i, v) in cover.iter().enumerate() {
                let x = left + (i % m.width) as i32;
                let y = base - m.ymin - m.height as i32 + (i / m.width) as i32;
                if (0..gw as i32).contains(&x) && (0..gh as i32).contains(&y) {
                    let (x, y) = (x as usize, y as usize);
                    g.pixels[y * gw + x] = *v as f32 / 255.0;
                    g.shape[(y * SUB.1 / gh) * SUB.0 + x * SUB.0 / gw] += *v as f32 / 255.0;
                }
            }
            let per_spot = (gw * gh) as f32 / (SUB.0 * SUB.1) as f32;
            g.shape.iter_mut().for_each(|s| *s /= per_spot);
            g.mean = g.shape.iter().sum::<f32>() / g.shape.len() as f32;
            g
        })
        .collect())
}

fn mix(a: [f32; 3], b: [f32; 3], t: f32) -> [f32; 3] {
    [0, 1, 2].map(|i| a[i] + (b[i] - a[i]) * t)
}

/// kitty blends in linear light, which makes faint spots on a dark terminal too bright (and on
/// a light one too dark). This gives the alpha that looks like `a` does in an image viewer.
fn alpha(a: f32, dark: bool) -> u8 {
    let a = a.clamp(0.0, 1.0);
    ((if dark { a.powf(2.0) } else { 1.0 - (1.0 - a).powf(2.0) }) * 255.0).round() as u8
}

/// Accent and text color, from the fastfetch config that wallpaper-palette writes.
fn theme(home: &Path) -> ([f32; 3], [f32; 3]) {
    let text = fs::read_to_string(home.join(".config/fastfetch/config.jsonc")).unwrap_or_default();
    let line = text.lines().find(|l| l.trim_start().starts_with("\"color\": { \"1\"")).unwrap_or_default();
    let mut found = line.split('#').skip(1).filter_map(|s| {
        let n = u32::from_str_radix(s.get(..6)?, 16).ok()?;
        Some([(n >> 16) as f32, (n >> 8 & 255) as f32, (n & 255) as f32])
    });
    (found.next().unwrap_or([160.0; 3]), found.next().unwrap_or([236.0; 3]))
}

/// A cell of the grid the picture is drawn on.
struct Cell {
    ink: f32,
    tone: f32,
    color: [f32; 3],
}

fn cell(spots: &[Spot], photo: &[[u8; 4]], at: &[usize], own: bool, theme: impl Fn(f32) -> [f32; 3]) -> Cell {
    let (mut ink, mut tone, mut color) = (0.0, 0.0, [0.0f32; 3]);
    for &i in at {
        ink += spots[i].ink;
        tone += spots[i].tone * spots[i].ink;
        (0..3).for_each(|c| color[c] += photo[i][c] as f32 * spots[i].ink);
    }
    let sum = ink.max(0.001);
    let color = if own {
        // dark colors are lifted, they would vanish on the dark terminal
        let own = color.map(|c| c / sum);
        let peak = own.into_iter().fold(1.0, f32::max);
        own.map(|c| c * (150.0 / peak).max(1.0))
    } else {
        theme(tone / sum)
    };
    Cell { ink: ink / at.len() as f32, tone: tone / sum, color }
}

/// How a picture is colored and blended.
struct Look {
    accent: [f32; 3],
    text: [f32; 3],
    scene: bool,
    own_colors: bool,
    alpha: fn(f32, bool) -> u8,
}

impl Look {
    fn dark(&self) -> bool {
        self.text.iter().sum::<f32>() > 384.0 // light text: dark background
    }

    /// A subject runs from the text color to the accent, top to bottom; in a scene the
    /// shadows get the accent and the light the text color.
    fn color(&self, y: usize, rows: usize) -> impl Fn(f32) -> [f32; 3] {
        move |tone| mix(self.accent, self.text, if self.scene { smooth(tone, 0.15, 0.85) } else { 1.0 - (y as f32 + 0.5) / rows as f32 })
    }
}

/// Characters of gw x gh pixels, cols x rows of them.
struct Grid {
    gw: usize,
    gh: usize,
    cols: usize,
    rows: usize,
}

impl Grid {
    fn fit(gh: usize, w: f64, h: f64) -> Grid {
        let gw = (gh as f64 * 0.5).round().max(4.0) as usize;
        Grid { gw, gh, cols: ((w / gw as f64) as usize).max(1), rows: ((h / gh as f64) as usize).max(1) }
    }

    fn samples(&self) -> (usize, usize) {
        (self.cols * SUB.0, self.rows * SUB.1)
    }
}

fn ascii(photos: &[Vec<[u8; 4]>], grid: &Grid, look: &Look) -> Res<Vec<Vec<[u8; 4]>>> {
    let Grid { gw, gh, cols, rows } = *grid;
    let (sw, sh) = grid.samples();
    let (scene, dark) = (look.scene, look.dark());
    let (_, spots) = spots(photos, sw, sh);
    let set = glyphs(gw, gh)?;
    let densest = set.iter().map(|g| g.mean).fold(0.0, f32::max);
    let lightest = set.iter().filter(|g| g.solid).map(|g| g.mean).fold(densest, f32::min);
    let mut last = vec![0usize; cols * rows];
    let drawn = photos.iter().zip(&spots).map(|(photo, spots)| {
        let mut out = vec![[0u8; 4]; cols * gw * rows * gh];
        for (n, last) in last.iter_mut().enumerate() {
            let (cx, cy) = (n % cols, n / cols);
            let at: [usize; SUB.0 * SUB.1] = std::array::from_fn(|s| (cy * SUB.1 + s / SUB.0) * sw + cx * SUB.0 + s % SUB.0);
            let c = cell(spots, photo, &at, look.own_colors, look.color(cy, rows));
            if c.ink < 0.06 {
                *last = 0;
                continue;
            }
            let want = at.map(|i| spots[i].ink * (0.6 + 0.4 * spots[i].tone) * densest * 1.15);
            let inside = at.iter().all(|&i| spots[i].ink > 0.55);
            let flat = want.iter().fold(0.0, |m: f32, w| m.max(*w)) - want.iter().fold(f32::MAX, |m: f32, w| m.min(*w)) < densest * 0.3;
            let inside = inside && (!scene || flat);
            let shade = lightest + (densest - lightest) * c.tone;
            // outline: same shape, and just as dark overall. Inside: only as dark.
            let cost = |g: &Glyph| match (inside, g.solid) {
                (true, true) => 0.0004 + (g.mean - shade).powi(2),
                (true, false) => f32::MAX,
                _ => {
                    let shape: f32 = g.shape.iter().zip(&want).map(|(a, b)| (a - b).powi(2)).sum();
                    let dark = g.mean - want.iter().sum::<f32>() / want.len() as f32;
                    shape + 2.0 * dark * dark * want.len() as f32
                }
            };
            let best = (0..set.len()).min_by(|a, b| cost(&set[*a]).total_cmp(&cost(&set[*b]))).unwrap_or(0);
            // keep the character of the previous frame when it is nearly as good: no flicker
            if cost(&set[*last]) > cost(&set[best]) * 1.2 {
                *last = best;
            }
            let [r, g, b] = c.color.map(|v| v.round() as u8);
            let strength = if scene { 0.12 + 0.88 * c.tone } else { 0.7 + 0.3 * c.tone };
            // scenes: a faint tile behind the character, so faces read as surfaces
            let tile = if scene { 0.42 * c.tone } else { 0.0 };
            for (i, a) in set[*last].pixels.iter().enumerate() {
                let a = a.max(tile);
                out[(cy * gh + i / gw) * cols * gw + cx * gw + i % gw] = [r, g, b, (look.alpha)(a * strength, dark)];
            }
        }
        out
    });
    Ok(drawn.collect())
}

/// One frame, larger and with soft edges, for the lock screen (hyprlock.conf shows it).
fn lock_picture(source: &Path, crop: [f64; 4], w: f64, h: f64, has: f64, look: &Look, to: &Path) -> Res<()> {
    let scale = (LOCK.0 as f64 / w).min(LOCK.1 as f64 / h);
    let grid = Grid::fit(LOCK.2, w * scale, h * scale);
    let (sw, sh) = grid.samples();
    // hyprlock blends the plain way, without kitty's linear light
    let look = Look { alpha: |a, _| (a.clamp(0.0, 1.0) * 255.0).round() as u8, ..*look };
    let mut picture = ascii(&decode(source, crop, sw, sh, (has, has), 1)?, &grid, &look)?.swap_remove(0);
    let (pw, ph) = (grid.cols * grid.gw, grid.rows * grid.gh);
    if look.scene {
        for (i, p) in picture.iter_mut().enumerate() {
            let (x, y) = ((i % pw) as f32 / pw as f32, (i / pw) as f32 / ph as f32);
            p[3] = (p[3] as f32 * smooth(x.min(1.0 - x), 0.0, 0.22) * smooth(y.min(1.0 - y), 0.0, 0.16)) as u8;
        }
    }
    // hyprlock scales by the shorter side: always the same canvas, the picture in its middle
    let tmp = to.with_extension("tmp.png");
    let mut ffmpeg = Command::new("ffmpeg")
        .args(["-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba", "-s", &format!("{pw}x{ph}"), "-i", "-"])
        .args(["-vf", &format!("pad={}:{}:(ow-iw)/2:(oh-ih)/2:color=black@0", LOCK.0, LOCK.1), "-frames:v", "1"])
        .arg(&tmp)
        .stdin(Stdio::piped())
        .spawn()?;
    ffmpeg.stdin.take().ok_or("no pipe to ffmpeg")?.write_all(picture.as_flattened())?;
    if !ffmpeg.wait()?.success() {
        return Err("could not write the lock screen picture".into());
    }
    Ok(fs::rename(tmp, to)?)
}

fn build(home: &Path, dir: &Path, source: &Path, o: &Options) -> Res<()> {
    let (w, h, has) = probe(source)?;
    let (background, crop) = subject(source, w, h, has.min(15.0))?;
    let crop = [crop[0] + crop[2] * (1.0 - 1.0 / o.zoom) / 2.0, crop[1] + crop[3] * (1.0 - 1.0 / o.zoom) / 2.0, crop[2] / o.zoom, crop[3] / o.zoom];
    let (w, h) = (w * crop[2], h * crop[3]);
    // in-between frames can't be made for transparent pictures
    let want = if background == Background::Transparent { o.fps.min(has) } else { o.fps };
    let fps = if has < want * 0.8 { want } else { has.min(want) };
    let (accent, text) = theme(home);
    let dark = text.iter().sum::<f32>() > 384.0; // light text: dark terminal
    let scene = background == Background::Busy;
    let lines = o.rows.unwrap_or(if scene { 34 } else { 22 });
    let load = |w, h| decode(source, crop, w, h, (has, want), MAX_FRAMES);

    // the largest size with the GIF's proportions inside the logo
    let (fw, fh) = (LOGO_COLS * CELL.0, LOGO_ROWS * CELL.1);
    let scale = (fw as f64 / w).min(fh as f64 / h);
    let (pw, ph) = (w * scale, h * scale);
    let look = Look { accent, text, scene, own_colors: o.own_colors, alpha };

    let (iw, ih, frames): (usize, usize, Vec<Vec<[u8; 4]>>) = match o.style {
        Style::Pixels => {
            let (iw, ih) = ((pw as usize).max(1), (ph as usize).max(1));
            (iw, ih, load(iw, ih)?)
        }
        Style::Blocks => {
            let side = (fh as f64 / (lines * 2) as f64).round().max(3.0) as usize;
            let (cols, rows) = (((pw / side as f64) as usize).max(1), ((ph / side as f64) as usize).max(1));
            let (sw, sh) = (cols * 3, rows * 3);
            let photos = load(sw, sh)?;
            let (_, spots) = spots(&photos, sw, sh);
            let drawn = photos.iter().zip(&spots).map(|(photo, spots)| {
                let mut out = vec![[0u8; 4]; cols * side * rows * side];
                for (cy, cx) in (0..rows).flat_map(|y| (0..cols).map(move |x| (y, x))) {
                    let at: Vec<usize> = (0..9).map(|s| (cy * 3 + s / 3) * sw + cx * 3 + s % 3).collect();
                    let c = cell(spots, photo, &at, o.own_colors, look.color(cy, rows));
                    let on = smooth(c.ink, 0.3, 0.6);
                    let [r, g, b] = c.color.map(|v| v.round() as u8);
                    let a = alpha(on * if scene { 0.06 + 0.94 * c.tone } else { 0.3 + 0.7 * c.tone }, dark);
                    for i in (0..side * side).filter(|i| i % side < side - 1 && i / side < side - 1) {
                        out[(cy * side + i / side) * cols * side + cx * side + i % side] = [r, g, b, a];
                    }
                }
                out
            });
            (cols * side, rows * side, drawn.collect())
        }
        Style::Ascii => {
            let gh = (fh as f64 / lines as f64).round() as usize;
            let grid = Grid::fit(gh, pw, ph);
            let (sw, sh) = grid.samples();
            (grid.cols * grid.gw, grid.rows * gh, ascii(&load(sw, sh)?, &grid, &look)?)
        }
    };

    // centered in the logo, which always has the same size
    let (left, top) = (fw.saturating_sub(iw) / 2, fh.saturating_sub(ih) / 2);
    let gap = (1000.0 / fps).round() as usize;
    let mut blob = Vec::with_capacity(frames.len() * fw * fh * 4);
    let mut gaps: Vec<usize> = Vec::new(); // how long each stored frame stays, in ms
    for (n, f) in frames.iter().enumerate() {
        // nothing changed: the last frame just stays longer, kitty has nothing to redraw
        if let Some(last) = gaps.last_mut().filter(|_| frames[n - 1] == *f) {
            *last += gap;
            continue;
        }
        gaps.push(gap);
        let start = blob.len();
        blob.resize(start + fw * fh * 4, 0u8);
        for y in 0..ih.min(fh) {
            let at = start + ((top + y) * fw + left) * 4;
            let row = &f[y * iw..y * iw + iw.min(fw)];
            blob[at..at + row.len() * 4].copy_from_slice(row.as_flattened());
        }
    }

    fs::create_dir_all(dir)?;
    replace(&dir.join("frames"), &blob)?;
    replace(&dir.join("logo"), commands(&dir.join("frames"), fw, fh, &gaps, o.play).as_bytes())?;
    lock_picture(source, crop, w, h, has, &look, &dir.join("lock.png"))
}

/// logo.txt in the same place and size: every line is put there with cursor movements, and the
/// cursor ends where it started, like with a picture.
fn still(home: &Path) -> Res<String> {
    let art = fs::read_to_string(home.join(".config/fastfetch/logo.txt"))?;
    let (accent, text) = theme(home);
    let color = |c: [f32; 3]| format!("\x1b[1;38;2;{};{};{}m", c[0], c[1], c[2]);
    let mut out = String::from("\x1b7");
    let width = art.lines().map(|l| l.chars().count().saturating_sub(4)).max().unwrap_or(0);
    let left = LOGO_COLS.saturating_sub(width) / 2;
    for (i, line) in art.lines().take(LOGO_ROWS).enumerate() {
        out.push_str("\x1b8");
        if i > 0 {
            let _ = write!(out, "\x1b[{i}B");
        }
        if left > 0 {
            let _ = write!(out, "\x1b[{left}C");
        }
        out.push_str(&line.replace("$1", &color(accent)).replace("$2", &color(text)));
    }
    out.push_str("\x1b[m\x1b8");
    Ok(out)
}

/// Terminals that are opening read either the old file or the new one, never half of it.
fn replace(path: &Path, data: &[u8]) -> Res<()> {
    let tmp = path.with_extension("tmp");
    fs::write(&tmp, data)?;
    Ok(fs::rename(tmp, path)?)
}

/// Kitty graphics commands: load frame 1 and show it, add the others, loop.
/// https://sw.kovidgoyal.net/kitty/graphics-protocol/#animation
fn commands(frames: &Path, w: usize, h: usize, gaps: &[usize], play: usize) -> String {
    let file = base64(frames.as_os_str().as_encoded_bytes());
    let size = w * h * 4;
    let data = |n: usize| format!("q=2,I=7301,f=32,t=f,s={w},v={h},S={size},O={}", n * size);
    // C=1: the cursor stays, fastfetch places the text itself
    let mut out = format!("\x1b_Ga=T,C=1,c={LOGO_COLS},r={LOGO_ROWS},{};{file}\x1b\\", data(0));
    if gaps.len() > 1 {
        let _ = write!(out, "\x1b_Ga=a,q=2,I=7301,r=1,z={}\x1b\\", gaps[0]);
        for (n, gap) in gaps.iter().enumerate().skip(1) {
            let _ = write!(out, "\x1b_Ga=f,z={gap},{};{file}\x1b\\", data(n));
        }
        // v=1 loops forever, v=n plays n-1 times and stays on the last frame
        let times = if play == 0 { 0 } else { (play * 1000).div_ceil(gaps.iter().sum::<usize>().max(1)) };
        let _ = write!(out, "\x1b_Ga=a,q=2,I=7301,s=3,v={}\x1b\\", times + 1);
    }
    out
}

fn base64(data: &[u8]) -> String {
    const SET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    data.chunks(3)
        .flat_map(|c| {
            let n = (c[0] as u32) << 16 | (*c.get(1).unwrap_or(&0) as u32) << 8 | *c.get(2).unwrap_or(&0) as u32;
            (0..4).map(move |i| if i <= c.len() { SET[(n >> (18 - 6 * i) & 63) as usize] as char } else { '=' })
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn base64_padding() {
        assert_eq!(["", "a", "ab", "abc", "/home/x"].map(|s| base64(s.as_bytes())), ["", "YQ==", "YWI=", "YWJj", "L2hvbWUveA=="]);
    }

    #[test]
    fn background_gets_no_ink() {
        let mut frame = vec![[250u8, 250, 250, 255]; 400];
        frame[210] = [0, 0, 0, 255];
        frame[211] = [0, 0, 0, 255];
        let (kind, spots) = spots(&[frame], 20, 20);
        assert!(kind == Background::Plain);
        assert_eq!((spots[0][0].ink, spots[0][210].ink), (0.0, 1.0));
    }

    #[test]
    fn plays_whole_loops_then_rests() {
        let end = |play| commands(Path::new("/f"), 1, 1, &[500, 1500], play).rsplit("v=").next().unwrap_or_default().to_owned();
        assert_eq!((end(0), end(30), end(1)), ("1\x1b\\".into(), "16\x1b\\".into(), "2\x1b\\".into()));
    }
}
