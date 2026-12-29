#!/bin/bash
# Snapshots, the Lumen way (docs/snapshots.md): Lumen's own pacman hooks (readable descriptions, lumen=<kind>) and
# start-up menu entries ("Lumen — before the last update", the last five, only ones whose kernel is still there)
# replace snap-pac and grub-btrfs; snapper keeps about 10 important and 5 other snapshots; start-ups after an update
# are counted, and three failures start the system from before it. Not on Btrfs: nothing to do.
set -euo pipefail
# (the menu script was 41_lumen_snapshots in early builds; 11_ puts the entries right under the normal one)
rm -f /etc/grub.d/41_lumen_snapshots
systemctl daemon-reload || true
systemctl enable lumen-boot-state.service >/dev/null 2>&1 || true
[ "$(findmnt -no FSTYPE / 2>/dev/null)" = btrfs ] || { echo "Not on Btrfs: no snapshots."; exit 0; }
[ -f /etc/snapper/configs/root ] || { echo "Snapshots aren't set up here (lumen-snapshots setup turns them on)."; exit 0; }
# the old tools (pacman -R through LUMEN_SNAPSHOT_SKIP: Software Update already took this update's snapshot)
old=()
for p in snap-pac grub-btrfs; do pacman -Q "$p" >/dev/null 2>&1 && old+=("$p"); done
if [ ${#old[@]} -gt 0 ]; then
  systemctl disable --now grub-btrfsd.service >/dev/null 2>&1 || true
  LUMEN_SNAPSHOT_SKIP=1 pacman -Rns --noconfirm "${old[@]}"
fi
lumen-snapshots setup --no-rebuild
systemctl start lumen-snapshots-menu.path >/dev/null 2>&1 || true
lumen-snapshots boot-entries
grub-mkconfig -o /boot/grub/grub.cfg
