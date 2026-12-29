# Changes requested in LiquidDesktop

Lumen works with LiquidDesktop as it is today (commit `916d4f8`), and nothing here is a blocker.
Each item explains what Lumen does for now and the change that would make it better.

**Since the Wayland rewrite (commit `233ee47`):** LiquidDesktop runs its own compositor (`liquid-compositor`:
wlroots + SceneFX) instead of X11 and picom. Lumen has moved to it (`update/migrations/0005-wayland-session.sh`).
- Done in LiquidDesktop: **1** (autostart: Lumen's live ISO now opens the installer from `~/.config/autostart`),
  **7** (Settings › Developer › Rendering), and the picom parts of **6** and **8** (the session script sets up NVIDIA
  and software rendering for the compositor itself; Lumen no longer passes `LIQUID_PICOM_ARGS`).
- Done in commit `26ea21d`: **2** (blur for other apps, through their desktop entry; the installer is blurred).
- Still open, in Wayland terms: **15** (rotation through the compositor instead of xrandr).
- New: **17** (boot screen hand-over), **18** (Software Update through `lumen-update`), **19** (Time Machine and
  system snapshots).
- Done in commit `08019d9`: the PKGBUILD builds again (`-Dwrap_mode` was passed twice), and item **16** below. The
  installer's keyboard test uses `liquid-desktop-keymap`.

## 1. Run XDG autostart entries at login (important)

LiquidDesktop doesn't start anything from `/etc/xdg/autostart/*.desktop` or `~/.config/autostart/*.desktop`.
For now, the Lumen live ISO opens the installer with a wrapper session script (`/usr/local/bin/lumen-live-session`).
It waits for the window manager, starts `lumen-installer`, then execs `liquid-desktop-session`. Installed systems
also miss what packages expect to autostart: `xdg-user-dirs-update`, polkit agents, nm-applet, Flatpak apps that set
"run at login", and so on.

**Ask:** after the session's window manager is up, launch the autostart entries following the XDG Autostart spec:

- user entries override system ones with the same file name
- skip entries with `Hidden=true`
- respect `OnlyShowIn` / `NotShowIn` against `LiquidDesktop`
- respect `TryExec`

## 2. A way for other apps to get the compositor's blur (done in `26ea21d`)

**Done:** LiquidDesktop reads `X-LiquidDesktop-Blur` / `X-LiquidDesktop-CornerRadius` from an app's desktop entry and
sets `LIQUID_WINDOW_BLUR`. Checked in Lumen's live ISO: Install Lumen opens with `--blur` and the desktop behind it
is blurred. The original request follows.

The compositor blurs behind a window only when `main/session/wm.js` › `setFx()` sends `winfx … 1`, and it does that
only for LiquidDesktop's own windows (`w.kind === 'app'`). Install Lumen and Software Update are separate Electron
apps built from LiquidDesktop's design files: frameless, see-through windows (`transparent: true`) with their own
22px rounded corners, native Wayland clients with app_id `lumen-installer` / `lumen-updater`. They're classed as
`kind: 'csd'`, so they get no blur (and no corners or shadow): the installer looks like a flat, nearly opaque sheet.
Under X11, picom blurred them. Their glass is ready: with `--blur` they use LiquidDesktop's normal `0.72`
translucency.

**Ask:**

1. **An opt-in in the app's desktop entry.** When a window's app_id (Wayland) or WM_CLASS (Xwayland) matches a
   `.desktop` file (its file name without `.desktop`, or its `StartupWMClass`; `main/core/system.js` already reads
   these), and that entry has `X-LiquidDesktop-Blur=true`, `setFx()` gives the window the same blur as
   LiquidDesktop's own windows. `X-LiquidDesktop-CornerRadius=N` (optional; default `RADIUS`) is the radius of the
   corners the app draws itself, so the blur (and the shadow) follow them: for such a window send
   `winfx id 1 N 1`, also when it's `kind: 'csd'` (the app draws no shadow of its own). Full screen: no radius or
   shadow, as now. Software rendering (`no_blur`): no blur, as now.
2. **Tell apps blur is on.** Export `LIQUID_WINDOW_BLUR=1` to everything the session starts when the compositor
   blurs (not in software rendering), so an app picks its translucency to match: see-through only when it'll
   really be blurred. Leave it unset (or `0`) without blur.

Lumen has done its part: both desktop files have `StartupWMClass`, `X-LiquidDesktop-Blur=true` and
`X-LiquidDesktop-CornerRadius=22`, and both launchers pass `--blur` when `LIQUID_WINDOW_BLUR=1`. Nothing changes until
LiquidDesktop supports it. Check: open Install Lumen over a busy wallpaper; the desktop behind it should be blurred,
with the blur's corners matching the window's.

## 3. Create the greeter's data folder when the package is installed (minor)

The package ships `liquid-desktop-greeter.tmpfiles.conf`, but the `greeter` user and video-group membership only get
set up when someone presses *Use LiquidDesktop's login screen* in Settings (`useWebGreeter`). The Lumen installer and
the live ISO repeat those steps themselves.

**Ask:** a `.install` file or a `sysusers.d` snippet in the PKGBUILD would make the package self-contained:

```
u greeter - "greetd greeter user" - /usr/bin/nologin
m greeter video
```

## 4. Optional: a Lumen-aware About pane

About and Settings › General show `/etc/os-release`. Lumen sets `NAME="Lumen"`, `ID=lumen`, `ID_LIKE=arch`
and `LOGO=lumen` (icon at `/usr/share/pixmaps/lumen.svg`).

**Ask:** if the About window shows the distro logo from `LOGO=`, Lumen's logo will appear there too.
Also check that the App Store and the updater treat `ID_LIKE=arch` as Arch. They already do, since `install.sh`
checks `$ID $ID_LIKE`.

## 5. Software cursor for the login screen (bug: upside-down cursor)

In a VM (QEMU virtio-gpu) LiquidDesktop's login screen shows the mouse cursor upside down. Some real GPUs do it too.
The greeter is the only Wayland part of LiquidDesktop, and cage (wlroots) uses the GPU's hardware cursor plane there.
That plane draws the cursor flipped on these GPUs. Lumen now starts cage with `WLR_NO_HARDWARE_CURSORS=1`: the
compositor draws the cursor itself, which is harmless on all hardware and costs nothing for a login screen.

**Ask:** make the same change in `packaging/greetd-config.toml`.
Otherwise *Settings › Lock Screen › Login Screen* (`main/sddm.js`, `useWebGreeter`) rewrites `/etc/greetd/config.toml` without the fix:

```toml
command = "env WLR_NO_HARDWARE_CURSORS=1 cage -s -d -- /usr/bin/liquid-desktop-greeter"
```

`webGreeterActive()` still detects it, because it only looks for `liquid-desktop-greeter` in the file.

## 6. Software rendering: a supported mode, with no black, flashing or empty windows

On computers without a working GPU driver (old NVIDIA cards on nouveau, the "safe graphics" boot entry, VMs without 3D),
Lumen starts the session with `LIBGL_ALWAYS_SOFTWARE=1`, `LIQUID_PICOM_ARGS="--backend xrender"` and
`LIQUID_SOFTWARE_RENDERING=1`. On a 16:10 NVIDIA laptop this showed:

- parts of the screen flashing
- LiquidDesktop's own start-up screen (inside the session, not Plymouth) appearing, disappearing, then coming back
  and staying until shutdown
- windows that are only a blurred pane with no content

**Ask:** see the prompt in Lumen's chat log / below. In short: honour `LIQUID_SOFTWARE_RENDERING=1`
(`app.disableHardwareAcceleration()`, a picom config without GLX-only features), make the start-up screen impossible
to re-show after a renderer reload or GPU-process crash, and check layouts at 16:10.

## 7. A Hardware / Software rendering switch in Settings › Developer

Lumen decides at every start-up (`lumen-graphics`, writing `/etc/environment`): software rendering
(`LIBGL_ALWAYS_SOFTWARE=1`, `LIQUID_SOFTWARE_RENDERING=1`, `LIQUID_PICOM_ARGS="--backend xrender"`) only while no real
GPU driver drives the screen. People still need a way to override it from the desktop.

**Ask:** under the Developer settings, a "Rendering: Automatic / Hardware / Software" choice, saved per user and
applied at the next login by `liquid-desktop-session`:
- Hardware: unset `LIBGL_ALWAYS_SOFTWARE`, `GALLIUM_DRIVER`, `LIQUID_SOFTWARE_RENDERING`, and drop `--backend xrender`
  from `LIQUID_PICOM_ARGS`, even when the system set them.
- Software: set them (and `app.disableHardwareAcceleration()`, see item 6).
- Automatic: leave whatever the system set.
Show the current renderer next to it (e.g. from `glxinfo -B`: "NVIDIA GeForce RTX 4070" vs "llvmpipe"), and on
Lumen, mention `sudo lumen-graphics auto|hardware|software` for the system-wide setting.

## 8. NVIDIA's driver: black windows and background, a slow first 20 seconds

On an NVIDIA laptop with NVIDIA's own driver (hardware rendering), the menu bar and dock drew and worked, but the
wallpaper was black, no app windows appeared, and the first ~20 seconds were very slow. Lumen now passes
`LIQUID_PICOM_ARGS="--xrender-sync-fence"` when NVIDIA drives the screen (picom needs it there).

**Ask:** make `session/picom.conf` NVIDIA-safe by itself (`xrender-sync-fence = true` when the GLX vendor is NVIDIA;
check `use-damage`, `glx-no-stencil` and vsync). Make sure the Settings › Developer *Hardware* switch also removes
`--backend xrender` and the software variables Lumen may have set. Find out what the slow start is: the Electron GPU
process, NVIDIA's shader cache (`__GL_SHADER_DISK_CACHE`), or windows being created before the compositor is ready.

## 9. "Use the dedicated graphics card" for apps (NVIDIA PRIME)

On hybrid laptops the Lumen installer can install `nvidia-prime` (`prime-run`). Apps run on the built-in graphics
unless started with `prime-run`.

**Ask:** in the launcher / Dock, a right-click *Open with Dedicated Graphics* when `prime-run` exists (run the app with
`__NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia __VK_LAYER_NV_optimus=NVIDIA_only`, which is all
`prime-run` sets). Also honour `PrefersNonDefaultGPU=true` in .desktop files the same way (part of the Desktop Entry spec).

## 10. Publish light / dark Appearance for other apps

Lumen's Software Update (and later the installer) should look like the desktop, but LD keeps Appearance only in its
localStorage (`liquid.settings.v1` → `"theme"`). Software Update currently digs the value out of LD's LevelDB files,
which works but is fragile.

**Ask:** whenever the effective theme or the setting changes, write the *setting* (`light`, `dark` or `auto`) to
`~/.config/LiquidDesktop/appearance` (one word, newline). Software Update reads that file first. Ideally also tell
other apps the standard way: set `org.gnome.desktop.interface color-scheme` (`prefer-dark` / `default`) and/or
answer the `org.freedesktop.appearance color-scheme` setting through xdg-desktop-portal, so Electron, GTK 4 and Qt
apps follow without anything Lumen-specific.

## 11. Coming back from sleep (lid close) on NVIDIA

On an NVIDIA hybrid laptop (Legion 16IRX8H), opening the lid after sleep gave a black screen with the fans at full
speed. Lumen now sets NVIDIA's S0ix power management for s2idle sleep (`/etc/modprobe.d/lumen-nvidia-sleep.conf`), which
is probably the real cause. If the system resumes but the *desktop* stays black, that part is LD's.

**Ask:** listen for resume (logind's `PrepareForSleep(false)` on D-Bus, or Electron's `powerMonitor` `resume`) and then
redraw: restart picom if it died or stopped drawing, and repaint the shell windows. Lock the screen *before* sleep
(`PrepareForSleep(true)`, with a logind delay inhibitor) rather than after resume, so the desktop isn't seen unlocked.

## 12. Hibernate, and sleep-then-hibernate

Lumen can now hibernate (`lumen-hibernation`: a swap file plus `resume=` on the kernel command line). On laptops,
logind closes the lid with `suspend-then-hibernate` (`/etc/systemd/logind.conf.d/lumen-hibernate.conf`), so sleep
turns into hibernation after 2 hours. That only applies while LD leaves the lid to logind (lid choice "sleep" in
`main/idle.js`).

**Ask:**
- In the  menu / power options, show **Hibernate** when logind's `CanHibernate()` returns `yes`.
- When LD sends the computer to sleep itself (the menu, the lid choices it handles, idle), call
  `SuspendThenHibernate()` instead of `Suspend()` when `CanSuspendThenHibernate()` is `yes`.
- A Settings › Battery switch that runs `pkexec lumen-hibernation enable|disable` (or the sudo prompt the updater uses),
  shown when `lumen-hibernation` exists. `lumen-hibernation status` exits with 0 when it's on.

## 13. Battery charge limit in Settings › Battery

`lumen-battery limit <50-100>` / `off` / `status` stops charging at a level (exact thresholds through
`charge_control_end_threshold`, or Lenovo's fixed ~80% Long Life / conservation mode). It's stored in
`/etc/lumen/battery.conf` (`CHARGE_LIMIT=`) and applied at start-up and after sleep.

**Ask:** an "Optimised charging: stop at [80%]" control in Settings › Battery when the laptop supports it. Supported means
some `/sys/class/power_supply/BAT*/charge_control_end_threshold`, a `charge_types` listing `Long_Life`, or
`/sys/bus/platform/drivers/ideapad_acpi/*/conservation_mode`. For a fixed-level laptop, show an on/off switch instead
of a slider. The control runs `lumen-battery limit N` / `off` as root.

## 14. Snapshots: a "Restore" view

On Btrfs, Lumen snapshots the system before every package change and every update (`lumen-snapshots`, snapper).

**Ask:** a Settings › General › **Restore** pane (or a Time Machine-style app). It would list
`snapper -c root list` (allowed for the wheel group without root), offer *Restore this snapshot…*
(`lumen-snapshots rollback <n>`, then a restart prompt) and *Delete old systems* (`lumen-snapshots cleanup`).
When the session runs from a snapshot (`findmnt -no FSTYPE /` is `overlay`), show a banner: "You're using a snapshot
from <date>. Changes aren't kept. [Restore it] [Restart]".

## 15. Thunderbolt and screen rotation

Lumen now ships `bolt` (Thunderbolt device authorization) and `iio-sensor-proxy` (accelerometer and ambient light,
over D-Bus `net.hadess.SensorProxy`).

**Ask:**
- When `boltctl` reports a new device that needs authorizing, show a notification ("Allow this Thunderbolt
  dock?" → `boltctl enroll --policy auto <uuid>`).
- On 2-in-1s, rotate the screen with the accelerometer (xrandr in the X11 session, behind a Displays setting).
  Optionally, adjust brightness from the light sensor.

## 16. Keyboard layout in the Wayland session (done in `08019d9`)

`compositor/input.c` builds its keymap from `XKB_DEFAULT_LAYOUT` / `_VARIANT` / `_OPTIONS`, and its comment says the
session script sets them from your choice, but `session/liquid-desktop-session` doesn't. Lumen's installer now writes
`XKB_DEFAULT_LAYOUT` (and `_VARIANT`) to `/etc/environment`, so installed systems get the layout picked during install.
The installer's "type here to test your keyboard" can't switch the live session's layout any more: `setxkbmap` only
changes Xwayland's, and the installer is a Wayland window.

**Ask:**
- set `XKB_DEFAULT_*` in the session script from Settings › Keyboard (falling back to `localectl`'s X11 layout,
  `/etc/X11/xorg.conf.d/00-keyboard.conf`, when the user hasn't chosen one)
- a compositor command to change the keymap while running (e.g. `keymap LAYOUT VARIANT OPTIONS` on the IPC socket,
  and a small CLI such as `liquid-desktop-keymap`), so Settings and Lumen's installer can switch it without logging out

## 17. The login screen and the boot screen: one compositor, no flash

Lumen's boot screen (Plymouth) now shows the login screen's wallpaper ("Alpine Lake", `peaks`, the **night** version,
rendered by `renderer/js/wallpaper/wallpapers.js` itself: `tools/make-branding.sh`) with the Lumen logo. greetd
runs `plymouth deactivate` just before the greeter: Plymouth lets go of the screen and leaves its picture up. Lumen
no longer quits Plymouth before greetd (`/etc/systemd/system/greetd.service`, docs/boot.md in Lumen). What's left is
on the LiquidDesktop side:

**Ask 1: end Plymouth from the greeter, once it has drawn.** When `$LIQUID_PLYMOUTH=1` (Lumen sets it in
`/etc/greetd/config.toml`, for the greeter and for auto-login), after the first frame with the wallpaper is on
screen (the greeter window's `ready-to-show`, plus a `requestAnimationFrame`), run:

    plymouth quit --retain-splash

(ignore errors: Plymouth may not be running.) Do the same in the session (auto-login skips the greeter) once the
desktop's first frame is up. Lumen's `lumen-plymouth-handover.service` ends Plymouth anyway 4 s after the greeter's
processes appear, at most 20 s after greetd starts, for LiquidDesktop versions without this.

**Ask 2: `liquid-desktop-greeter --compositor`**, a greeter mode of `liquid-compositor` that replaces cage, so the
login screen, the desktop and the hand-over use one compositor and one cursor theme. In that mode:
- take over the display mode the screen already has (Plymouth's is the firmware's native mode), without a modeset
  when it's the same;
- commit no frame before the greeter's first buffer: no black frame between Plymouth's picture and the login screen.
  Cage clears the screen to black, with its cursor, while Electron starts. That's the last visible flash: about
  0.5 s in a VM since the libseat fix below, 2 s before it.
- don't show the window before the wallpaper is in it: today one frame of the page's plain background colour
  (dark blue) comes between cage's black and the wallpaper. Showing the window on `ready-to-show` after the
  wallpaper canvas has drawn, or a `backgroundColor` close to the picture's, would hide it.

(Lumen now starts the greeter with `LIBSEAT_BACKEND=logind`: cage was trying seatd first and writing "Could not
connect to socket /run/seatd.sock" onto the screen. If `--compositor` uses libseat, it gets the same.)

**Done on Lumen's side:** `/etc/greetd/config.toml` now runs
`env LIQUID_PLYMOUTH=1 LIBSEAT_BACKEND=logind WLR_NO_HARDWARE_CURSORS=1 XCURSOR_THEME=macOS-Tahoe XCURSOR_SIZE=48 /usr/bin/liquid-desktop-greeter --compositor`
(live ISO, installer, and update step 0011 for installs whose line is still the installer's). `plymouth deactivate`
still runs just before it. The greeter is expected to fall back to cage by itself when `liquid-compositor` isn't
there.

**Ask 3 (small): start from the boot screen's picture.** When `$LIQUID_PLYMOUTH=1` and it's daytime (`night()`
false), draw the night `peaks` picture first and cross-fade to the day one over about 1 s, so the wallpaper doesn't
jump from night to day as the login screen appears.

## 18. Software Update: everything in one place (`lumen-update`)

On Lumen (`ID=lumen` in `/etc/os-release` and `lumen-update` on `PATH`), Settings › General › Software Update
(`sys:updateCheck` in `main/core/system.js`) should show every update from Lumen's back end, instead of only
LiquidDesktop's GitHub commits. Full contract: Lumen's `docs/updates.md`.

- **Check:** `lumen-update check --json`, without root. It's cached and fast: one line of JSON, exit 0. A "Check
  now" button adds `--refresh` (3–30 s).

      {"checked": "2026-12-29T09:12:44+01:00",
       "updates": [{"id": "system:mesa", "name": "mesa", "kind": "system", "from": "1:25.3.1-1", "to": "1:25.3.2-1",
                    "size": 31457280, "security": false, "reboot": true}, …],
       "reboot_required": true, "notes_url": "https://github.com/arc360alt/Lumen/compare/…", "errors": []}

  - `kind` is `system` | `desktop` | `flatpak` | `firmware`: one section each. `desktop` is the
    `liquid-desktop-git` package.
  - `size` is in bytes or null.
  - `errors`: `[{source, message}]` for parts that couldn't be checked. Show them small.
  - Ignore fields you don't know.
- **Install:** `lumen-update apply --json-progress`, or `--ids id1,id2,…` for a selection. Run it as the user. It
  asks for the password itself through polkit (`pkexec`, action `org.lumen.update.apply`), so LiquidDesktop's
  polkit agent (`main/session/polkit.js`) must be running. Don't use sudo.
  - Choosing any `system`/`desktop` id installs all of them (Arch doesn't support partial upgrades). Show those two
    sections as one choice. Flatpak apps and firmware can be chosen one by one.
  - Standard output, one JSON object per line: `{"phase": "snapshot"|"download"|"install"|"firmware"|"cleanup"|"error",
    "percent": 0-100, "message": "…"}`.
  - `percent` is for the whole update and never goes down: one progress bar. Show `message` under it.
  - The last line is always `{"phase": "done", "ok": bool, "snapshot": N|null, "reboot_required": bool}`.
  - When `ok` is false, show the `error` line's message and, if `snapshot` isn't null, offer
    `lumen-snapshots rollback N`.
  - When `reboot_required` is true, offer **Restart** (`systemctl reboot`).
  - Don't offer to cancel during `install` (stopping pacman mid-way is what the resume service is for).

## 19. Time Machine: system snapshots from `lumen-snapshots`, the snapshot banner, the recovery notice

Today `main/apps/backups.js` reads `snapper -c root --jsonout list` itself, and restores with
`sudo lumen-snapshots rollback N`. Both keep working. Full contract: Lumen's `docs/snapshots.md`.

- **List:** when `lumen-snapshots list --json` works (exit 0, `available: true`), use it instead. It needs no root
  and gives snapper's fields plus:
  - `kind`: `update` | `install` | `remove` | `rollback` | `installed` | `manual`. Show an icon per kind, and treat
    unknown kinds as `manual`.
  - `booted`, `important`, and `size` (bytes or null).

  Descriptions are written to be shown as they are ("Before updating 143 packages", "Before installing steam").
  Pre/post pairs share a description, with "Before"/"After". Showing only `type != "post"` is fine.
- **Restore:** `lumen-snapshots rollback N`, as the user. polkit (`org.lumen.snapshots.manage`) asks for the
  password, so sudo isn't needed. On failure it exits non-zero and its last lines (stderr) say why.
- **Status:** `lumen-snapshots status --json` →
  `{"available", "live", "booted_snapshot": N|null, "default": N, "pending_rollback", "recovered_from_update",
  "boot_attempts_left": N|null}`. After a restore, while `pending_rollback` is true, show "Restart to use the
  restored system" with Restart.
- **Banner:** when `/run/lumen/snapshot-boot` exists (it holds the snapshot's number), show at the top of the
  desktop: "You're using the system from <date of that snapshot>. Restore it to keep it, or restart to go back."
  - **Restore** runs `lumen-snapshots rollback <N>`, then offers Restart.
  - **Restart** runs `lumen-snapshots boot-normal` (polkit) only when `/run/lumen/recovered-from-update` exists
    (otherwise the computer would start the recovery again), then `systemctl reboot`.

  This replaces item 14's `findmnt … overlay` check. The live ISO is an overlay too, and that file is only there
  for snapshots.
- **After an automatic recovery** (`/run/lumen/recovered-from-update` exists): a notification once per start-up,
  "Lumen went back to before the update because it didn't start", with the banner above.
