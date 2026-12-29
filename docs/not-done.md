# What isn't done, and why

The boot, updates and snapshots work ([boot.md](boot.md), [updates.md](updates.md), [snapshots.md](snapshots.md)).
These parts of the plan aren't done, or are done differently:

**Snapshots**
- **Existing installs keep their subvolume layout** (`@pkg` and no `@cache`, `@tmp`, `@var_lib_flatpak`). Moving
  `/var/cache`, `/var/tmp` and `/var/lib/flatpak` into new subvolumes means moving data under a running system.
  That's a risk an automatic update shouldn't take. Snapshots, the menu and rollback work on both layouts.
- **Boot counting is GRUB's, not systemd-boot's.** Lumen uses GRUB, and systemd-boot's `+3` counting needs
  systemd-boot. The GRUB version keeps the same idea and the same `boot-complete.target`. GRUB can't write to Btrfs
  or to an encrypted disk, so the counter lives on the EFI partition (or an ext4 `/boot`). BIOS installs with
  `/boot` on Btrfs have nowhere to keep it, so they get no automatic fallback. The menu entries still work.
- **grub-btrfs and snap-pac are replaced, not used.** Their descriptions ("pacman -Syu") and entries (every
  snapshot, whatever its kernel) didn't meet the plan. Lumen's own hooks and menu are separate scripts. No GPL code
  is copied; snapper and GRUB are run as programs.

**Updates**
- **AUR packages aren't in `lumen-update`.** They're built as the user, not as root, and building untrusted
  PKGBUILDs from a root service is unsafe. `lpkg update` does them.
- **No partial upgrades.** Arch updates its packages together, so choosing one `system` or `desktop` update
  installs all of them (the progress says so). Flatpaks and firmware can be chosen one at a time.

**The boot screen**
- **No real blur in the passphrase field.** Plymouth's script themes can't blur what's behind a sprite. The field is
  a pre-drawn translucent "glass" image over the wallpaper. Against this wallpaper it looks very close to the login
  screen's.
- **One wallpaper, the night one.** The boot screen's pictures are fixed in the start-up image and can't follow the
  time of day. LiquidDesktop request 17, ask 3, covers the hand-over to the day picture.
- **About 3 s of black while GRUB loads the kernel** (in a VM; much less from an NVMe disk). See
  [boot.md](boot.md#what-still-flickers).
- **The login screen in `--compositor` mode isn't measured yet.** The black frame was measured with cage, and it
  stays wherever the greeter falls back to cage. Avoiding it with liquid-compositor is LiquidDesktop's side
  (request 17).

**Not tested in a VM**
- NVIDIA (`nvidia_drm.modeset=1 fbdev=1`): VMs have no NVIDIA card.
- The encrypted install's passphrase screen.
- `lumen-update apply` on the installed VM: it had no updates waiting. `apply` was tested in a container (the whole
  JSON stream, the lock), and the power-cut `resume` wasn't run.
- Firmware updates: VMs have no updatable firmware.

**Needs from LiquidDesktop:** LIQUIDDESKTOP-REQUESTS.md items 17 (the hand-over), 18 (Software Update through
`lumen-update`) and 19 (Time Machine's system snapshots, the snapshot banner, the recovery notice).
