#!/bin/bash
# Btrfs installs: set up snapshots (snapper, snap-pac, grub-btrfs), the way new installs have them. Adds the
# @snapshots subvolume at /.snapshots, rebuilds the start-up image (lumen-snapshots hook) and the GRUB menu, and
# takes the first snapshot. Other file systems: nothing to do. See /usr/bin/lumen-snapshots.
set -euo pipefail
[ "$(findmnt -no FSTYPE / 2>/dev/null)" = btrfs ] || { echo "Not on Btrfs: no snapshots."; exit 0; }
[ -f /etc/snapper/configs/root ] && mountpoint -q /.snapshots && { echo "Snapshots are already set up."; exit 0; }
lumen-snapshots setup
lumen-snapshots create "Snapshots turned on" >/dev/null
grub-mkconfig -o /boot/grub/grub.cfg >/dev/null 2>&1 || true
