# Lumen

Lumen is Arch Linux with the [LiquidDesktop](https://github.com/arc360alt/LiquidDesktop) environment, Flatpak/Flathub
and LiquidDesktop's own login screen already set up. It also has its own installer, built the same way as LiquidDesktop's apps.

## Build the ISO

On an Arch Linux machine:

```sh
sudo pacman -S --needed archiso base-devel git nodejs npm curl rust
./build.sh                      # → out/lumen-YYYY.MM.DD-x86_64.iso
```

| | |
|---|---|
| `./build.sh` | Builds LiquidDesktop's package from the **newest commit on GitHub** (a clean checkout every time), builds the installer's, then runs `mkarchiso` (asks for sudo). |
| `./build.sh --packages-only` | Stops before `mkarchiso`, so it needs no sudo. Builds the packages, the local repo and the profile in `build/`. |
| `./build.sh --clean` | Deletes `build/` first. |
| `LIQUID_BRANCH=dev ./build.sh` | Builds from another LiquidDesktop branch (or set `LIQUID_REPO`). |
| `./build.sh --fast` | For testing: light squashfs compression (zstd 3 instead of 15). Much quicker to build; the ISO is a little bigger. |
| `./build.sh --rebuild-kernel` | Builds Lumen's kernel again even if nothing in [kernel/](kernel/) changed. |
| `LUMEN_KERNEL_GIT=URL LUMEN_KERNEL_REF=branch ./build.sh` | Builds the kernel from your own Linux tree (see [The kernel](#the-kernel--kernel)). |

### On another Linux distribution (Void, Debian, Fedora…)

`./build-docker.sh` runs `build.sh` in an Arch Linux container, with the same options (`--fast`, `--clean`,
`--packages-only`, `--rebuild-kernel`). A container shares your kernel, so the build runs at full native speed, with no VM. On Void:

```sh
sudo xbps-install -S docker && sudo ln -s /etc/sv/docker /var/service/
sudo usermod -aG docker "$USER"   # then log in again
./build-docker.sh --fast          # → out/lumen-YYYY.MM.DD-x86_64.iso
```

The first run builds the build environment (`lumen-builder` image). Docker volumes keep the pacman package cache
and the npm downloads between builds, so later builds only download what changed. The build environment is
rebuilt by itself once it's a week old (or with `--rebuild-image`). `./build-docker.sh --shell` opens a shell in it.
To free the space: `docker volume rm lumen-pacman-cache lumen-user-cache && docker rmi lumen-builder`, and `rm -rf cache/`.

## The kernel — [kernel/](kernel/)

Lumen has its own kernel, **linux-lumen**: Linux, built the way Arch Linux builds its `linux` package (the same
sources, Arch's patch and configuration), under Lumen's name, with Lumen's settings and patches on top. `uname -r`
shows e.g. `7.3.11-arch1-2-lumen`; the boot log, `/proc/version` and `uname -v` say Lumen (`uname -s` stays `Linux`,
which programs check). The files are in [kernel/linux-lumen/](kernel/linux-lumen/):

| | |
|---|---|
| `lumen.config` | Lumen's kernel settings, merged over Arch's `config.x86_64` (Lumen's win). |
| `patches/*.patch` | Lumen's own patches, applied after Arch's, in name order. |
| `PKGBUILD` | The package (`linux-lumen` and `linux-lumen-headers`). Bump `pkgrel` when you change Lumen's settings or patches. |

- **Building it.** `build.sh` builds it only when something in `kernel/linux-lumen/` changed (or with `--rebuild-kernel`).
  The packages are kept in `cache/kernel/`, so other builds take seconds. The first build takes 30 to 60 minutes and
  about 20 GB of disk while it runs; later ones reuse ccache's results (`~/.cache/ccache`, in the Docker volume).
- **A newer kernel.** `tools/sync-kernel.sh` takes Arch's newest `linux` version (checksums, configuration, signing keys).
  Lumen's settings and patches stay. Look at `git diff kernel/`, then build.
- **Your own fork.** `LUMEN_KERNEL_GIT=https://github.com/you/linux.git LUMEN_KERNEL_REF=lumen ./build.sh` builds from a
  git tree with everything in it (Arch's patch isn't applied; `lumen.config` and `patches/` still are).
- **NVIDIA's driver** is `nvidia-open-dkms`: DKMS builds it for linux-lumen from `linux-lumen-headers`.
- **Installed systems** get linux-lumen from the [lumen] repository (`tools/publish-repo.sh` builds and publishes it;
  CI only reuses a published kernel, so publish a new kernel from your own computer). Systems installed before move to
  it with Software Update ([0006-lumen-kernel.sh](update/migrations/0006-lumen-kernel.sh)); Arch's kernel stays as a
  second start-up entry.

## lpkg, the package manager — [lpkg/](lpkg/)

**lpkg** (Rust) installs from Arch's repositories, the AUR and Flathub with one command:

```sh
lpkg install firefox         # the repositories when they have it, otherwise the AUR, otherwise Flathub
lpkg install flatpak/firefox # or choose: repo/NAME, aur/NAME, flatpak/NAME
lpkg update                  # pacman -Syu, newer AUR packages, flatpak update
lpkg search video editor     # all three   ·   also: remove, info, list, clean, help
```

AUR packages are built on the computer (makepkg); lpkg lists what it will build and asks first, with a look at the
PKGBUILDs on offer. **pacman still works as always**: typed in a terminal it shows a short notice suggesting the
matching lpkg command, then runs normally (nothing to press; scripts and apps that run pacman never see it). Details:
[lpkg/README.md](lpkg/README.md). `build.sh` builds it (it needs `rust`) on every build.

## Try it in a VM

```sh
sudo pacman -S --needed qemu-desktop edk2-ovmf   # Void: sudo xbps-install -S qemu edk2-ovmf
./run-vm.sh                 # newest ISO in out/, UEFI, with a 40 GB virtual disk to install onto
./run-vm.sh --installed     # afterwards: start the Lumen you installed on the virtual disk
```

The VM only sees its own disk image (`vm/lumen-disk.qcow2`), never your real disks, so it's safe to install Lumen there.
Other options: `--bios` (legacy BIOS), `--reset` (blank virtual disk), `--iso FILE`, `--ram 8G`, `--cpus 4`,
`--disk-size 40G`, and `--no-gl` (turns off 3D acceleration if the window stays black).

## What's in it

- **Everything on the official Arch ISO.** The profile in [iso/](iso/) starts from archiso's `releng` profile, so all of its packages and tools are included.
- **LiquidDesktop**, built from its own [PKGBUILD](https://github.com/arc360alt/LiquidDesktop/blob/main/packaging/arch/PKGBUILD) at the newest commit on every build. Its dependencies come with the package, and `build.sh` adds every *optional* dependency listed in that PKGBUILD to the ISO automatically. When LiquidDesktop adds one, the next build includes it. The exceptions are `sddm`, `qt6-svg` and `xorg-xinit` (the session is Wayland, so nothing uses `startx`); change these with `LIQUID_OPTDEPENDS_SKIP`. Before `mkarchiso` runs, the build checks that every package resolves. The commit is recorded in `/usr/share/lumen/build-info`, and the installer's Review step shows it.
- **Lumen boot screen**: a Plymouth theme ([iso/airootfs/usr/share/plymouth/themes/lumen](iso/airootfs/usr/share/plymouth/themes/lumen)).
  - It shows the login screen's own wallpaper with the Lumen drop and a thin progress bar. When an encrypted disk asks
    for its passphrase, it shows the login screen's glass "Enter Password" field.
  - The screen goes from the firmware logo to the login screen without text or a blank screen in between
    ([docs/boot.md](docs/boot.md)).
  - It runs on the live ISO and on installed systems.
- **fastfetch** with Lumen's own logo, the drop drawn in its blue → purple colours, shown each time a terminal opens ([/etc/xdg/fastfetch/config.jsonc](iso/airootfs/etc/xdg/fastfetch/config.jsonc)).
- **lpkg**, Lumen's package manager: Arch's repositories, the AUR and Flathub in one command ([above](#lpkg-the-package-manager--lpkg)).
- **fish** as the shell, with the **Starship** prompt in Lumen's look ([/etc/lumen/starship.toml](iso/airootfs/etc/lumen/starship.toml); a `~/.config/starship.toml` of your own replaces it), set up in [/etc/fish/conf.d/lumen.fish](iso/airootfs/etc/fish/conf.d/lumen.fish). Turn off fastfetch with `set -U lumen_fastfetch off`; back to bash with `chsh -s /bin/bash`.
- **0xProto Nerd Font** for the prompt's icons, the Terminal's default font ([/etc/xdg/liquid-desktop/defaults.json](iso/airootfs/etc/xdg/liquid-desktop/defaults.json): LiquidDesktop's settings defaults for every user; what you choose in Settings wins).
- **Graphics drivers.** Mesa for AMD, Intel and nouveau: Vulkan (RADV, ANV, NVK) and VA-API video decoding. **NVIDIA's driver** (`nvidia-open-dkms`, `nvidia-utils`, `nvidia-settings`, `nvidia-prime`, `opencl-nvidia`, `libva-nvidia-driver`) is installed in the live system, so the live session runs on NVIDIA cards (GTX 16 / RTX 20 and newer) with full GPU acceleration. The installer keeps it on the installed system only if you choose it.
- **Wi-Fi and Bluetooth firmware** for Intel, MediaTek, Realtek, Atheros and Broadcom cards. This covers current laptops, including the Lenovo Legion Pro 5 16IRX8H.
- **A Wayland session.** LiquidDesktop draws the screen with its own compositor (`liquid-compositor`: wlroots, with SceneFX
  for the blur, shadows and rounded corners), with no X server. X11 apps run through Xwayland, and screen sharing goes
  through `xdg-desktop-portal-wlr`. Automatic login starts it with `/usr/lib/lumen/liquid-desktop-autologin`.
- **LiquidDesktop's login screen.** greetd runs `liquid-desktop-greeter --compositor`: the login screen in LiquidDesktop's own compositor, which falls back to cage by itself when `liquid-compositor` isn't installed. Apart from `--compositor`, this is the same setup that LiquidDesktop's *Settings › Lock Screen › Login Screen* writes (`main/sddm.js`, `useWebGreeter`).
- **Flatpak with Flathub** as a system-wide remote (`/etc/flatpak/remotes.d/flathub.flatpakrepo`), which LiquidDesktop's App Store uses directly.
- Fonts (Noto, emoji, CJK), GParted and zram swap.
- **Snapshots on Btrfs** (`lumen-snapshots`, [docs/snapshots.md](docs/snapshots.md)):
  - One before and after every package change, through Lumen's own pacman hooks, so lpkg is covered too, and before
    and after every update. Each has a description you can read ("Before updating 143 packages", "Before
    installing steam").
  - The start-up menu lists **Lumen — before the last update** and the five newest under **Lumen snapshots**. These
    start with a temporary writable layer (`systemd.volatile=overlay`, added to the start-up image by the
    [lumen-snapshots hook](iso/airootfs/etc/initcpio/install/lumen-snapshots)), so you can look around safely.
  - To keep one: `lumen-snapshots rollback <number>`. It takes a snapshot of the current system first, so it can be
    undone.
  - After an update the start-ups are counted. If the desktop doesn't come up three times in a row, the computer
    starts the system from before the update by itself.
  - `/home`, `/var/log`, `/var/cache`, `/var/tmp`, Flatpak apps and `/swap` are separate subvolumes and are never
    rolled back.
- **Hibernation** (`lumen-hibernation enable|disable|status`): a swap file the size of the memory (`/swap/swapfile` in
  its own `@swap` subvolume, or `/swapfile`), used after zram, with `resume=` / `resume_offset=` on the kernel command
  line. On laptops, closing the lid on battery sleeps and hibernates after 2 hours (suspend-then-hibernate).
- **Background services** ([/usr/lib/lumen/enable-services](iso/airootfs/usr/lib/lumen/enable-services)):
  power-profiles-daemon, printing (CUPS) and network printers (Avahi + nss-mdns), weekly SSD TRIM, `paccache`,
  `reflector`, and **systemd-oomd**, which stops a runaway app before the computer freezes.
- **Laptops:** a battery charge limit (`sudo lumen-battery limit 80`; exact thresholds, or Lenovo's fixed ~80%
  Long Life / conservation mode), thermald on Intel, iio-sensor-proxy (rotation, light sensor) and bolt (Thunderbolt).
- **Gaming** (`sudo lumen-gaming enable`, or a switch in the installer): Steam, GameMode, MangoHud, Gamescope and the
  32-bit graphics drivers from `[multilib]`, which is on in `/etc/pacman.conf`. With NVIDIA's driver also a 12 GB
  shader cache.

### The live system

What you install in the live session (pacman, lpkg, Flatpak apps) is kept in RAM, up to half of it (`cow_spacesize=50%`
on the boot entries; memory is only used as files are written). Flatpak needs 500 MB free there to start.

When it boots, the `lumen` user is logged straight into LiquidDesktop and **Install Lumen** opens. It's also on the desktop.
If you log out, LiquidDesktop's login screen appears: user `lumen`, password `lumen`. The live user has passwordless sudo.
SSH is off.
On NVIDIA cards the live session uses NVIDIA's driver. Older cards it doesn't support (and computers with no graphics driver at all) fall back to software drawing: llvmpipe, LiquidDesktop's compositor without blur, and a solid installer window. The boot menu also has a **safe graphics** entry (`nouveau.modeset=0 lumen.safegfx=1`) that always draws in software.

**Hardware or software rendering** is decided at every start-up by `lumen-graphics.service`, before the login screen.
It also waits for the graphics driver, because NVIDIA's driver loads late and the compositor can't start before it. Lumen draws in
software only while no real GPU driver drives the screen, so installing NVIDIA's driver later switches back by itself.
To override it: `sudo lumen-graphics hardware` (or `software`, or `auto`); `lumen-graphics` on its own shows the
current state.

## The installer — [installer/](installer/)

**Install Lumen** is an Electron app in plain JavaScript, laid out like LiquidDesktop (`main/`, `renderer/`, `session/`,
`packaging/arch/PKGBUILD`, and it installs to `/usr/lib/lumen-installer` with a launcher in `/usr/bin`). Its UI is built from
LiquidDesktop's own design files: `base.css`, `window.css`, `shell.css`, `util.js` (the `h()` helper) and `icons.js`.
These are copied verbatim, so the window, glass sidebar, settings groups, toggles, segmented controls and alerts are the
same components as in System Settings. To refresh them from LiquidDesktop:

```sh
cd installer && sh tools/sync-liquid.sh            # from ../../LiquidDesktop, or a fresh clone
```

These are the steps: **Welcome** (language), **Location** (time zone, picked from a map or a list, or detected), **Keyboard**
(layout, variant and a test field), **Storage**, **Drivers**, **Account** (name, picture, password, auto-login, root account),
**Review**, and **Install**.

In the **Drivers** step you see the graphics cards in the computer (from `/sys/bus/pci`) and the driver each one gets:

- **AMD and Intel** cards work out of the box with Mesa, so there's nothing to choose.
- **NVIDIA (GTX 16 / RTX 20 and newer):** you choose **NVIDIA's driver** (the default) or **Nouveau**. NVIDIA's driver comes from the live system, so no internet is needed. It gets the following setup:
  - Hybrid laptops (NVIDIA plus Intel/AMD graphics) get PRIME render offload: the desktop runs on the integrated chip, and apps started with `prime-run` use the NVIDIA card.
  - Laptops also get `nvidia-powerd` (Dynamic Boost).
  - Sleep: `/etc/modprobe.d/lumen-nvidia-sleep.conf` turns on NVIDIA's S0ix power management and video-memory
    preservation, so laptops with s2idle sleep (most current ones) come back after closing the lid.
  - Desktops load the driver in the start-up image, so the boot screen appears on the NVIDIA card.
  - If the driver doesn't match the installed kernel, the installer removes it again and keeps nouveau, so the system still starts.
- **Older NVIDIA cards** keep nouveau, with a note about the legacy driver in the AUR.
- With no NVIDIA card, there's a switch to install the driver anyway, for an eGPU.

To try other hardware in test mode, set `LUMEN_FAKE_GPUS`:

```sh
LUMEN_FAKE_GPUS=laptop npm start     # Intel + RTX 4070 laptop   (or: desktop, old)
```

In the **Storage** step you can:

- **Erase a disk.** GPT, a 1 GiB EFI partition on UEFI, and ext4 / Btrfs (with `@ @home @log @pkg @snapshots`, and `@swap`
  for hibernation) / XFS. LUKS2 encryption is optional. With Btrfs on UEFI and no encryption, the EFI partition is
  mounted at `/efi`, so the kernel stays in `/boot` on Btrfs and every snapshot has its own kernel. (With encryption
  `/boot` is the EFI partition, because GRUB can't read LUKS2; `lumen-snapshots rollback` then puts the snapshot's
  kernel back there.)
- **Use existing partitions.** You choose the partitions for `/`, EFI and an optional `/home` (you can keep its files). os-prober finds other systems for the boot menu. There's also a button that opens GParted.
- Turn zram swap on or off, and **allow hibernation** (a swap file the size of the memory).

In the **Drivers** step there's also **Set up for gaming** (`lumen-gaming`), which needs the internet and installs the
newest updates along with it.

**How it installs.** `backend/lumen-install` is a bash script that runs as root. It gets the settings as JSON on stdin, so
passwords never appear on a command line or in a file. It copies the live system's read-only squashfs to the disk (an offline install like Calamares' unpackfs; no internet needed), then:

1. Removes the live-only parts.
2. Sets locale, time zone, keyboard (console, Wayland via `XKB_DEFAULT_*` in `/etc/environment`, and X11) and hostname.
3. Creates the user (in `wheel`, sudo with a password) and a picture for the login screen.
4. Writes greetd's config for LiquidDesktop's login screen, plus an auto-login entry if you chose one.
5. Enables NetworkManager, Bluetooth, greetd and the [background services](iso/airootfs/usr/lib/lumen/enable-services). On the first boot with internet, `lumen-package-lists.service` runs `pacman -Sy` once, so installing software works straight away. Until there's internet, it retries every minute.
6. Initializes the pacman keyring and installs the graphics driver that was chosen.
7. Gaming, if chosen (`lumen-gaming enable`).
8. Btrfs: sets up snapshots (`lumen-snapshots setup`); hibernation, if chosen (`lumen-hibernation enable`).
9. Builds the initramfs (systemd-based, with the Plymouth boot screen), installs GRUB (UEFI or BIOS) with `quiet splash`,
   and on Btrfs takes the first snapshot, "Lumen installed".

### Trying the installer safely

```sh
cd installer && npm install --omit=dev && npm start      # = electron . --test
```

In `--test` mode every step works, and the install runs the back end with `--dry-run` **without sudo**. It only prints the
commands it would run (see *Show Details*), so nothing on the computer can change. Two more guards: the back end refuses
a real run anywhere but the Lumen live ISO (`/run/archiso` plus `ID=lumen`), and the partition editor is disabled in test mode.
You can also run the back end on its own: `echo '{…}' | bash installer/backend/lumen-install --dry-run`.

## Software Update — [updater/](updater/) and [update/](update/)

Lumen computers update themselves from this repository, so a pushed commit reaches everyone through **Software
Update** (in the app menu, or `lumen-updater`). It's built like the installer: the same LiquidDesktop design files
and window. The engine is `lumen-update` ([updater/backend/lumen-update](updater/backend/lumen-update)).

**What one update does:**

1. It downloads the newest commit (`/etc/lumen/update.conf` sets the repository and branch) and shows its commits
   under *What's New*.
2. It lays out the system files with [update/stage-root.sh](update/stage-root.sh), the same script `build.sh` uses
   for the ISO, so an updated computer gets exactly what a fresh ISO would have:
   - `iso/airootfs`
   - the updater itself, so it updates itself too
   - file modes from `profiledef.sh`
3. It compares each file three ways: the version the ISO or the last update installed, the file on this computer,
   and the version in the repository.
   - **Files you never changed** are updated.
   - **Files the repo added** are added. **Files the repo removed** are removed, unless you changed them.
   - **Files you edited** are kept, and the new version is saved next to them as `<file>.lumennew`.
   - Replaced and removed files are backed up first (`/var/lib/lumen-update/backups`, the last five updates).
   - Nothing in `/home` and nothing in [update/exclude.list](update/exclude.list) is ever touched. That list covers
     live-ISO-only files and what the installer writes for each computer: users, hostname, greetd's config and so on.
4. **Packages** added to `iso/packages.x86_64` since then are installed. Optionally it also runs `pacman -Syu` and
   `flatpak update`.
5. **One-time steps:** scripts in [update/migrations/](update/migrations/) run once per computer, for anything that
   isn't "a file changed". See the README there.
6. **Afterwards:** `systemctl daemon-reload`, `mkinitcpio -P` and `grub-mkconfig` run when files that need them
   changed, and `lumen-repo sync` turns Lumen's package repository on once it's published (below).

Before step 2, on Btrfs, it takes a **snapshot** of the whole system; the log says how to go back to it.

**Signed updates.** [/etc/lumen/update.conf](iso/airootfs/etc/lumen/update.conf) sets:

- `CHANNEL=branch` (the default): the newest commit on `BRANCH`. `CHANNEL=release`: the newest `v*` tag instead
  ([tools/release.sh](tools/release.sh) makes signed ones).
- `VERIFY=auto` (the default): once a computer has a public key in `/usr/share/lumen/keys`, it only installs a commit
  (or tag) signed by that key, and refuses everything else. Only keys that are already on the computer count, never
  the ones in the update being checked. Until a key ships, unsigned updates are still allowed. `VERIFY=required`
  refuses updates when there's no key; `VERIFY=off` doesn't check.

To turn it on: `tools/signing-key.sh <your key>` (or `--new "Name <e-mail>"`). It exports the public key to
`iso/airootfs/usr/share/lumen/keys/` and sets git to sign every commit and tag in this repository. Commit and push
the key. From then on, **every commit you push must be signed by that key**; commits made on github.com (web edits,
merge buttons) are signed by GitHub's key and computers refuse them until one of yours is on top.

**Lumen's package repository** (`[lumen]`): `liquid-desktop-git` built from LiquidDesktop's newest commit, every package
and the database signed with the same key, published as the GitHub release `packages`. Once it's on, LiquidDesktop updates
with `pacman -Syu` and Software Update like everything else.

- Publish by hand: `LUMEN_SIGN_KEY=<fingerprint> tools/publish-repo.sh` (needs `github-cli`, logged in).
- Or every night with [.github/workflows/packages.yml](.github/workflows/packages.yml): add the private key as the
  repository secret `LUMEN_SIGNING_KEY` (no passphrase; a separate signing subkey is a good idea). It skips nights when
  LiquidDesktop didn't change.
- Then set `PACKAGE_REPO=https://github.com/arc360alt/Lumen/releases/download/packages` in
  `iso/airootfs/etc/lumen/update.conf` and push. Computers turn it on with their next update (`lumen-repo sync`,
  which writes `/etc/pacman.d/lumen.d/lumen.conf`; `/etc/pacman.conf` includes that folder). `lumen-repo status`
  shows where it stands.

**Starting point:** each ISO records its starting point in `/usr/share/lumen`:
- the commit (`build-info`)
- a hash of every system file (`manifest`)
- the package list (`packages.base`)
- the one-time steps it already includes (`migrations.done`)

After each update, the same information is in `/var/lib/lumen-update`.

**Your workflow:** change files under `iso/airootfs`, the package list, or add a migration, then commit and push.
That's all. Build ISOs from committed work, so the starting commit is a real one (`build-info` notes
`LUMEN_UNCOMMITTED_CHANGES=1` otherwise).

```sh
cd updater && npm start            # the app in test mode: checks for real, simulates installing (no root)
lumen-update                       # every update (packages, LiquidDesktop, Flatpak apps, firmware), and install them
lumen-update check --json | jq     # the same as JSON, for Settings › Software Update (docs/updates.md)
lumen-update check | jq            # what an update of Lumen's files would change, as JSON
sudo lumen-update apply --upgrade  # update from a terminal
# try it on a system in a folder:   lumen-update apply --root /tmp/fakeroot --repo /path/to/Lumen
```

## Layout

```
build.sh                      builds everything
build-docker.sh               runs build.sh in an Arch Linux container (any distribution)
run-vm.sh                     runs the newest ISO in QEMU
tools/make-branding.sh        regenerates the boot screen images and the fastfetch logo from the Lumen logo
tools/signing-key.sh          sets up the key that signs updates and packages
tools/release.sh              makes a signed release tag (CHANNEL=release)
tools/publish-repo.sh         builds, signs and publishes the [lumen] package repository
tools/build-kernel.sh         builds Lumen's kernel (when it changed); tools/sync-kernel.sh updates it to Arch's newest
kernel/linux-lumen/           Lumen's kernel: PKGBUILD, Arch's config, lumen.config, patches/
lpkg/                         lpkg, Lumen's package manager (Rust): src/, packaging/arch/PKGBUILD, completions/
iso/                          archiso profile (releng + Lumen): packages.x86_64, pacman.conf, airootfs/
installer/                    Install Lumen (main/ renderer/ backend/ session/ packaging/ tools/)
updater/                      Software Update (the app, and the lumen-update engine in backend/)
update/                       stage-root.sh, exclude.list and one-time migrations/ for updates
LIQUIDDESKTOP-REQUESTS.md     changes for the LiquidDesktop repo itself
```