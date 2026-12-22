#!/usr/bin/env bash
# setup-snapshots.sh - run once with sudo (install.sh does it for you).
# btrfs snapshots of the system partition: snap-pac takes one before and one after every
# pacman run, snapper keeps the last ones. /home, /var/log and the package cache are
# subvolumes of their own, so they are not in the snapshots. Safe to run again.
#
#   sudo snapper list                      the snapshots
#   sudo snapper status 12..13             files an update changed (12 = before, 13 = after)
#   sudo snapper undochange 12..13         put them back; after a kernel update also run
#                                          `sudo pacman -S linux` (/boot is not in the snapshots)
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }
[[ $(findmnt -no FSTYPE /) == btrfs ]] || { echo "/ is not btrfs: no snapshots."; exit 0; }

# Virtual machine disks change all the time and would fill the snapshots with old copies.
# A directory that is its own subvolume is left out (btrfs: the root of one is inode 256).
vms=${VMS_DIR:-/var/lib/libvirt/images}
if [[ -d $vms && $(stat -c %i "$vms") != 256 ]]; then
    if pgrep -f '^[^ ]*qemu-system' >/dev/null; then
        echo "A virtual machine is running: shut it down and run this again." >&2; exit 1
    fi
    echo "==> $vms becomes its own subvolume (the disks are moved, not copied)"
    [[ ! -e $vms.new ]] || { echo "$vms.new is left from an interrupted run: look at it first." >&2; exit 1; }
    btrfs subvolume create "$vms.new" >/dev/null
    chown --reference="$vms" "$vms.new"; chmod --reference="$vms" "$vms.new"
    [[ $(lsattr -d "$vms" | cut -d' ' -f1) != *C* ]] || chattr +C "$vms.new"
    # shares the data blocks when it can, so it is instant and takes no extra space; the old
    # directory is only removed when every file arrived
    cp -a --reflink=auto "$vms/." "$vms.new/"
    diff <(cd "$vms" && find . -type f -printf '%P %s\n' | sort) \
         <(cd "$vms.new" && find . -type f -printf '%P %s\n' | sort)
    mv "$vms" "$vms.old"; mv "$vms.new" "$vms"
    rm -r "$vms.old"
fi

echo "==> Packages (snapper, snap-pac)"
pacman -S --needed --noconfirm snapper snap-pac >/dev/null

if [[ ! -f /etc/snapper/configs/root ]]; then
    echo "==> snapper config for /"
    snapper -c root create-config /
fi
echo "==> Keep the last 10 (5 updates), plus 4 important ones (kernel); nothing on a timer"
snapper -c root set-config TIMELINE_CREATE=no NUMBER_CLEANUP=yes NUMBER_MIN_AGE=1800 \
    NUMBER_LIMIT=10 NUMBER_LIMIT_IMPORTANT=4 EMPTY_PRE_POST_CLEANUP=yes
if ! grep -q '^\[root\]' /etc/snap-pac.ini 2>/dev/null; then
    printf '\n[root]\nimportant_packages = ["linux", "linux-firmware", "systemd", "mkinitcpio"]\n' >> /etc/snap-pac.ini
fi
systemctl enable --now snapper-cleanup.timer >/dev/null 2>&1

[[ -n $(snapper -c root --csvout list --columns description | grep -x 'first snapshot' || true) ]] \
    || snapper -c root create --cleanup-algorithm number --description 'first snapshot'
echo "==> Done:"
snapper -c root list --columns number,type,date,description
