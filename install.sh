#!/usr/bin/env bash
# install.sh - set up this desktop on Arch Linux in one run.
#
#   git clone https://github.com/Paius-George/dotfiles ~/dotfiles && ~/dotfiles/install.sh
#
# Asks for the sudo password once, then does everything by itself:
#   1. pacman.conf (Color, ILoveCandy, parallel downloads), packages from packages/pacman.txt
#   2. yay (built from the AUR if missing) and packages/aur.txt
#   3. symlinks: config/ -> ~/.config, scripts/ -> ~/.local/bin, shell/ -> ~
#      (files already there are moved to ~/.dotfiles-backup/<date>/)
#   4. rembg for the depth clock, a first color theme, GTK defaults
#   5. user services (Waybar, hypridle, polkit agent, battery and night light timers)
#   6. system: zram, sysctl, no sleep on idle or lid close, NetworkManager / Bluetooth / power profiles, Plymouth boot,
#      GRUB without menu, autologin on tty1 (Hyprland then starts locked via hyprlock)
# Reboot when it's done. Safe to run again: every step skips what is already in place.
#
# Options:
#   --links-only  only (re)create the symlinks
#   --dry-run     show which symlinks would change, change nothing
set -euo pipefail

REPO="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BACKUP="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
DRY=0 LINKS_ONLY=0
for arg in "$@"; do
  case $arg in
    --dry-run)    DRY=1 LINKS_ONLY=1 ;;
    --links-only) LINKS_ONLY=1 ;;
    *) sed -n '2,/^set -e/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 1 ;;
  esac
done

bold=$'\e[1m' dim=$'\e[2m' red=$'\e[31m' off=$'\e[0m'
step() { printf '\n%s==> %s%s\n' "$bold" "$*" "$off"; }
warn() { printf '%s  ! %s%s\n' "$red" "$*" "$off" >&2; }

# ---- symlinks ----------------------------------------------------------------
linked=0 kept=0 moved=0
link_file() {   # link_file SRC DST
  local src=$1 dst=$2
  if [[ -L $dst && $(readlink -f "$dst") == "$(readlink -f "$src")" ]]; then
    kept=$((kept + 1)); return
  fi
  if [[ -e $dst || -L $dst ]]; then
    local rel=${dst#"$HOME"/}
    if (( DRY )); then echo "  backup $dst"; else
      mkdir -p "$(dirname "$BACKUP/$rel")"; mv "$dst" "$BACKUP/$rel"; fi
    moved=$((moved + 1))
  fi
  if (( DRY )); then echo "  link   $dst -> $src"; else
    mkdir -p "$(dirname "$dst")"; ln -s "$src" "$dst"; fi
  linked=$((linked + 1))
}
link_tree() {   # link_tree SRC_DIR DST_DIR
  local src
  while IFS= read -r -d '' src; do
    link_file "$src" "$2/${src#"$1"/}"
  done < <(find "$1" -type f ! -path '*/__pycache__/*' -print0 | sort -z)
}
link_all() {
  step "Linking dotfiles"
  link_tree "$REPO/config"  "$HOME/.config"
  link_tree "$REPO/scripts" "$HOME/.local/bin"
  link_tree "$REPO/shell"   "$HOME"
  echo "  $linked linked, $kept already in place, $moved moved to backup"
  (( moved && ! DRY )) && echo "  backups: $BACKUP"
  return 0
}

if (( LINKS_ONLY )); then link_all; exit 0; fi

# ---- checks and sudo -----------------------------------------------------------
[[ $EUID -ne 0 ]] || { echo "Run as your normal user (not root); it asks for sudo itself." >&2; exit 1; }
[[ -f /etc/arch-release ]] || { echo "This is for Arch Linux." >&2; exit 1; }
echo "${bold}Arch + Hyprland dotfiles installer${off}  ${dim}($REPO)${off}"
sudo -v
while sleep 50; do sudo -n true; kill -0 $$ 2>/dev/null || exit; done 2>/dev/null &
keepalive=$!
trap 'kill $keepalive 2>/dev/null' EXIT

# ---- 1. pacman -----------------------------------------------------------------
step "pacman.conf: colors, ILoveCandy, parallel downloads"
conf=/etc/pacman.conf
sudo sed -i -E 's/^#(Color|VerbosePkgLists)$/\1/; s/^#?ParallelDownloads.*/ParallelDownloads = 5/' "$conf"
grep -qx ILoveCandy "$conf" || sudo sed -i '/^Color$/a ILoveCandy' "$conf"

step "Official packages (packages/pacman.txt)"
sudo pacman -Sy --noconfirm >/dev/null
mapfile -t want < <(grep -vE '^\s*(#|$)' "$REPO/packages/pacman.txt" | sort -u)
mapfile -t avail < <(comm -12 <(printf '%s\n' "${want[@]}") <(pacman -Slq | sort -u))
missing=$(comm -23 <(printf '%s\n' "${want[@]}") <(printf '%s\n' "${avail[@]}") | tr '\n' ' ')
[[ -n $missing ]] && warn "not in the repos, skipped: $missing"
# --ask 4: say yes when a package replaces a conflicting one (e.g. iptables -> iptables-nft)
sudo pacman -Su --needed --noconfirm --ask 4 "${avail[@]}"

# ---- 2. AUR --------------------------------------------------------------------
step "AUR packages (packages/aur.txt)"
if ! command -v yay >/dev/null; then
  tmp=$(mktemp -d)
  git clone --depth 1 https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin"
  (cd "$tmp/yay-bin" && makepkg -si --noconfirm)
  rm -rf "$tmp"
fi
mapfile -t aur < <(grep -vE '^\s*(#|$)|^yay(-bin)?(-debug)?$' "$REPO/packages/aur.txt")
if (( ${#aur[@]} )); then
  yay -S --needed --noconfirm --answerclean None --answerdiff None --removemake --cleanafter "${aur[@]}" \
    || warn "some AUR packages failed; run again later: yay -S ${aur[*]}"
fi

# ---- 3. links ------------------------------------------------------------------
link_all
fc-cache -f >/dev/null 2>&1 || true

# Rust helpers: tools/src/bin -> ~/.local/bin, the Waybar workspaces module -> ~/.local/lib/waybar
step "Building tools"
if cargo build --release --quiet --manifest-path "$REPO/tools/Cargo.toml"; then
  for src in "$REPO"/tools/src/bin/*.rs; do
    install -Dm755 "$REPO/tools/target/release/$(basename "$src" .rs)" "$HOME/.local/bin/$(basename "$src" .rs)"
  done
  install -Dm755 "$REPO/tools/target/release/libwaybar_workspaces.so" "$HOME/.local/lib/waybar/workspaces.so"
  # animated fastfetch logo (Muybridge's galloping horse, public domain); keeps a chosen one
  [[ -e $HOME/.local/share/fetch-gif/logo ]] || "$HOME/.local/bin/fetch-gif" "$REPO/config/fastfetch/horse.gif" || true
else
  warn "tools did not build; no wallpaper accent and no workspaces in the bar"
fi

# ---- 4. extras, theme ------------------------------------------------------------
step "Depth clock (rembg, cuts the subject out of the wallpaper)"
if [[ -x $HOME/.local/share/pipx/venvs/rembg/bin/python ]]; then
  echo "  already installed"
else
  pipx install "rembg[cpu,cli]" >/dev/null 2>&1 \
    && echo "  installed" || warn "rembg failed; the small clock still works (retry: pipx install 'rembg[cpu,cli]')"
fi

step "First color theme"
if [[ -f $HOME/.config/hypr/colors.lua ]]; then
  echo "  a theme already exists, kept"
else
  wp=$(find "$HOME/Pictures/Wallpapers" -maxdepth 1 -type f \
         \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) 2>/dev/null | sort | head -1)
  if [[ -n $wp && -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
    "$HOME/.local/bin/wallpaper" "$wp" || warn "wallpaper failed"
  elif [[ -n $wp ]]; then
    mkdir -p "$HOME/.cache/wallpaper"
    ln -sf "$wp" "$HOME/.cache/wallpaper/current"
    ln -sf "$wp" "$HOME/.cache/wallpaper/color-src"
    touch "$HOME/.cache/wallpaper/first-run"     # `wallpaper --restore` shows it at first login
    matugen image "$wp" -m dark -t scheme-monochrome --prefer saturation -q \
      --import-json-string "$("$HOME/.local/bin/wallpaper-palette" "$wp" dark)" || warn "matugen failed"
    echo "  from $(basename "$wp")"
  else
    matugen color hex "#e6e6e6" -m dark -t scheme-monochrome -q \
      --import-json-string "$("$HOME/.local/bin/wallpaper-palette" /dev/null dark)" || warn "matugen failed"
    echo "  neutral greys (no images in ~/Pictures/Wallpapers yet; add some, then SUPER+W)"
  fi
fi

step "GTK defaults"
"$HOME/.local/bin/grey-folders" || warn "grey folder icons not made"
gs() { gsettings set org.gnome.desktop.interface "$1" "$2" 2>/dev/null || true; }
gs color-scheme prefer-dark
gs gtk-theme adw-gtk3-dark
gs icon-theme Papirus-Dark-Grey
gs cursor-theme Bibata-Modern-Classic
gs cursor-size 24
gs font-name 'Inter 10'
echo "  dark, adw-gtk3, Papirus, Bibata, Inter"

# ---- 5. user services ----------------------------------------------------------
step "User services"
if systemctl --user daemon-reload 2>/dev/null; then
  systemctl --user enable waybar.service hypridle.service hyprpolkitagent.service \
    pipewire-pulse.socket wireplumber.service 2>&1 | grep -v '^Created symlink' || true
  systemctl --user enable --now battery-watch.timer nightlight-auto.timer 2>&1 | grep -v '^Created symlink' || true
  systemctl --user mask at-spi-dbus-bus.service >/dev/null 2>&1 || true
  # the island is the notification daemon: dunst (if installed) must not grab the D-Bus name
  systemctl --user mask dunst.service >/dev/null 2>&1 || true
  echo "  waybar, hypridle, polkit agent, pipewire, battery-watch and night light timers"
else
  warn "no systemd user session; run this again after logging in"
fi

# ---- 6. system -----------------------------------------------------------------
step "zram swap and memory tuning"
printf '[zram0]\ncompression-algorithm = zstd\n' | sudo tee /etc/systemd/zram-generator.conf >/dev/null
sudo install -Dm644 "$REPO/system/99-zram.conf" /etc/sysctl.d/99-zram.conf
sudo sysctl -q --system || true

step "No sleep: the laptop stays on until you shut it down (lid ignored)"
sudo install -Dm644 "$REPO/system/logind-no-suspend.conf" /etc/systemd/logind.conf.d/no-suspend.conf
sudo systemctl kill -s HUP systemd-logind

step "Battery charge limit (75-80%) and package cache cleanup"
sudo install -Dm644 "$REPO/system/99-battery-threshold.rules" /etc/udev/rules.d/99-battery-threshold.rules
sudo udevadm trigger --subsystem-match=power_supply --action=change || true
sudo install -Dm644 "$REPO/system/paccache-keep.conf" /etc/systemd/system/paccache.service.d/keep.conf
sudo systemctl daemon-reload

step "Snapshots of the system before and after updates (btrfs)"
sudo "$REPO/system/setup-snapshots.sh"

step "System services"
# Docker starts on the first `docker` command (socket), not at every boot;
# NetworkManager-wait-online only delays the boot on a laptop
sudo systemctl disable docker.service NetworkManager-wait-online.service >/dev/null 2>&1 || true
for unit in NetworkManager.service bluetooth.service power-profiles-daemon.service \
            systemd-timesyncd.service fstrim.timer paccache.timer docker.socket; do
  systemctl cat "$unit" >/dev/null 2>&1 && sudo systemctl enable --now "$unit" >/dev/null 2>&1 \
    && echo "  $unit" || warn "$unit not enabled"
done
if [[ -d /etc/libvirt ]]; then
  sudo install -Dm755 "$REPO/system/libvirt-qemu-hook" /etc/libvirt/hooks/qemu
  echo "  libvirt hook (performance profile while the win11 VM runs)"
fi

step "Boot: Plymouth logo, no GRUB menu, autologin on tty1"
sudo "$REPO/system/setup-graphical-boot.sh"

cat <<EOF

${bold}Done.${off} Reboot: you land on the hyprlock password screen.
${dim}Zen picks up the wallpaper colors after its first start, on the next wallpaper change (SUPER+W).${off}
EOF
