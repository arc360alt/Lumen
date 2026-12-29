# System snapshots and "restore to before the update"

On Btrfs, Lumen keeps snapshots of the system (snapper) and can start or restore any of them. Other file systems
(ext4, XFS) have no snapshots, and everything else works as before. The script is
`iso/airootfs/usr/bin/lumen-snapshots`. LiquidDesktop's Time Machine shows the snapshots.

## Subvolume layout

New installs (installer `backend/lumen-install`):

| subvolume          | mounted at          | in system snapshots | why |
|--------------------|---------------------|:---:|-----|
| `@`                | `/`                 | yes | the system: what a snapshot is of, and what rolling back replaces |
| `@home`            | `/home`             | no  | your files: never rolled back (Time Machine backs them up on its own) |
| `@log`             | `/var/log`          | no  | logs are kept across rollbacks, including the ones that explain what went wrong |
| `@cache`           | `/var/cache`        | no  | downloads (pacman's packages, Software Update's cache): no use in snapshots |
| `@tmp`             | `/var/tmp`          | no  | temporary files |
| `@var_lib_flatpak` | `/var/lib/flatpak`  | no  | Flatpak apps (see below) |
| `@swap`            | `/swap`             | no  | the hibernation swap file (a swap file can't be in a snapshotted subvolume) |
| `@snapshots`       | `/.snapshots`       | —   | the snapshots, outside `@`, so rolling back never loses them |

`/tmp` is a tmpfs. With UEFI and no encryption, the EFI partition is mounted at `/efi`, so `/boot` (the kernel and
the start-up image) is part of `@`. Every snapshot then has the kernel that goes with it. With encryption the EFI
partition is `/boot`, and with BIOS a `/boot` partition is. Then the kernels snapshots need are kept separately
(see "Start-up menu").

**Flatpaks don't roll back.** We chose this for three reasons:
- Flatpak apps don't depend on the system's packages, so going back to before a system update doesn't need older
  apps.
- Undoing a system update shouldn't uninstall an app installed afterwards.
- Old runtimes kept alive by snapshots would take gigabytes. A bad app update is undone with Flatpak's own
  versions (`flatpak update --commit=…`).

Computers installed before this layout keep theirs: `@`, `@home`, `@log`, `@pkg` (at `/var/cache/pacman/pkg`),
`@snapshots` and, with hibernation, `@swap`. Snapshots, the menu and rollback work the same on both layouts.
Moving existing data into new subvolumes isn't done automatically: it would mean moving data on a running system.

## snapper

`lumen-snapshots setup` sets these, and runs from the installer and update step `0010`:

- configuration `root`, number cleanup only (no hourly timeline);
- `NUMBER_LIMIT=5`, `NUMBER_LIMIT_IMPORTANT=10`: about 10 important snapshots (updates, kernel and driver changes,
  restores, by hand) and 5 others (installing or removing an app) are kept, in before/after pairs;
- `ALLOW_GROUPS=wheel`, so `snapper -c root list` works without root.

**Descriptions** are written to be read as they are, because LiquidDesktop shows them:

| when | pre / post description | userdata |
|---|---|---|
| `lumen-update apply` | "Before updating 143 packages" (or "… 143 packages and 3 apps", "… Lumen", "… firmware") / "After …" | `lumen=update`, `important=yes` |
| `pacman -Syu`, `lpkg update` | "Before updating 143 packages" | `lumen=update`, `important=yes` |
| `pacman -S steam`, `lpkg install`, AUR builds | "Before installing steam" ("…steam and discord", "…a, b and 3 more") | `lumen=install` (important when it's a kernel, a driver, systemd, glibc, mesa, grub) |
| `pacman -R` | "Before removing steam" | `lumen=remove` |
| `lumen-snapshots rollback N` | "Before restoring the system from snapshot N" (single) | `lumen=rollback`, `important=yes` |
| installer | "Lumen installed" (single) | `lumen=installed`, `important=yes` |
| `lumen-snapshots create "…"` | as given (single) | `lumen=manual`, `important=yes` |

The pacman hooks (`/etc/pacman.d/hooks/00-lumen-snapshot-pre.hook`, `zz-lumen-snapshot-post.hook`) cover lpkg too,
because lpkg runs pacman. `lumen-update apply` takes one pair for the whole update
(`LUMEN_SNAPSHOT_SKIP=1` turns the hooks off for its own pacman runs). snap-pac and grub-btrfs aren't used any more.
Update step 0010 removes them, and if they're still installed, Lumen's hooks leave the work to snap-pac.

## `lumen-snapshots` (a contract for LiquidDesktop)

Commands that change something need root. Run as yourself, they ask for an administrator's password through
polkit (`pkexec`, action `org.lumen.snapshots.manage`). `sudo lumen-snapshots …` works too.

### `lumen-snapshots list --json`

Needs no root (wheel). It prints one line:

```json
{"available": true, "snapshots": [
  {"number": 41, "type": "pre", "pre-number": null, "date": "2026-12-29 09:14:02", "user": "root", "cleanup": "number",
   "description": "Before updating 143 packages", "userdata": {"important": "yes", "lumen": "update"}, "used-space": 0,
   "kind": "update", "booted": false, "important": true, "size": null},
  {"number": 42, "type": "post", "pre-number": 41, "date": "2026-12-29 09:21:40", "…": "…", "kind": "update", "…": "…"}
]}
```

- Every snapshot except 0 (the running system), oldest first. Each has every field `snapper --jsonout list` gives.
- `kind`: `update` | `install` | `remove` | `rollback` | `installed` | `manual`. This is the `lumen=` userdata, or a
  guess from the description for snapshots older than this (snap-pac's "pacman -Syu", "Before Lumen update …").
  Show unknown kinds like `manual`.
- `booted`: this start-up runs from that snapshot.
- `important`: kept longer.
- `size`: bytes only that snapshot holds, when Btrfs quotas are on; otherwise null.
- `{"available": false, "snapshots": []}` when the system has no snapshots.

### `lumen-snapshots status --json`

```json
{"available": true, "live": false, "booted_snapshot": null, "default": 0, "pending_rollback": false,
 "recovered_from_update": false, "boot_attempts_left": null}
```

| field | meaning |
|---|---|
| `booted_snapshot` | the snapshot this start-up runs from (started from the menu, or by the automatic recovery), or null |
| `default` | what the next normal start-up uses: 0 = the system as it is, N = snapshot N (restored, waiting for a restart) |
| `pending_rollback` | a rollback is done and waits for a restart |
| `recovered_from_update` | this start-up is the automatic recovery (three failed start-ups after an update) |
| `boot_attempts_left` | while start-ups after an update are being counted: 3…0, otherwise null |
| `live` | the live ISO (nothing can be restored) |

Without `--json`, the exit code is 0 when snapshots are set up and the output is a sentence.

### `lumen-snapshots rollback N`

1. It takes a snapshot of the system as it is now, "Before restoring the system from snapshot N", so the restore can
   be undone the same way. If it can't take that snapshot, it stops without changing anything. When started from a
   snapshot, the system on disk is kept as it is (as below).
2. It renames `@` to `@before-rollback-<time>` and makes a writable copy of snapshot N the new `@`. Lumen starts `@`
   by name (`rootflags=subvol=@`), so no default-subvolume change is needed.
3. When `/boot` isn't part of `@`, it puts the snapshot's kernel and start-up image there, from the kept copy or
   rebuilt.
4. It rewrites the start-up menu as the restored system would, and stops any start-up counting.
5. It writes `/run/lumen/pending-rollback` (the number) and prints what it did and that a restart is needed.

On failure it exits non-zero, and the last lines (standard error) say why in a sentence. `lumen-snapshots cleanup`
deletes the `@before-rollback-*` copies later.

### Other commands

`create [--kind K] [--important] [--pre | --post N] "<description>"` (prints the number), `cleanup`, `setup`,
`boot-entries`, `boot-normal`. Called by units and `lumen-update`: `arm [N]`, `boot-check`, `boot-ok`, `boot-state`,
`pacman-pre`, `pacman-post`, `grub-script`.

## Start-up menu

GRUB is Lumen's boot loader. `/etc/grub.d/11_lumen_snapshots` includes `/boot/grub/lumen-snapshots.cfg`, which
`lumen-snapshots boot-entries` writes at every start-up and whenever `/.snapshots` changes
(`lumen-snapshots-menu.path`). It holds:

- **Lumen — before the last update (date):** the newest `update` snapshot that can still start (`--id lumen-before-update`);
- **Lumen snapshots ›** the newest five (single and pre snapshots), each "date — description".

Both come right under the normal entry. When Lumen is the only system the menu is hidden: Esc, while the firmware's
logo shows, brings it up (docs/boot.md).

Each one starts its snapshot read-only with a temporary writable layer on top (`systemd.volatile=overlay`; the
`lumen-snapshots` mkinitcpio hook adds what that needs to the start-up image). It's usable, but nothing done in it
is kept. The command line is the normal one (`/etc/default/grub`), plus `lumen.snapshot=N noresume`, without
`resume=`.

**Kernels:** an entry is only written when the snapshot's kernel and start-up image exist.
- When `/boot` is in `@`, they're inside the snapshot.
- Otherwise they're the ones in `/boot`, when the snapshot has the same kernel version. Failing that, they're the
  copies in `/boot/lumen-kernels/<version>/`. The pacman hook keeps such a copy just before a kernel update
  (unless `/boot` is too full), and `boot-entries` deletes copies no snapshot needs any more.

**While started from a snapshot:** `lumen-boot-state.service` writes the snapshot's number to
`/run/lumen/snapshot-boot`. After an automatic recovery it also writes `/run/lumen/recovered-from-update`.

## Automatic fallback (start-up counting)

GRUB can't write to Btrfs or to an encrypted disk, so the counter is a GRUB environment file on a partition GRUB
can write:
- `<EFI partition>/EFI/Lumen/lumen-boot.env`;
- with BIOS, `/boot/grub/lumen-boot.env` on the ext4 `/boot`;
- with neither (BIOS, Btrfs `/boot`), there's no counting, and the rest works.

`/etc/grub.d/01_lumen_bootcount` adds the GRUB side.

1. After it takes the update's snapshot, `lumen-update apply` runs `lumen-snapshots arm N`, which sets
   `lumen_tries=3`.
2. At every start-up, GRUB lowers it (3 → 2 → 1 → 0) and starts the system normally. From the second start-up on
   (the first one didn't make it), it shows the menu even when it's normally hidden.
3. `lumen-boot-check.service` (`RequiredBy=boot-complete.target`) waits for the login screen (greetd and the
   greeter's processes, or the desktop) and checks it's still running a minute into the start-up.
   `lumen-boot-ok.service` (`After=`/`Requires=boot-complete.target`) then clears the counter.
4. Once it reaches 0 without a good start-up, which is three failures (a hang, a crash loop, a power-off), GRUB
   starts **Lumen — before the last update** with `lumen.recovered=1`. That gives `/run/lumen/recovered-from-update`.
5. GRUB keeps choosing that entry until someone decides:
   - `lumen-snapshots rollback N` keeps the old system;
   - `lumen-snapshots boot-normal` tries the updated one again.

   Start-ups from a snapshot never clear the counter.

This is systemd-boot's boot counting (`+3` tries, `systemd-bless-boot`), done in GRUB: boot-complete.target is used
the same way.

Testing: [testing.md](testing.md).
