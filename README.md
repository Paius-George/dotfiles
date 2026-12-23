# Arch Linux Dotfiles

Minimal, low-RAM **Arch Linux + Hyprland (Lua)** desktop: one always-on **Quickshell** process (the island) that creates its panels when opened and destroys them when closed, and colors from the wallpaper everywhere.

## Preview

![Desktop and fastfetch](assets/desktop.webp)

| Wallpaper picker (`SUPER + W`, video wallpapers too) | Control center (`SUPER + A`) |
| :---: | :---: |
| ![Wallpaper picker](assets/wallpicker.webp) | ![Control center](assets/control.webp) |

| Launcher and calculator (`SUPER + D`) | Music with synced lyrics (`SUPER + M`) |
| :---: | :---: |
| ![Launcher](assets/launcher.webp) | ![Music panel](assets/music.webp) |

| Capture menu (`Print`: screenshot / annotate / OCR / record) | Lock screen (`SUPER + Escape`) |
| :---: | :---: |
| ![Capture menu](assets/capture.webp) | ![Lock screen](assets/lock.webp) |

## Install

On a fresh Arch install, as your normal user:

```bash
git clone https://github.com/Paius-George/dotfiles ~/dotfiles && ~/dotfiles/install.sh
```

It asks for the sudo password once and does the rest, then you reboot:

1. `pacman.conf` (colors, ILoveCandy, parallel downloads) and the packages in `packages/pacman.txt`
2. `yay` (built from the AUR if missing) and the packages in `packages/aur.txt`
3. symlinks, file by file: `config/` → `~/.config`, `scripts/` → `~/.local/bin`, `shell/` → `~`; anything already there moves to `~/.dotfiles-backup/<date>/`
4. `rembg` for the depth clock, a first color theme (from the first image in `~/Pictures/Wallpapers`, or a neutral blue), GTK defaults
5. user services: Waybar, hypridle, polkit agent, battery-watch and night light timers
6. system: zram + sysctl tuning, never sleeps, locks or turns the screen off by itself (idle or closed lid), NetworkManager / Bluetooth / power profiles, Plymouth logo, GRUB without a menu, autologin on tty1 (Hyprland starts locked behind hyprlock)

Running it again only fixes what's missing. `./install.sh --links-only` just relinks, `--dry-run` shows what would change. After installing new packages, `sync-pkgs` updates the lists.

## Stack

- **Session:** Hyprland (Lua config, flat and matte: 1 px borders, 12 px corners, no blur or shadows, animations under 200 ms, tab groups, gestures), `uwsm`, `hyprlock`, `hypridle` (only for locking; nothing happens on idle), `hyprsunset`, `awww` + `mpvpaper` (video wallpapers pause while windows are open)
- **Bar:** three floating pieces, with the island and its clock in the middle; Waybar (matte, event-driven) draws the other two: kanji workspaces left, five at a time (`tools/src/lib.rs`, a small Rust module loaded by Waybar), memory (click: `btop`) / volume / network / battery / notification readouts right
- **Dynamic island** (`quickshell/island`, the only always-on Quickshell process, ~185 MB): clock, volume and brightness, current track, notifications (it is also the notification daemon: cards top right, history, do-not-disturb; no dunst), a screenshot thumbnail you can drag or click to annotate, a clock window with the month, the day and the year as scales, as see-through as the terminals, that steps aside when its workspace gets another window (`SUPER + SHIFT + C`; `touch ~/.cache/wallpaper/depth-clock` for a big one behind the wallpaper's subject). It hides its clock over fullscreen windows and turns on Do Not Disturb at night, in fullscreen and while sharing the screen.
- **On-demand panels** (Quickshell, inside the island process so they open at once): wallpaper picker, launcher with calculator, control center, window switcher, workspace overview, notification center, music popup with synced lyrics, clipboard, emoji, notepad, calendar, capture menu, power menu, keybinds
- **Automations:** battery saver on unplug or under 20%, night light from sunset to sunrise, focus mode (`SUPER + Z`: no bar, island or notifications)
- **Theming:** `tools/src/bin/wallpaper-palette.rs` works like pywal, without needing it: near-black backgrounds with the wallpaper's tint, its strongest hue as the accent and its other hues for the terminal, all kept readable, red and green left as they are (dark / light). Black-and-white wallpapers stay grey and the control center offers a few accents. It writes the colors into Hyprland, Waybar, Kitty, Hyprlock, Starship, Yazi, btop, cava, mpv `uosc`, GTK 3/4, Qt 5/6, Zen Browser, Fastfetch, Vim, Obsidian and every Quickshell panel. Fonts: Inter for the UI, JetBrains Mono Nerd Font in the terminal.
- **Terminal greeting:** fastfetch with an animated ASCII logo made from any GIF: `fetch-gif FILE|URL [--blocks|--pixels] [--color] [--zoom N] [--rows N] [--play N]` (`tools/src/bin/fetch-gif.rs`). Kitty plays it by itself, no process stays behind, and it rests after 30 s, so an open terminal costs nothing; it follows the wallpaper colors. `fetch-gif off` puts a still ASCII knight there. The text next to it appears as cipher and resolves in a third of a second (`tools/src/bin/decrypt.rs`), and the lock screen shows a larger still of the same picture.
- **Command line:** `eza` for `ls` / `ll` / `la` / `tree`, `bat` for `cat`, `delta` for git diffs, all in the terminal's 16 colors, so they follow the wallpaper. `Ctrl+T` / `Alt+C` (fzf) preview files and folders with them.
- **Browser:** Zen in the same look, with its own start page (`~/.config/zen/start.html`, links in `config/zen/start-links.js`)
- **Snapshots:** `system/setup-snapshots.sh` sets up `snapper` + `snap-pac`: btrfs snapshots before and after every `pacman` run
- **Apps:** Zen Browser, Kitty, Bash + Starship + `fzf` + `zoxide`, Vim, Yazi, Thunar, btop, mpv, `satty`, `wf-recorder`, `grim` + `slurp`, `tesseract`

## Structure

```text
.
├── config/      # linked into ~/.config
├── scripts/     # linked into ~/.local/bin
├── tools/       # Rust helpers and the Waybar workspaces module, built by install.sh
├── shell/       # linked into ~ (.bashrc, .bash_profile, .vimrc)
├── system/      # files for /etc (zram sysctl, boot setup, libvirt hook), used by install.sh
├── packages/    # pacman.txt, aur.txt (kept current with sync-pkgs)
└── install.sh
```

Files generated from the wallpaper (`hypr/colors.lua`, `waybar/colors.css`, `quickshell/*/Theme.qml` and so on) are not in git. Edit the templates in `config/theme/templates/`; `config/theme/targets.conf` lists where each one goes.

## Keybinds

| Shortcut | Action |
| --- | --- |
| `SUPER + Return` / `D` | Terminal (`kitty`) / Launcher and calculator |
| `SUPER + E` / `Y` | Files (`thunar` / `yazi`) |
| `SUPER + Q` / `F` / `V` / `T` | Close / Fullscreen / Float / Toggle split |
| `SUPER + H J K L` or arrows | Move focus (`+ SHIFT` to swap) |
| `SUPER + 1..0` | Workspace (`+ SHIFT` moves the window) |
| `SUPER + S` / `SHIFT + S` | Scratchpad / Move window there |
| `SUPER + SHIFT + G`, `SUPER + CTRL + ←/→` | Group windows into tabs, switch tabs |
| `SUPER + Tab` / `` SUPER + ` `` | Window switcher / Workspace overview |
| `SUPER + A` | Control center |
| `SUPER + W` / `SHIFT + W` / `SHIFT + T` | Wallpaper picker / Random wallpaper / Dark-light |
| `SUPER + M` | Music popup |
| `SUPER + C` / `SUPER + .` / `SUPER + '` | Clipboard / Emoji / Notepad |
| `SUPER + I` / `N` / `SHIFT + N` | Notification center / Last notification / Dismiss all |
| `SUPER + Z` | Focus mode |
| `SUPER + SHIFT + C` | Open / close the clock window |
| `SUPER + B` | Night light |
| `SUPER + G` / `SUPER + ALT + ↑/↓` | Transparent / solid backgrounds, opacity ±5% |
| `Print` / `SHIFT + Print` / `SUPER + Print` | Capture menu / Screen / Area |
| `SUPER + R` / `SHIFT + R` | Record area / screen (again to stop) |
| `SUPER + O` / `SUPER + P` | OCR to clipboard / Color picker |
| `SUPER + /` | Keybinds cheatsheet |
| `SUPER + Escape` / `X` / `SHIFT + E` | Lock / Power menu / Log out |
