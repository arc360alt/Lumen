# Testing the boot, updates and snapshots in a VM

Everything here runs in QEMU on the computer that builds Lumen (`./run-vm.sh`, or the commands below). Build an ISO
first: `./build-docker.sh --fast`.

## The boot screen and the hand-over to the login screen

Boot the live ISO with each kind of virtual graphics card:

```sh
./run-vm.sh --no-gl                # virtio-gpu (virtio_gpu DRM driver)
qemu-system-x86_64 -enable-kvm -m 3G -machine q35 -vga std \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/x64/OVMF_CODE.4m.fd \
  -cdrom out/lumen-*.iso          # bochs (bochs DRM driver)
```

To check frame by frame, start QEMU with `-display none -qmp unix:qmp.sock,server,nowait`. Then send QMP
`screendump` every 0.25 s from power-on until the desktop and look at the frames, or at their brightness.

What to look for:
- The firmware logo, which stays up during GRUB's hidden 3 s (the live ISO's menu is visible), then the wallpaper
  with the drop and the progress bar.
- No text in between: kernel messages are hidden by `quiet loglevel=3 rd.udev.log_level=3`, systemd's status by
  `systemd.show_status=auto`, and the console cursor by `vt.global_cursor_default=0`.
- Then the login screen on the same wallpaper.

Known, and expected, behaviour is in [boot.md](boot.md#what-still-flickers).

In a headless VM, QMP `send-key` drives it. Wait for the getty to show its prompt before typing a login: it starts
when you switch to tty2. root's shell is zsh, so quote `===`-style markers. Write results to `/dev/ttyS0` and
start QEMU with `-serial file:serial.log` to read them from outside. A QEMU `fat:` drive is the easy way to pass
files in; it's read once, when QEMU starts.

Things to check on an installed system:
- `systemctl status greetd lumen-plymouth-handover`: greetd started, the hand-over finished.
- `journalctl -b -u lumen-plymouth-handover`.
- `plymouth --ping; echo $?`: should be 1 once the login screen is up.
- `systemctl is-enabled getty@tty1`: should be `disabled`.
- `grep -c color_normal=black /boot/grub/grub.cfg`: 1 (`02_lumen_quiet`); the snapshot entries come right after
  `10_linux`.

**Encrypted disk:** install with encryption. At start-up the passphrase field should look like the login screen's,
"Unlock the disk" above it, with "Enter Password" inside until you type.

## Snapshots and the start-up menu

Install onto the VM's disk with Btrfs (the installer, or `lumen-install` with `"filesystem": "btrfs"`), then start
it (`./run-vm.sh --installed`).

```sh
lumen-snapshots status --json         # available, nothing booted, default 0
lumen-snapshots list --json | jq .    # "Lumen installed", kind "installed"
sudo pacman -S --noconfirm cowsay     # → "Before installing cowsay" / "After installing cowsay", kind install
lumen-snapshots list --json | jq -c '.snapshots[] | [.number, .type, .kind, .description]'
cat /boot/grub/lumen-snapshots.cfg    # rewritten within a few seconds (lumen-snapshots-menu.path)
```

- **Restart, press Esc while the firmware's logo shows (the menu is hidden), and pick Lumen snapshots › one of
  them.** You get the system as it was then: `findmnt /` is `overlay`,
  `cat /run/lumen/snapshot-boot` gives the number, and `lumen-snapshots status --json` reports it as
  `booted_snapshot`. Files you change are gone after the next restart.
- **Restore:** `lumen-snapshots rollback N` asks for the password through polkit. It takes "Before restoring the
  system from snapshot N" first, then says to restart. After the restart `cowsay` is gone (or back), and `/home`
  hasn't changed.
- **Undo the restore:** `lumen-snapshots rollback <the "Before restoring" number>`.
- `sudo lumen-snapshots cleanup` deletes the `@before-rollback-*` copies, except the running system's.

## Updates

```sh
lumen-update check --json | jq .                       # as yourself: a list (cached the second time: instant)
lumen-update check --json --refresh | jq '.updates | length'
lumen-update apply --json-progress --ids system:<name>  # polkit asks; JSON lines; the last is "done"
lumen-update                                            # the words version
```

- **Progress:** every line parses (`… | jq -c .`). `percent` never goes down. The last line is
  `{"phase":"done","ok":true,"snapshot":N,"reboot_required":…}`, and snapshot N is "Before updating …".
- **One at a time:** start a second `apply` while one runs. It answers
  `{"phase":"error",…"Another update is running…"}` and then `done` with `ok: false`.
- **A power cut:** start an update with many packages and `system_reset` the VM (QMP) during the install phase.
  At the next start-up, `journalctl -b -u lumen-update-resume` shows the transaction being finished before the
  login screen, and `/var/lib/lumen-update/in-progress` is gone.
- **Firmware:** VMs have no updatable firmware, so the firmware part shows nothing; `fwupdmgr get-devices` lists
  what fwupd sees. On a laptop below 30%, the firmware step only prints a message.

## The automatic fallback

After an update (or by hand: `sudo lumen-snapshots arm`):

```sh
sudo grub-editenv /efi/EFI/Lumen/lumen-boot.env list   # lumen_tries=3
```

1. Make the next three start-ups fail before the login screen is up, for instance by resetting the VM (QMP
   `system_reset`) when the boot screen appears. GRUB lowers the counter each time: 3 → 2 → 1 → 0.
2. The fourth start-up goes to "Lumen — before the last update" by itself. Check that `/run/lumen/recovered-from-update`
   exists and that `lumen-snapshots status --json` shows `recovered_from_update: true`.
3. `sudo lumen-snapshots boot-normal` and a restart bring the normal system back. A start-up that reaches the
   login screen and keeps it up for a minute clears the counter (`lumen-boot-ok.service`).
