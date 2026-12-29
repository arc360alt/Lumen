#!/usr/bin/env bash
# Build the Lumen ISO.
#
#   ./build.sh                    build out/lumen-<date>-x86_64.iso
#   ./build.sh --clean            remove build/ first (fresh LiquidDesktop clone, packages rebuilt)
#   ./build.sh --packages-only    stop before mkarchiso (no sudo needed): packages, repository and profile only
#   ./build.sh --fast             quicker build for testing: light squashfs compression (zstd 3 instead of 15),
#                                 so the ISO is a little bigger
#   ./build.sh --rebuild-kernel   build Lumen's kernel (kernel/linux-lumen) again, even if it hasn't changed
#
# Not on Arch Linux? ./build-docker.sh runs this script in an Arch Linux container (same options), at native speed.
#
# Needs an Arch Linux machine with: archiso, base-devel, git, nodejs, npm, rust (and sudo for mkarchiso).
# Run it as your normal user; it asks for sudo only for the final mkarchiso step.
#
# What it does:
#   1. builds LiquidDesktop's own Arch package (packaging/arch/PKGBUILD) from the NEWEST commit on GitHub, from a
#      clean checkout every time (never touches a local checkout)
#   2. builds the installer package (installer/packaging/arch/PKGBUILD) and lpkg, Lumen's package manager
#      (lpkg/packaging/arch/PKGBUILD)
#   2b. Lumen's kernel, linux-lumen (kernel/linux-lumen, tools/build-kernel.sh): only when it changed, otherwise
#      the packages from the last build (cache/kernel/)
#   3. puts them in a local pacman repository, build/repo
#   4. copies the ISO profile (iso/), points it at that repository, adds every optional dependency from
#      LiquidDesktop's PKGBUILD to the package list, and adds the Flathub remote
#   5. checks that every package resolves
#   6. runs mkarchiso
#
# Environment: LIQUID_REPO   LiquidDesktop git URL (default: https://github.com/arc360alt/LiquidDesktop.git)
#              LIQUID_BRANCH branch (default: main)
#              LUMEN_KERNEL_GIT, LUMEN_KERNEL_REF  build the kernel from your own git tree (see kernel/README.md)
#              LIQUID_OPTDEPENDS_SKIP  optional dependencies of LiquidDesktop to leave out
#                            (default: "sddm qt6-svg xorg-xinit": Lumen uses LiquidDesktop's greetd login screen, and
#                            its session is Wayland, so nothing starts X11 sessions with startx)
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
B="$HERE/build"
OUT="$HERE/out"
LIQUID_REPO="${LIQUID_REPO:-https://github.com/arc360alt/LiquidDesktop.git}"
LIQUID_BRANCH="${LIQUID_BRANCH:-main}"
LIQUID_OPTDEPENDS_SKIP="${LIQUID_OPTDEPENDS_SKIP:-sddm qt6-svg xorg-xinit}"

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die "Run this as your normal user (makepkg refuses root); it uses sudo for mkarchiso."
for c in mkarchiso makepkg repo-add git npm node curl sudo fakeroot bsdtar; do command -v "$c" >/dev/null || die "Missing $c — install: sudo pacman -S --needed archiso base-devel git nodejs npm curl rust"; done
CLEAN=0 PKGONLY=0 FAST=0 REBUILD_KERNEL=0
for a in "$@"; do case "$a" in --clean) CLEAN=1 ;; --packages-only) PKGONLY=1 ;; --fast) FAST=1 ;; --rebuild-kernel) REBUILD_KERNEL=1 ;; *) die "Unknown option $a" ;; esac; done
# one build at a time per checkout: two would share build/ and delete each other's files
exec 9>"$HERE/.build.lock"
flock -n 9 || die "Another build is already running in this folder (build.sh or build-docker.sh). Wait for it, or stop it first."
((CLEAN)) && { say "Removing build/…"; sudo rm -rf "$B"; }
mkdir -p "$B/src" "$B/repo" "$OUT"

# ------------------------------------------------------------------ 1. LiquidDesktop (newest commit, every build)
say "Fetching the newest LiquidDesktop ($LIQUID_BRANCH)…"
LD="$B/src/LiquidDesktop"
if [ -d "$LD/.git" ]; then
  git -C "$LD" remote set-url origin "$LIQUID_REPO"
  git -C "$LD" fetch --depth 1 origin "$LIQUID_BRANCH"
  git -C "$LD" reset -q --hard FETCH_HEAD
else
  git clone --depth 1 --branch "$LIQUID_BRANCH" "$LIQUID_REPO" "$LD"
fi
# also drops makepkg's cached copy of the source and old src/ pkg/ folders, so the package is always built
# from this exact commit, with this commit's PKGBUILD
git -C "$LD" clean -q -ffdx
LD_COMMIT="$(git -C "$LD" rev-parse --short HEAD)"
say "LiquidDesktop $LD_COMMIT: $(git -C "$LD" log -1 --format='%s (%cr)')"
say "Building the liquid-desktop-git package…"
# what compiling it needs: its makedepends, plus the libraries its compositor (liquid-compositor: wlroots, and
# SceneFX built in, which draws with EGL / OpenGL ES from mesa) links against, which the PKGBUILD lists only in
# depends (makepkg -d below skips those)
mapfile -t BUILD_DEPS < <(cd "$LD/packaging/arch" && makepkg --printsrcinfo | awk '$1 == "makedepends" { print $3 }')
BUILD_DEPS+=(wlroots0.20 wayland libxkbcommon libinput pixman libdrm mesa libxcb xcb-util-wm pkgconf)
mapfile -t MISSING < <(pacman -T "${BUILD_DEPS[@]}" || true)
if [ "${#MISSING[@]}" -gt 0 ]; then
  say "Installing what building LiquidDesktop needs: ${MISSING[*]}"
  sudo pacman -S --needed --noconfirm --asdeps "${MISSING[@]}"
fi
rm -f "$B/repo"/liquid-desktop-git-*.pkg.tar.*
# makepkg -d: the runtime dependencies (electron43, xorg-xwayland…) come from the Arch repositories when the ISO is built
( cd "$LD/packaging/arch" && LIQUID_REPO="$LIQUID_REPO#branch=$LIQUID_BRANCH" PKGDEST="$B/repo" makepkg -f -d --cleanbuild --noconfirm )
LD_PKG="$(ls "$B/repo"/liquid-desktop-git-*.pkg.tar.* | head -1)"
LD_VERSION="$(bsdtar -xOf "$LD_PKG" .PKGINFO | sed -n 's/^pkgver = //p')"
[[ "$LD_VERSION" == *"${LD_COMMIT:0:7}"* ]] || die "The LiquidDesktop package ($LD_VERSION) wasn't built from the newest commit ($LD_COMMIT)."
# its optional dependencies (Control Center helpers, App Store backends…), straight from the package just built
mapfile -t LD_OPTDEPS < <(bsdtar -xOf "$LD_PKG" .PKGINFO | sed -n 's/^optdepend = \([^:<>=]*\).*/\1/p' | tr -d ' ' \
  | grep -vxF -f <(tr ' ' '\n' <<<"$LIQUID_OPTDEPENDS_SKIP" | sed '/^$/d') || true)
say "LiquidDesktop $LD_VERSION, with ${#LD_OPTDEPS[@]} optional dependencies: ${LD_OPTDEPS[*]}"

# ------------------------------------------------------------------ 2. the installer
say "Building the lumen-installer package…"
rm -f "$B/repo"/lumen-installer-*.pkg.tar.*
( cd "$HERE/installer/packaging/arch" && PKGDEST="$B/repo" makepkg -f -d --noconfirm --cleanbuild )

# ------------------------------------------------------------------ 2a. lpkg, Lumen's package manager (Rust)
say "Building the lpkg package…"
command -v cargo >/dev/null || die "Missing cargo (Rust), for lpkg — install: sudo pacman -S --needed rust"
rm -f "$B/repo"/lpkg-*.pkg.tar.*
( cd "$HERE/lpkg/packaging/arch" && PKGDEST="$B/repo" makepkg -f -d --noconfirm --cleanbuild )

# ------------------------------------------------------------------ 2b. Lumen's kernel
KERNEL_ARGS=("$B/repo"); ((REBUILD_KERNEL)) && KERNEL_ARGS+=(--rebuild)
KERNEL_KEY="$(bash "$HERE/tools/build-kernel.sh" "${KERNEL_ARGS[@]}")"

# ------------------------------------------------------------------ 3. local repository
say "Creating the local package repository…"
rm -f "$B/repo"/lumen.db* "$B/repo"/lumen.files*
repo-add -q "$B/repo/lumen.db.tar.gz" "$B/repo"/*.pkg.tar.zst

# ------------------------------------------------------------------ 4. the profile
say "Preparing the ISO profile…"
rm -rf "$B/profile"
cp -a "$HERE/iso" "$B/profile"
# the system files: the same script Software Update uses (update/stage-root.sh), so updates match a fresh ISO
rm -rf "$B/profile/airootfs"
bash "$HERE/update/stage-root.sh" "$HERE" "$B/profile/airootfs"
# what Software Update compares against later: the hashes of these files, the package list, the one-time steps
mkdir -p "$B/profile/airootfs/usr/share/lumen"
bash "$HERE/updater/backend/lumen-update" manifest "$B/profile/airootfs" --repo-dir "$HERE" >"$B/manifest"
mv "$B/manifest" "$B/profile/airootfs/usr/share/lumen/manifest"
cp "$HERE/iso/packages.x86_64" "$B/profile/airootfs/usr/share/lumen/packages.base"
( cd "$HERE/update/migrations" && ls -1 -- *.sh 2>/dev/null || true ) >"$B/profile/airootfs/usr/share/lumen/migrations.done"
sed -i "s#@LUMEN_REPO@#$B/repo#" "$B/profile/pacman.conf"
if ((FAST)); then
  # zstd at level 15 is the slowest step of mkarchiso; level 3 is several times faster for a slightly bigger ISO
  sed -i "s/^airootfs_image_tool_options=.*/airootfs_image_tool_options=('-comp' 'zstd' '-Xcompression-level' '3' '-b' '1M')/" \
    "$B/profile/profiledef.sh"
  say "Fast build: light squashfs compression (for testing; leave out --fast for releases)."
fi
{
  echo
  echo "# ---------------------------------------------------------------- added by build.sh"
  echo "# LiquidDesktop $LD_VERSION: every optional dependency in its PKGBUILD"
  printf '%s\n' "${LD_OPTDEPS[@]}"
} >>"$B/profile/packages.x86_64"
# one line per package (duplicates removed), comments and blank lines kept
awk '/^[[:space:]]*(#|$)/ { print; next } !seen[$1]++' "$B/profile/packages.x86_64" >"$B/profile/packages.tmp"
mv "$B/profile/packages.tmp" "$B/profile/packages.x86_64"
mkdir -p "$B/profile/airootfs/etc/flatpak/remotes.d"
curl -fsSL https://dl.flathub.org/repo/flathub.flatpakrepo -o "$B/profile/airootfs/etc/flatpak/remotes.d/flathub.flatpakrepo" \
  || die "Couldn't download the Flathub remote file."

# ------------------------------------------------------------------ 5. check the packages
# a private copy of the package databases (fakeroot: no sudo needed), the same mirrors mkarchiso uses
say "Checking that every package can be installed…"
PDB="$B/pacman-db"
mkdir -p "$PDB"
P=(--config "$B/profile/pacman.conf" --dbpath "$PDB" --logfile "$B/pacman.log" --noconfirm)
fakeroot pacman -Sy "${P[@]}" >/dev/null
mapfile -t ISO_PKGS < <(grep -Ev '^[[:space:]]*(#|$)' "$B/profile/packages.x86_64")
if ! ISO_ALL="$(pacman -Sp --print-format '%n' "${P[@]}" "${ISO_PKGS[@]}" 2>"$B/resolve.log")"; then
  cat "$B/resolve.log" >&2
  die "Some packages can't be found in the Arch repositories (see above). If one comes from LiquidDesktop's PKGBUILD, leave it out with LIQUID_OPTDEPENDS_SKIP or ask for it to be fixed there."
fi
say "$(wc -l <<<"$ISO_ALL") packages on the ISO."
KERNEL_VER="$(pacman -Sp -dd --print-format '%v' "${P[@]}" linux-lumen)"


# what this ISO was built from (the installer shows it; useful in bug reports)
mkdir -p "$B/profile/airootfs/usr/share/lumen"
cat >"$B/profile/airootfs/usr/share/lumen/build-info" <<EOF
LUMEN_BUILD_DATE=$(date -u +%Y-%m-%dT%H:%MZ)
LUMEN_COMMIT=$(git -C "$HERE" rev-parse HEAD 2>/dev/null || true)
LUMEN_UNCOMMITTED_CHANGES=$([ -n "$(git -C "$HERE" status --porcelain 2>/dev/null)" ] && echo 1 || echo 0)
LIQUIDDESKTOP_VERSION=$LD_VERSION
LIQUIDDESKTOP_COMMIT=$LD_COMMIT
KERNEL_VERSION=$KERNEL_VER
KERNEL=linux-lumen
KERNEL_BUILD=$KERNEL_KEY
EOF

# ------------------------------------------------------------------ 6. mkarchiso
((PKGONLY)) && { say "Packages and profile are ready in $B (stopped before mkarchiso)."; exit 0; }
say "Building the ISO with mkarchiso (needs sudo)…"
sudo rm -rf "$B/work"
sudo mkarchiso -v -r -w "$B/work" -o "$OUT" "$B/profile"
sudo chown "$(id -u):$(id -g)" "$OUT"/*.iso 2>/dev/null || true
ISO="$(ls -t "$OUT"/lumen-*.iso | head -1)"
say "Done: $ISO ($(du -h "$ISO" | cut -f1)) — LiquidDesktop $LD_VERSION"
echo "    Try it in a VM:  ./run-vm.sh"
echo "    Or write it to a USB stick:  sudo dd if=\"$ISO\" of=/dev/sdX bs=4M status=progress oflag=sync"
