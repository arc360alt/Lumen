# Smooth start-up: firmware → boot screen → login screen → desktop

The goal is one picture from the firmware's logo to the desktop: no kernel text, no blinking cursor, no black screen
between the boot screen and the login screen, and no change of display mode.

## The pieces

**Kernel command line** (installer: `GRUB_CMDLINE_LINUX_DEFAULT`; live ISO: its boot entries; existing installs:
update step 0011, when the line is still the installer's):

    quiet splash loglevel=3 rd.udev.log_level=3 vt.global_cursor_default=0 systemd.show_status=auto

- `quiet loglevel=3` hide the kernel's messages, and `rd.udev.log_level=3` the start-up image's udev messages.
- `vt.global_cursor_default=0` hides the text console's blinking cursor.
- `systemd.show_status=auto` only shows systemd's status when something is slow or fails.
- No mode (`video=`) is forced: kernel mode setting keeps the mode the firmware set, which is the screen's own
  resolution.

**Start-up menu** (GRUB):
- When Lumen is the only system on the disk, the menu is hidden (`GRUB_TIMEOUT_STYLE=hidden`, `GRUB_TIMEOUT=3`,
  written by the installer, or by update step 0011 while `/etc/default/grub` still has Arch's settings). The
  firmware's logo stays up for those 3 s. Esc shows the menu, with the snapshots under the normal entry. Next to
  another system (a manual install, os-prober on) the menu stays visible.
- It also comes up by itself when the last start-up after an update didn't reach the desktop (`01_lumen_bootcount`,
  docs/snapshots.md).
- `/etc/grub.d/02_lumen_quiet` hides GRUB's "Loading Linux …" and "Loading initial ramdisk …". Arch's `10_linux`
  always prints them, and GRUB's `echo` can't be turned off. But every entry first calls `load_video`, a function
  of `00_header`, so Lumen redefines it to also set the text colour to black on black. The menu keeps its colours
  (`menu_color_*`). One cost: if a kernel fails to load, GRUB's error is invisible too, and you're back in the menu
  after a key. `chmod -x` the script to see the text again.

**Start-up image** (`/etc/mkinitcpio.conf.d/10-lumen.conf`, written by the installer):

    HOOKS=(base systemd plymouth autodetect microcode modconf kms keyboard sd-vconsole block [sd-encrypt] filesystems fsck)

- `plymouth` comes before `sd-encrypt`, so the passphrase is asked on the boot screen.
- `kms` puts the graphics driver into the start-up image, which gives **early KMS** for amdgpu, i915, xe and
  nouveau (autodetect: the ones this computer has), as well as virtio-gpu and bochs in VMs.
- **NVIDIA:** `nvidia_drm modeset=1 fbdev=1` (`/etc/modprobe.d/lumen-nvidia-kms.conf`, included in the start-up
  image by `modconf`). When NVIDIA's card drives the screen, the installer also loads the driver in the start-up
  image (`/etc/mkinitcpio.conf.d/20-lumen-nvidia.conf`). On hybrid laptops the other graphics chip drives the
  screen, and its driver is the early one.

**The boot screen** (Plymouth theme `lumen`, `/usr/share/plymouth/themes/lumen`):
- It shows the login screen's wallpaper: LiquidDesktop's "Alpine Lake" (`peaks`) at night, drawn by LiquidDesktop's
  own code (`tools/render-wallpaper`, run by `tools/make-branding.sh`). There's one picture per screen shape (16:9,
  16:10, 3:2, 4:3). It's scaled like the login screen's, to cover the screen at 102%.
- The Lumen drop sits in the middle, with a thin progress bar under it.
- The encrypted disk's passphrase field is the login screen's round glass field (260×38, "Enter Password"), in the
  place where the login screen has it, with "Unlock the disk" above it.
- Sizes follow the screen's height. HiDPI screens (taller than 1350 pixels) get the `@2x` images.
  `DeviceScale=1` in `/etc/plymouth/plymouthd.conf` lets the theme do its own scaling.

**The hand-over** (`/etc/systemd/system/greetd.service`, a copy of Arch's unit with these changes, and
`/usr/lib/lumen/plymouth-handover`):
1. greetd no longer waits for `plymouth-quit-wait.service`. That waits until Plymouth has ended, which blanks the
   screen first. It also `Conflicts=plymouth-quit.service`, which would blank it too, the way GDM does it.
2. `ExecStartPre=plymouth deactivate`: Plymouth lets go of the screen and leaves its last picture up. The login
   screen's compositor then takes the screen over in the mode it already has. greetd starts
   `liquid-desktop-greeter --compositor` (`/etc/greetd/config.toml`), so that compositor is LiquidDesktop's own
   `liquid-compositor`. When `liquid-compositor` isn't installed, the greeter falls back to cage by itself.
3. The login screen ends Plymouth once it has drawn its first frame: `plymouth quit --retain-splash`, when
   `$LIQUID_PLYMOUTH=1`, which Lumen sets in `/etc/greetd/config.toml` (LiquidDesktop request 17).
4. `lumen-plymouth-handover.service` makes sure Plymouth ends anyway, for LiquidDesktop versions without step 3: 4 s
   after the greeter's processes appear, at most 20 s after greetd starts. That lets
   `plymouth-quit-wait.service`, which getty and the rest of the start-up wait for, finish.
5. The login screen runs with `LIBSEAT_BACKEND=logind`. Lumen has no seatd, and the compositor (cage in particular)
   otherwise tries it first and writes "[libseat] Could not connect to socket /run/seatd.sock" onto the screen.
6. `getty@tty1` is off (greetd uses tty1, and `Conflicts=getty@tty1.service`): no text login flashes on it.

**Who runs `plymouth quit`:** the login screen (LiquidDesktop). Only it knows when its first frame is on screen.
Lumen's service is a safety net, not the mechanism. Since Plymouth has already let go of the screen (step 2), the
safety net quitting late is never visible.

If Plymouth isn't installed, or the theme fails, every step does nothing (`plymouth --ping` fails) and the start-up
works as before.

## What still flickers

Measured in QEMU (OVMF, 1280×800, `virtio-vga` and `-vga std`; screendumps every 0.25–0.5 s; docs/testing.md).
An installed system, Btrfs, no encryption:

| time | screen | |
|---|---|---|
| 0–1 s | black, then the firmware's logo | the firmware |
| 1–4.5 s | the firmware's logo | GRUB's hidden menu waits 3 s; the logo stays |
| 4.5–8 s | **black** | the firmware hands over to GRUB's graphics and GRUB loads the kernel and the start-up image (about 3 s in a VM) |
| 8 s | the boot screen: wallpaper, drop, bar | Plymouth, from the start-up image |
| 9 s | **black with a mouse cursor, about 0.5 s** | cage, the login screen's compositor then, starting |
| 9.6 s | **the login screen's plain background colour, one frame** | the greeter window before its wallpaper is drawn |
| 10 s | the login screen | |

Before the GRUB and libseat changes the same VM showed:
- GRUB's 5 s menu;
- "Loading Linux linux-lumen …" / "Loading initial ramdisk …" for about 5 s;
- libseat's lines;
- 2 s of black.

The login screen came up at 15 s.

What's left, and why:
- **Black while GRUB loads the kernel** (4.5–8 s): GRUB clears the firmware's logo when it sets up its graphics,
  and Plymouth can only start once the kernel and the start-up image have loaded. On real hardware with an NVMe
  disk this is well under a second. Showing the logo through this would need GRUB's graphical theme with the
  firmware's logo (BGRT), which GRUB doesn't support, or a switch to systemd-boot, which keeps the firmware's logo.
  Neither is done here: GRUB is what makes the snapshot entries and the boot counting work.
- **cage's black frame and the greeter's first frame** (9–10 s), measured with `--cage`. Lumen now starts the
  greeter with `--compositor`, LiquidDesktop's own compositor, which is meant to commit no frame before the
  greeter's (LIQUIDDESKTOP-REQUESTS.md item 17). It isn't measured yet. With the cage fallback, this flash stays.
- **Night to day:** the boot screen is always the night picture, and the login screen in daytime is the day one, so
  the picture changes at the hand-over. Request 17, ask 3 (a cross-fade). The boot screen can't follow the time of
  day: its pictures are fixed in the start-up image.
- **Text with `-vga std` (bochs) and `virtio-vga`** looks the same; no mode change was seen with either. The
  resolution stayed 1280×800 from the firmware to the desktop.
- **The live ISO** has a different path: about 3 s of black while the larger start-up image loads from the disc
  before Plymouth, and LiquidDesktop's own splash on black for about 0.5 s before the desktop (auto-login skips the
  login screen).
- **Not measured:** a real NVIDIA card (VMs have none: `nvidia_drm.modeset=1 fbdev=1` is set but untested), and the
  passphrase screen of an encrypted install.
