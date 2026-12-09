#!/usr/bin/env bash
# install.sh - symlink dotfiles into $HOME (backs up any existing files)
# Usage: ./install.sh [--dry-run] [--setup]
#   --dry-run  preview symlinks without changing anything
#   --setup    also enable systemd user services/timers and apply GTK defaults
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_DIR="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
DRY_RUN=0
DO_SETUP=0

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    --setup)   DO_SETUP=1 ;;
    *)
      echo "Usage: $0 [--dry-run] [--setup]" >&2
      exit 1 ;;
  esac
done

linked=0
skipped=0
backed_up=0

link_file() {
  local src="$1" dst="$2" rel="$3"

  if [[ -L "$dst" && "$(readlink -f "$dst")" == "$(readlink -f "$src")" ]]; then
    skipped=$((skipped + 1))
    return
  fi

  if [[ -e "$dst" || -L "$dst" ]]; then
    if (( DRY_RUN )); then
      echo "[dry-run] backup $dst -> $BACKUP_DIR/$rel"
    else
      mkdir -p "$(dirname "$BACKUP_DIR/$rel")"
      mv "$dst" "$BACKUP_DIR/$rel"
    fi
    backed_up=$((backed_up + 1))
  fi

  if (( DRY_RUN )); then
    echo "[dry-run] link   $dst -> $src"
  else
    mkdir -p "$(dirname "$dst")"
    ln -s "$src" "$dst"
  fi
  linked=$((linked + 1))
}

link_tree() {
  local src_root="$1" dst_root="$2" prefix="$3"
  while IFS= read -r -d '' src; do
    local rel="${src#"$src_root"/}"
    link_file "$src" "$dst_root/$rel" "$prefix/$rel"
  done < <(find "$src_root" -type f -print0 | sort -z)
}

link_tree "$REPO_DIR/config"  "$HOME/.config"    ".config"
link_tree "$REPO_DIR/scripts" "$HOME/.local/bin" ".local/bin"
link_tree "$REPO_DIR/shell"   "$HOME"            "home"

echo "Done: $linked linked, $skipped already linked, $backed_up backed up."
if (( backed_up > 0 && ! DRY_RUN )); then
  echo "Backups saved to: $BACKUP_DIR"
fi

if (( DO_SETUP )); then
  if (( DRY_RUN )); then
    echo "[dry-run] enable systemd user services: waybar.service hypridle.service hyprpolkitagent.service battery-watch.timer"
    echo "[dry-run] mask at-spi-dbus-bus.service"
  else
    systemctl --user daemon-reload
    systemctl --user enable --now waybar.service hypridle.service hyprpolkitagent.service battery-watch.timer
    systemctl --user mask at-spi-dbus-bus.service
    if command -v gsettings >/dev/null; then
      gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark' 2>/dev/null || true
      gsettings set org.gnome.desktop.interface gtk-theme 'adw-gtk3-dark' 2>/dev/null || true
      gsettings set org.gnome.desktop.interface icon-theme 'Papirus-Dark' 2>/dev/null || true
      gsettings set org.gnome.desktop.interface cursor-theme 'Bibata-Modern-Classic' 2>/dev/null || true
    fi
    echo "Systemd user services/timers and GTK defaults applied."
  fi
else
  cat <<'EOF'

Post-install notes (fresh Arch install):
  1. Run `./install.sh --setup` to enable systemd user services/timers and GTK defaults,
     or run manually:
       systemctl --user daemon-reload
       systemctl --user enable --now waybar.service hypridle.service hyprpolkitagent.service battery-watch.timer
       systemctl --user mask at-spi-dbus-bus.service
  2. Generate matugen themes from a wallpaper:
       ~/.local/bin/wallpaper /path/to/wallpaper.jpg
EOF
fi
