#!/usr/bin/env bash
# setup-graphical-boot.sh - run once with sudo (install.sh does it for you).
# Boot chain: GRUB hidden (boots Arch straight away) -> Lenovo logo (Plymouth "bgrt"
# theme, no text) -> autologin on tty1 -> Hyprland starts locked, hyprlock is the
# password prompt. Safe to run again: it only rebuilds the initramfs / GRUB config
# when something changed.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }
user=${SUDO_USER:?run via sudo from your user}
initramfs=0
grubcfg=0

echo "==> Packages (plymouth)"
pacman -S --needed --noconfirm plymouth >/dev/null

echo "==> mkinitcpio: plymouth hook after udev"
if ! grep -qE '^HOOKS=.*\bplymouth\b' /etc/mkinitcpio.conf; then
    cp /etc/mkinitcpio.conf /etc/mkinitcpio.conf.bak-plymouth
    sed -i -E '/^HOOKS=/ s/\b(udev|systemd)\b/& plymouth/' /etc/mkinitcpio.conf
    initramfs=1
fi

echo "==> Plymouth theme: bgrt (firmware/Lenovo logo + spinner)"
if [[ $(plymouth-set-default-theme) != bgrt ]]; then
    plymouth-set-default-theme bgrt
    initramfs=1
fi

if [[ -f /etc/default/grub ]]; then
    echo "==> GRUB: quiet splash, no menu"
    cp -n /etc/default/grub /etc/default/grub.bak-dotfiles
    if ! grep -qE '^GRUB_CMDLINE_LINUX_DEFAULT=.*\bsplash\b' /etc/default/grub; then
        sed -i -E 's/^(GRUB_CMDLINE_LINUX_DEFAULT=".*)"/\1 splash"/' /etc/default/grub
        grubcfg=1
    fi
    set_grub() {   # set_grub KEY VALUE - replace or append KEY=VALUE
        grep -qxF "$1=$2" /etc/default/grub && return
        if grep -qE "^#?$1=" /etc/default/grub; then
            sed -i -E "s/^#?$1=.*/$1=$2/" /etc/default/grub
        else
            echo "$1=$2" >> /etc/default/grub
        fi
        grubcfg=1
    }
    set_grub GRUB_TIMEOUT 1
    set_grub GRUB_TIMEOUT_STYLE hidden
else
    echo "==> No GRUB found: add 'quiet splash' to your boot loader's kernel line yourself"
fi

# Unified kernel image (archinstall's default): the kernel line is baked into the .efi from
# /etc/kernel/cmdline and what /etc/default/grub says is ignored.
cmdline=${CMDLINE_FILE:-/etc/kernel/cmdline}
if [[ -f $cmdline ]] && grep -qsE '^[a-z]+_uki=' /etc/mkinitcpio.d/*.preset; then
    echo "==> Unified kernel image: quiet splash"
    line=$(tr '\n' ' ' < "$cmdline"); line=${line%"${line##*[! ]}"}
    new=$line
    for opt in quiet splash loglevel=3 rd.udev.log_level=3 systemd.show_status=auto; do
        [[ " $new " == *" $opt "* ]] || new+=" $opt"
    done
    if [[ $new != "$line" ]]; then
        cp -n "$cmdline" "$cmdline.bak-dotfiles"
        printf '%s\n' "$new" > "$cmdline"
        initramfs=1
    fi
fi

echo "==> Autologin on tty1 for $user"
conf=/etc/systemd/system/getty@tty1.service.d/autologin.conf
want="[Service]
ExecStart=
ExecStart=-/sbin/agetty -o '-p -f -- \\\\u' --noclear --noissue --autologin $user %I \$TERM"
if [[ $(cat "$conf" 2>/dev/null) != "$want" ]]; then
    install -d "$(dirname "$conf")"
    printf '%s\n' "$want" > "$conf"
    systemctl daemon-reload
fi

if (( initramfs )); then echo "==> Rebuilding initramfs"; mkinitcpio -P; fi
if (( grubcfg || initramfs )) && [[ -f /etc/default/grub ]]; then
    echo "==> Rebuilding GRUB config"; grub-mkconfig -o /boot/grub/grub.cfg
fi
echo "Boot setup done."
