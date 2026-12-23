//! Waybar module (loaded by Waybar itself, no extra process): workspaces five at a time.
//! 1-5 are one page, 6-10 the next; the page follows the active workspace and rolls over like a counter.
//! "‹" / "›" show up when the hidden page before / after has windows.
//!
//! Purely event driven: Hyprland's event socket wakes it, only changed buttons are touched.
//! Styled in style.css as `#workspaces button(.active|.empty|.urgent)` and `#workspaces .more`.
//! C interface: resources/custom_modules/cffi_example/waybar_cffi_module.h in Waybar.

use std::collections::{BTreeMap, HashSet};
use std::ffi::{CString, c_char, c_int, c_uint, c_void};
use std::io::{ErrorKind, Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::time::Duration;

const PER_PAGE: i32 = 5;
const PAGES: i32 = 2; // always there; more are added if a workspace past 10 is used
const ROLL_MS: c_uint = 170;

/// Window class (lower case, substring) -> glyph. All from the Nerd Font "md" set: same size.
const GLYPHS: &[(&str, char)] = &[
    ("kitty", '\u{f018d}'),
    ("tui-float", '\u{f07b7}'),
    ("zen", '\u{f0239}'),
    ("librewolf", '\u{f0239}'),
    ("chrom", '\u{f0239}'),
    ("thunar", '\u{f024b}'),
    ("mpv", '\u{f040c}'),
    ("obsidian", '\u{f14e7}'),
    ("antigravity", '\u{f0a1e}'),
    ("code", '\u{f0a1e}'),
    ("virt-manager", '\u{f0379}'),
    ("qemu", '\u{f0379}'),
    ("croissant", '\u{f0857}'),
    ("imv", '\u{f02e9}'),
    ("swayimg", '\u{f02e9}'),
    ("loupe", '\u{f02e9}'),
    ("discord", '\u{f066f}'),
    ("vesktop", '\u{f066f}'),
    ("spotify", '\u{f04c7}'),
];
const OTHER: char = '\u{f08c6}';

// ---- the few GTK 3 / GLib functions needed (Waybar already has both loaded) ----

type Widget = *mut c_void;

#[link(name = "gtk-3")]
unsafe extern "C" {
    fn gtk_box_new(orientation: c_int, spacing: c_int) -> Widget;
    fn gtk_button_new() -> Widget;
    fn gtk_button_set_relief(button: Widget, relief: c_int);
    fn gtk_container_add(container: Widget, child: Widget);
    fn gtk_label_new(text: *const c_char) -> Widget;
    fn gtk_label_set_text(label: Widget, text: *const c_char);
    fn gtk_stack_new() -> Widget;
    fn gtk_stack_set_hhomogeneous(stack: Widget, on: c_int);
    fn gtk_stack_set_interpolate_size(stack: Widget, on: c_int);
    fn gtk_stack_set_transition_duration(stack: Widget, ms: c_uint);
    fn gtk_stack_set_transition_type(stack: Widget, kind: c_int);
    fn gtk_stack_set_visible_child(stack: Widget, child: Widget);
    fn gtk_style_context_add_class(ctx: *mut c_void, class: *const c_char);
    fn gtk_style_context_remove_class(ctx: *mut c_void, class: *const c_char);
    fn gtk_widget_get_style_context(w: Widget) -> *mut c_void;
    fn gtk_widget_get_window(w: Widget) -> *mut c_void;
    fn gtk_widget_set_name(w: Widget, name: *const c_char);
    fn gtk_widget_set_no_show_all(w: Widget, on: c_int);
    fn gtk_widget_set_visible(w: Widget, on: c_int);
    fn gtk_widget_show_all(w: Widget);
}
#[link(name = "gdk-3")]
unsafe extern "C" {
    fn gdk_cursor_new_from_name(display: *mut c_void, name: *const c_char) -> *mut c_void;
    fn gdk_window_get_display(window: *mut c_void) -> *mut c_void;
    fn gdk_window_set_cursor(window: *mut c_void, cursor: *mut c_void);
}
#[link(name = "gobject-2.0")]
unsafe extern "C" {
    fn g_object_unref(object: *mut c_void);
    fn g_signal_connect_data(
        object: *mut c_void,
        signal: *const c_char,
        handler: *const c_void,
        data: *mut c_void,
        destroy: *const c_void,
        flags: c_int,
    ) -> u64;
}
#[link(name = "glib-2.0")]
unsafe extern "C" {
    fn g_source_remove(id: c_uint) -> c_int;
    fn g_unix_fd_add(
        fd: c_int,
        condition: c_int,
        callback: extern "C" fn(c_int, c_int, *mut c_void) -> c_int,
        data: *mut c_void,
    ) -> c_uint;
}
const RELIEF_NONE: c_int = 2;
const SLIDE_UP_DOWN: c_int = 7;
const IO_IN_ERR_HUP: c_int = 1 | 8 | 16;

// ---- Hyprland ----

fn socket(name: &str) -> Option<PathBuf> {
    let run = std::env::var_os("XDG_RUNTIME_DIR")?;
    let sig = std::env::var_os("HYPRLAND_INSTANCE_SIGNATURE")?;
    Some(PathBuf::from(run).join("hypr").join(sig).join(name))
}

fn ask(request: &str) -> Option<String> {
    let mut s = UnixStream::connect(socket(".socket.sock")?).ok()?;
    let limit = Some(Duration::from_millis(250));
    s.set_read_timeout(limit).ok()?;
    s.set_write_timeout(limit).ok()?;
    s.write_all(request.as_bytes()).ok()?;
    let mut out = Vec::new();
    s.read_to_end(&mut out).ok()?;
    Some(String::from_utf8_lossy(&out).into_owned())
}

struct Client {
    address: String,
    workspace: i32,
    glyph: char,
}

fn glyph(class: &str) -> char {
    let class = class.to_lowercase();
    GLYPHS.iter().find(|(name, _)| class.contains(name)).map_or(OTHER, |g| g.1)
}

/// Reads the text of `hyprctl clients`. Windows on special workspaces (id < 0) are skipped.
fn parse_clients(text: &str) -> Vec<Client> {
    let mut out = Vec::new();
    let (mut address, mut workspace) = (None, 0);
    for line in text.lines() {
        if let Some(rest) = line.strip_prefix("Window ") {
            address = rest.split(' ').next().map(str::to_owned);
            workspace = 0;
        } else if let Some(rest) = line.strip_prefix("\tworkspace: ") {
            workspace = rest.split(' ').next().and_then(|n| n.parse().ok()).unwrap_or(0);
        } else if let Some(class) = line.strip_prefix("\tclass: ") {
            // take(): a window title with line breaks can't add a second class
            if let Some(address) = address.take().filter(|_| workspace > 0) {
                out.push(Client { address, workspace, glyph: glyph(class) });
            }
        }
    }
    out
}

fn kanji(n: i32) -> String {
    const DIGITS: [&str; 10] = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"];
    let (tens, ones) = (n / 10, DIGITS[(n % 10).unsigned_abs() as usize]);
    match tens {
        0 => ones.into(),
        1 => format!("十{ones}"),
        2..=9 => format!("{}十{ones}", DIGITS[tens as usize]),
        _ => n.to_string(),
    }
}

// ---- the module ----

#[derive(Default, PartialEq, Clone)]
struct Look {
    text: String,
    active: bool,
    empty: bool,
    urgent: bool,
}

struct Slot {
    button: Widget,
    label: Widget,
    look: Look,
}

struct Page {
    row: Widget,
    slots: Vec<Slot>,
}

struct Module {
    stack: Widget,
    before: Widget,
    after: Widget,
    pages: Vec<Page>,
    page: usize,
    active: i32,
    clients: Vec<Client>,
    urgent: HashSet<String>,
    events: Option<UnixStream>,
    source: c_uint,
    pending: Vec<u8>,
}

fn set_class(w: Widget, class: &std::ffi::CStr, on: bool) {
    unsafe {
        let ctx = gtk_widget_get_style_context(w);
        if on {
            gtk_style_context_add_class(ctx, class.as_ptr());
        } else {
            gtk_style_context_remove_class(ctx, class.as_ptr());
        }
    }
}

fn page_of(workspace: i32) -> usize {
    ((workspace.max(1) - 1) / PER_PAGE) as usize
}

/// Windows on the workspace in view have been seen, so they no longer ask for attention
/// (the desktop clock does when it opens).
fn forget_seen(urgent: &mut HashSet<String>, clients: &[Client], active: i32) {
    for c in clients.iter().filter(|c| c.workspace == active) {
        urgent.remove(&c.address);
    }
}

impl Module {
    fn add_page(&mut self) {
        let first = self.pages.len() as i32 * PER_PAGE + 1;
        unsafe {
            let row = gtk_box_new(0, 0);
            let slots = (first..first + PER_PAGE)
                .map(|id| {
                    let button = gtk_button_new();
                    let label = gtk_label_new(c"".as_ptr());
                    gtk_button_set_relief(button, RELIEF_NONE);
                    gtk_container_add(button, label);
                    gtk_container_add(row, button);
                    let data = id as usize as *mut c_void;
                    g_signal_connect_data(button, c"clicked".as_ptr(), on_click as *const c_void, data, std::ptr::null(), 0);
                    Slot { button, label, look: Look::default() }
                })
                .collect();
            gtk_container_add(self.stack, row);
            gtk_widget_show_all(row);
            self.pages.push(Page { row, slots });
        }
    }

    fn load_clients(&mut self) {
        if let Some(text) = ask("clients") {
            self.clients = parse_clients(&text);
            let open: HashSet<&str> = self.clients.iter().map(|c| c.address.as_str()).collect();
            self.urgent.retain(|a| open.contains(a.as_str()));
        }
    }

    fn draw(&mut self) {
        forget_seen(&mut self.urgent, &self.clients, self.active);
        let mut icons: BTreeMap<i32, String> = BTreeMap::new();
        let mut urgent = HashSet::new();
        for c in &self.clients {
            let s = icons.entry(c.workspace).or_default();
            s.push_str(if s.is_empty() { " " } else { "  " });
            s.push(c.glyph);
            if self.urgent.contains(&c.address) {
                urgent.insert(c.workspace);
            }
        }
        // a named or special workspace has no page: stay where we are
        let page = if self.active > 0 { page_of(self.active) } else { self.page };
        if page > 20 {
            return;
        }
        while self.pages.len() <= page {
            self.add_page();
        }

        for (p, pg) in self.pages.iter_mut().enumerate() {
            for (i, slot) in pg.slots.iter_mut().enumerate() {
                let id = p as i32 * PER_PAGE + i as i32 + 1;
                let windows = icons.get(&id);
                let look = Look {
                    text: kanji(id) + windows.map_or("", String::as_str),
                    active: id == self.active,
                    empty: windows.is_none(),
                    urgent: urgent.contains(&id),
                };
                if look == slot.look {
                    continue;
                }
                if look.text != slot.look.text
                    && let Ok(text) = CString::new(look.text.as_str())
                {
                    unsafe { gtk_label_set_text(slot.label, text.as_ptr()) };
                }
                set_class(slot.button, c"active", look.active);
                set_class(slot.button, c"empty", look.empty);
                set_class(slot.button, c"urgent", look.urgent);
                slot.look = look;
            }
        }

        unsafe {
            gtk_widget_set_visible(self.before, icons.keys().any(|&w| page_of(w) < page) as c_int);
            gtk_widget_set_visible(self.after, icons.keys().any(|&w| page_of(w) > page) as c_int);
            set_class(self.before, c"urgent", urgent.iter().any(|&w| page_of(w) < page));
            set_class(self.after, c"urgent", urgent.iter().any(|&w| page_of(w) > page));
            if page != self.page {
                self.page = page;
                gtk_stack_set_visible_child(self.stack, self.pages[page].row);
            }
        }
    }

    /// Reads everything waiting on the event socket, then redraws once. False: socket closed.
    fn read_events(&mut self) -> bool {
        let mut chunk = [0u8; 4096];
        let mut open = true;
        while let Some(stream) = self.events.as_mut() {
            match stream.read(&mut chunk) {
                Ok(0) => { open = false; break }
                Ok(n) => self.pending.extend_from_slice(&chunk[..n]),
                Err(e) if e.kind() == ErrorKind::Interrupted => {}
                Err(e) => { open = e.kind() == ErrorKind::WouldBlock; break }
            }
        }
        let Some(end) = self.pending.iter().rposition(|&b| b == b'\n') else { return open };
        let lines: Vec<u8> = self.pending.drain(..=end).collect();
        let (mut changed, mut reload) = (false, false);
        for line in String::from_utf8_lossy(&lines).lines() {
            let Some((event, data)) = line.split_once(">>") else { continue };
            match event {
                "workspacev2" => {
                    self.active = data.split(',').next().and_then(|n| n.parse().ok()).unwrap_or(0);
                    changed = true;
                }
                "focusedmonv2" => {
                    self.active = data.rsplit(',').next().and_then(|n| n.parse().ok()).unwrap_or(0);
                    changed = true;
                }
                "openwindow" | "closewindow" | "movewindowv2" => reload = true,
                "urgent" => changed |= self.urgent.insert(data.to_owned()),
                "activewindowv2" => changed |= self.urgent.remove(data),
                _ => {}
            }
        }
        if reload {
            self.load_clients();
        }
        if changed || reload {
            self.draw();
        }
        open
    }
}

extern "C" fn on_click(_button: Widget, id: *mut c_void) {
    ask(&format!("dispatch hl.dsp.focus({{ workspace = {} }})", id as usize));
}

extern "C" fn on_realize(stack: Widget, _data: *mut c_void) {
    unsafe {
        let window = gtk_widget_get_window(stack);
        if window.is_null() {
            return;
        }
        let cursor = gdk_cursor_new_from_name(gdk_window_get_display(window), c"pointer".as_ptr());
        if !cursor.is_null() {
            gdk_window_set_cursor(window, cursor);
            g_object_unref(cursor);
        }
    }
}

extern "C" fn on_event(_fd: c_int, _condition: c_int, module: *mut c_void) -> c_int {
    let module = unsafe { &mut *module.cast::<Module>() };
    let open = module.read_events();
    if !open {
        module.source = 0; // returning 0 removes it
    }
    open as c_int
}

// ---- called by Waybar ----

#[repr(C)]
pub struct InitInfo {
    obj: *mut c_void,
    waybar_version: *const c_char,
    get_root_widget: extern "C" fn(*mut c_void) -> Widget,
    queue_update: extern "C" fn(*mut c_void),
}

#[unsafe(no_mangle)]
#[allow(non_upper_case_globals)]
pub static wbcffi_version: usize = 2;

/// # Safety
/// Called by Waybar on the GTK thread, with a valid `info`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wbcffi_init(info: *const InitInfo, _config: *const c_void, _len: usize) -> *mut c_void {
    unsafe {
        let info = &*info;
        let bar = gtk_box_new(0, 0);
        gtk_widget_set_name(bar, c"workspaces".as_ptr());
        let arrow = |text: &std::ffi::CStr| {
            let label = gtk_label_new(text.as_ptr());
            set_class(label, c"more", true);
            gtk_widget_set_no_show_all(label, 1); // Waybar shows everything once at start
            label
        };
        let (before, after) = (arrow(c"‹"), arrow(c"›"));
        let stack = gtk_stack_new();
        gtk_stack_set_hhomogeneous(stack, 0);
        gtk_stack_set_interpolate_size(stack, 1);
        gtk_stack_set_transition_type(stack, SLIDE_UP_DOWN);
        gtk_stack_set_transition_duration(stack, ROLL_MS);
        g_signal_connect_data(stack, c"realize".as_ptr(), on_realize as *const c_void, std::ptr::null_mut(), std::ptr::null(), 0);
        for w in [before, stack, after] {
            gtk_container_add(bar, w);
        }
        gtk_container_add((info.get_root_widget)(info.obj), bar);

        // subscribe first, so nothing is missed between the first reading and the events
        let events = socket(".socket2.sock").and_then(|p| UnixStream::connect(p).ok());
        let mut module = Box::new(Module {
            stack,
            before,
            after,
            pages: Vec::new(),
            page: 0,
            active: ask("activeworkspace") // "workspace ID 1 (1) on monitor ..."
                .and_then(|t| t.split(' ').nth(2)?.parse().ok())
                .unwrap_or(1),
            clients: Vec::new(),
            urgent: HashSet::new(),
            events,
            source: 0,
            pending: Vec::new(),
        });
        for _ in 0..PAGES {
            module.add_page();
        }
        module.load_clients();
        module.draw();

        let fd = module.events.as_ref().filter(|s| s.set_nonblocking(true).is_ok()).map(|s| s.as_raw_fd());
        let module = Box::into_raw(module);
        if let Some(fd) = fd {
            (*module).source = g_unix_fd_add(fd, IO_IN_ERR_HUP, on_event, module.cast());
        }
        module.cast()
    }
}

/// # Safety
/// `module` is what `wbcffi_init` returned. Waybar destroys the widgets itself.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wbcffi_deinit(module: *mut c_void) {
    unsafe {
        let module = Box::from_raw(module.cast::<Module>());
        if module.source != 0 {
            g_source_remove(module.source);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn numbers() {
        let all: Vec<_> = [1, 5, 10, 11, 20, 42].into_iter().map(kanji).collect();
        assert_eq!(all, ["一", "五", "十", "十一", "二十", "四十二"]);
    }

    #[test]
    fn pages() {
        assert_eq!([1, 5, 6, 10, 11].map(page_of), [0, 0, 1, 1, 2]);
    }

    #[test]
    fn clients() {
        let text = "Window ab1 -> x:\n\tmapped: 1\n\tworkspace: 7 (7)\n\tclass: kitty\n\ttitle: a\n\tclass: evil\n\n\
                    Window ab2 -> y:\n\tworkspace: -98 (special:scratch)\n\tclass: kitty\n\n\
                    Window ab3 -> z:\n\tworkspace: 1 (1)\n\tclass: Whatever\n";
        let got: Vec<_> = parse_clients(text).into_iter().map(|c| (c.address, c.workspace, c.glyph)).collect();
        assert_eq!(got, [("ab1".into(), 7, glyph("kitty")), ("ab3".into(), 1, OTHER)]);
    }

    #[test]
    fn urgent_only_out_of_sight() {
        let at = |address: &str, workspace| Client { address: address.into(), workspace, glyph: OTHER };
        let mut urgent: HashSet<String> = ["here", "there", "not-open-yet"].map(String::from).into();
        forget_seen(&mut urgent, &[at("here", 1), at("there", 2)], 1);
        assert_eq!(urgent, ["there", "not-open-yet"].map(String::from).into());
    }
}
