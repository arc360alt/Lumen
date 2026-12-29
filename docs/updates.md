# Updates: `lumen-update`

One command for every update a Lumen computer gets. LiquidDesktop's Settings › General › Software Update calls it
when `/etc/os-release` says `ID=lumen`:

| kind       | what                                                        | how it's installed            |
|------------|-------------------------------------------------------------|-------------------------------|
| `system`   | Arch packages, and Lumen's own system files (`lumen:system-files`) | `pacman -Syu`, the git-based file update |
| `desktop`  | the LiquidDesktop package (`liquid-desktop-git`)            | `pacman -Syu`, with the rest  |
| `flatpak`  | system-wide Flatpak apps and runtimes                       | `flatpak update --system`     |
| `firmware` | device firmware from the LVFS                               | `fwupdmgr update <device>`    |

AUR packages (`lpkg`) aren't in the list: they're built as you, not as root. `lpkg update` updates them.

Script: `updater/backend/lumen-update`, installed at `/usr/lib/lumen-update/backend/lumen-update` and linked to
`/usr/bin/lumen-update`. The Lumen Updater app still uses its older interface (`check` without `--json`, and
`apply` without `--ids` or `--json-progress`), which is unchanged.

## The interface (a contract)

LiquidDesktop parses this output, so it only changes in ways that keep old readers working: new fields may be
added, but no field is removed or renamed and none changes its meaning. Readers must ignore fields they don't know.

### `lumen-update check --json [--refresh]`

Needs no root. It prints one JSON object on one line and exits 0. If some source can't be reached, the object
still comes, with that part missing and noted in `errors`.

```json
{
  "checked": "2026-12-29T09:12:44+01:00",
  "updates": [
    {"id": "system:linux-lumen", "name": "linux-lumen", "kind": "system", "from": "7.3.10.arch1-1", "to": "7.3.11.arch1-2",
     "size": 152043520, "security": false, "reboot": true},
    {"id": "desktop:liquid-desktop-git", "name": "liquid-desktop-git", "kind": "desktop", "from": "r812.26ea21d-1",
     "to": "r820.4b1c0de-1", "size": 98213888, "security": false, "reboot": false},
    {"id": "flatpak:org.mozilla.firefox//stable", "name": "Firefox", "kind": "flatpak", "from": "133.0", "to": "134.0",
     "size": 85300000, "security": false, "reboot": false},
    {"id": "firmware:5e2c…", "name": "System Firmware", "kind": "firmware", "from": "0.1.24", "to": "0.1.25",
     "size": 32505856, "security": true, "reboot": true},
    {"id": "lumen:system-files", "name": "Lumen system files", "kind": "system", "from": "76e82c6", "to": "a1b2c3d",
     "size": null, "security": false, "reboot": false}
  ],
  "reboot_required": true,
  "notes_url": "https://github.com/arc360alt/Lumen/compare/76e82c6...a1b2c3d",
  "errors": [{"source": "flatpak", "message": "Couldn't look for app updates (no internet?)."}]
}
```

| field | type | meaning |
|---|---|---|
| `checked` | ISO 8601 string | when this list was made (it can come from the cache) |
| `updates[].id` | string | pass it to `apply --ids`. It's `<kind>:<name>`, except for `lumen:system-files` and Flatpak's `flatpak:<app>//<branch>` |
| `updates[].name` | string | what to show (a Flatpak app's own name) |
| `updates[].kind` | `"system"` \| `"desktop"` \| `"flatpak"` \| `"firmware"` | the section to show it in |
| `updates[].from`, `.to` | string \| null | installed version and new version |
| `updates[].size` | integer bytes \| null | the download size; null when unknown |
| `updates[].security` | bool | it fixes a published security issue (Arch's security tracker, the LVFS) |
| `updates[].reboot` | bool | *(extra)* this update needs a restart |
| `reboot_required` | bool | installing these updates needs a restart, or the computer is still waiting for one from an earlier update |
| `notes_url` | string \| null | what changed in Lumen |
| `errors` | array | *(extra)* `{source: "system"\|"lumen"\|"flatpak"\|"firmware", message}` for the sources that couldn't be checked |

The answer is fast when it's cached. `lumen-update-refresh.timer` refreshes the cache about every 6 hours, on mains
power only and never over a metered connection, into `/var/cache/lumen-update/updates.json`. A cached answer is used
while it's younger than 6½ hours and nothing has been installed since. Otherwise, and with `--refresh`, `check` looks
again (about 3–30 s). A "Check now" button should pass `--refresh`.

### `lumen-update apply [--ids a,b,…] --json-progress`

- Without `--ids`, it installs everything `check` lists.
- Run as yourself, it asks for an administrator's password through polkit (action `org.lumen.update.apply`:
  `pkexec`, `auth_admin_keep`). The LiquidDesktop session's polkit agent shows that dialog.
- Arch updates its packages together. Choosing any `system` or `desktop` package therefore installs all of them,
  and the progress says so. Flatpak apps and firmware can be chosen one by one.

It writes one JSON object per line on standard output:

```json
{"phase": "snapshot", "percent": 3, "message": "Taking a snapshot of the system…"}
{"phase": "download", "percent": 22, "message": "Downloading… (61 of 143)"}
{"phase": "install", "percent": 55, "message": "upgrading mesa..."}
{"phase": "firmware", "percent": 85, "message": "Updating firmware…"}
{"phase": "cleanup", "percent": 95, "message": "Cleaning up…"}
{"phase": "done", "ok": true, "snapshot": 42, "reboot_required": true}
```

- `phase` is one of `snapshot`, `download`, `install`, `firmware`, `cleanup`, `done` or `error`. Phases with
  nothing to do are skipped.
- `percent` (0–100) is for the whole update and never goes down: the same progress bar can be used from start to
  finish. Lines whose `message` is a raw line from pacman or flatpak keep the last `percent`.
- `error` lines describe what went wrong, readably. One error line comes just before a failing `done`. Other error
  lines, about something skipped, may come earlier.
- The **last line is always** `{"phase": "done", "ok": bool, "snapshot": N|null, "reboot_required": bool}`.
  `snapshot` is the snapshot of the system from before the update (`lumen-snapshots rollback N` restores it). It's
  null when the system has no snapshots (not Btrfs). Offer Restart when `reboot_required` is true.
- Exit status: 0 when `ok` is true, 1 when it isn't.

What it does, in order:

1. **snapshot:** if the system has snapshots, it takes a pre-update snapshot, "Before updating 143 packages"
   (`lumen=update`, important). If the snapshot can't be taken, nothing is changed and the update stops. It then
   counts the next start-ups (`lumen-snapshots arm`, see [snapshots.md](snapshots.md)).
2. **download:** `pacman -Sy`, then every package is downloaded before anything is installed.
3. **install:** `pacman -Su`, then Lumen's system files and one-time steps, then the chosen Flatpak apps.
4. **firmware:** `fwupdmgr update <device>`. This is skipped, with a message, while a battery is below 30%.
5. **cleanup:** the post-update snapshot, then old package downloads (`paccache -rk2`) and the caches.

**One at a time:** a second `apply` while one is running stops with `{"phase":"error",…,"message":"Another update is running…"}`
(the lock is `/run/lumen-update/lock`, shared with the Lumen Updater app and `resume`).

**A power cut in the middle of an update:**
- `/var/lib/lumen-update/in-progress` exists from the snapshot until the clean-up.
- At the next start-up, `lumen-update-resume.service` runs `lumen-update resume` before the login screen. It
  finishes the pacman transaction from the packages already downloaded, rebuilds the start-up image and the menu,
  and takes the post-update snapshot.
- If the system can't even get that far, the start-up counter takes over: after three failed start-ups, GRUB starts
  "Lumen — before the last update" ([snapshots.md](snapshots.md)).

### `lumen-update` (in a terminal)

The same, readably: what's new, grouped by kind, then "Install the 12 update(s)? [Y/n]". It then installs them with
the same steps, showing `==>` progress lines.

## Files

| | |
|---|---|
| `/var/cache/lumen-update/updates.json` | the cached list (root's; readable by everyone) |
| `~/.cache/lumen-update/updates.json` | the cached list, when you checked as yourself |
| `/var/cache/lumen-update/pacman-db`, `~/.cache/lumen-update/pacman-db` | a private copy of the package lists for checking (the system's own lists only change when updating, so a check never leaves a half-updated system) |
| `/var/lib/lumen-update/in-progress` | an update is running (or a power cut stopped one) |
| `/run/lumen-update/reboot-required` | an installed update needs a restart |
| `/usr/share/polkit-1/actions/org.lumen.update.policy` | who may install updates |
| `lumen-update-refresh.{timer,service}`, `lumen-update-resume.service` | the background check, finishing an interrupted update |

Testing: [testing.md](testing.md).
