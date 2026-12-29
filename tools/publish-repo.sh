#!/usr/bin/env bash
# Build Lumen's package repository ([lumen]) and publish it as the GitHub release "packages" of the Lumen repository.
#
#   LUMEN_SIGN_KEY=<fingerprint> tools/publish-repo.sh            build, sign and upload
#   LUMEN_SIGN_KEY=<fingerprint> tools/publish-repo.sh --no-upload   build and sign only (build/publish/repo)
#
# What's in it: liquid-desktop-git, built from LiquidDesktop's newest commit (like build.sh does for the ISO), lpkg
# (Lumen's package manager, lpkg/), and
# Lumen's kernel, linux-lumen and linux-lumen-headers (kernel/linux-lumen). The kernel is built only when it changed
# since it was last published (linux-lumen.build in the release says what it was built from); otherwise the
# published packages are taken again. LUMEN_REPO_KERNEL=reuse never builds it (GitHub's runners don't have the
# ~20 GB a kernel build needs): it keeps what's published, so publish a new kernel from your own computer
# (./build-docker.sh --shell, then this script; the kernel build is cached in cache/kernel like build.sh's).
# Every package and the database are signed with LUMEN_SIGN_KEY, whose public key must be in
# iso/airootfs/usr/share/lumen/keys (tools/signing-key.sh). The first time, set PACKAGE_REPO in
# iso/airootfs/etc/lumen/update.conf to the address this prints and push it: Software Update then turns the
# repository on (lumen-repo) and LiquidDesktop updates with pacman -Syu from then on.
#
# Needs: base-devel git npm nodejs gnupg github-cli (gh, logged in: gh auth login).
# Environment: LIQUID_REPO, LIQUID_BRANCH (as build.sh), LUMEN_GH_REPO (default arc360alt/Lumen),
#              LUMEN_REPO_TAG (default packages), LUMEN_REPO_KERNEL (build, the default, or reuse),
#              LUMEN_KERNEL_GIT / LUMEN_KERNEL_REF (as build.sh)
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
B="$HERE/build/publish"
KEY="${LUMEN_SIGN_KEY:?set LUMEN_SIGN_KEY to the fingerprint of the signing key (tools/signing-key.sh)}"
LIQUID_REPO="${LIQUID_REPO:-https://github.com/arc360alt/LiquidDesktop.git}"
LIQUID_BRANCH="${LIQUID_BRANCH:-main}"
GH_REPO="${LUMEN_GH_REPO:-arc360alt/Lumen}"
TAG="${LUMEN_REPO_TAG:-packages}"
UPLOAD=1; [ "${1:-}" = --no-upload ] && UPLOAD=0
say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }
for c in makepkg repo-add git gpg sudo; do command -v "$c" >/dev/null || die "Missing $c."; done
((UPLOAD)) && { command -v gh >/dev/null || die "Missing gh (sudo pacman -S github-cli)."; }
gpg --list-secret-keys "$KEY" >/dev/null 2>&1 || die "No secret key $KEY in your keyring."
ls "$HERE"/iso/airootfs/usr/share/lumen/keys/*.asc >/dev/null 2>&1 \
  || die "No public key in iso/airootfs/usr/share/lumen/keys: run tools/signing-key.sh and commit it first."

say "Fetching the newest LiquidDesktop ($LIQUID_BRANCH)…"
LD="$B/src/LiquidDesktop"
if [ -d "$LD/.git" ]; then
  git -C "$LD" fetch --depth 1 origin "$LIQUID_BRANCH"; git -C "$LD" reset -q --hard FETCH_HEAD
else
  mkdir -p "$B/src"; git clone --depth 1 --branch "$LIQUID_BRANCH" "$LIQUID_REPO" "$LD"
fi
git -C "$LD" clean -q -ffdx
LD_COMMIT="$(git -C "$LD" rev-parse --short=7 HEAD)"
KERNEL_MODE="${LUMEN_REPO_KERNEL:-build}"
KERNEL_KEY="$(bash "$HERE/tools/build-kernel.sh" --key)"
PUB_KERNEL_KEY=""
# lpkg's version (its PKGBUILD): a new one is published when it changes
LPKG_PKGVER="$(sed -n 's/^pkgver=\([^ #]*\).*/\1/p' "$HERE/lpkg/packaging/arch/PKGBUILD")"
LPKG_PKGREL="$(sed -n 's/^pkgrel=\([^ #]*\).*/\1/p' "$HERE/lpkg/packaging/arch/PKGBUILD")"
command -v gh >/dev/null && PUB_KERNEL_KEY="$(gh release download "$TAG" -R "$GH_REPO" -p linux-lumen.build -O - 2>/dev/null || true)"
# already published from this commit and this kernel? (LUMEN_REPO_FORCE=1 builds anyway)
if ((UPLOAD)) && [ "${LUMEN_REPO_FORCE:-0}" != 1 ] \
   && { [ "$PUB_KERNEL_KEY" = "$KERNEL_KEY" ] || { [ "$KERNEL_MODE" = reuse ] && [ -n "$PUB_KERNEL_KEY" ]; }; } \
   && ASSETS="$(gh release view "$TAG" -R "$GH_REPO" --json assets -q '.assets[].name' 2>/dev/null)" \
   && grep -q "^liquid-desktop-git-.*$LD_COMMIT.*\.pkg\.tar\.zst$" <<<"$ASSETS" \
   && grep -qxF "lpkg-$LPKG_PKGVER-$LPKG_PKGREL-x86_64.pkg.tar.zst" <<<"$ASSETS"; then
  say "LiquidDesktop $LD_COMMIT, lpkg $LPKG_PKGVER-$LPKG_PKGREL and Lumen's kernel are already published; nothing to do."; exit 0
fi
rm -rf "$B/repo"; mkdir -p "$B/repo"
say "Building liquid-desktop-git…"
# what compiling it needs: its makedepends, plus the libraries its compositor (liquid-compositor: wlroots, and
# SceneFX built in, which draws with EGL / OpenGL ES from mesa) links against, which the PKGBUILD lists only in
# depends (makepkg -d below skips those). Keep in step with build.sh.
mapfile -t BUILD_DEPS < <(cd "$LD/packaging/arch" && makepkg --printsrcinfo | awk '$1 == "makedepends" { print $3 }')
BUILD_DEPS+=(wlroots0.20 wayland libxkbcommon libinput pixman libdrm mesa libxcb xcb-util-wm pkgconf)
mapfile -t MISSING < <(pacman -T "${BUILD_DEPS[@]}" || true)
if [ "${#MISSING[@]}" -gt 0 ]; then
  say "Installing what building LiquidDesktop needs: ${MISSING[*]}"
  sudo pacman -S --needed --noconfirm --asdeps "${MISSING[@]}"
fi
( cd "$LD/packaging/arch" && LIQUID_REPO="$LIQUID_REPO#branch=$LIQUID_BRANCH" PKGDEST="$B/repo" makepkg -f -d --cleanbuild --noconfirm )

say "Building lpkg $LPKG_PKGVER-$LPKG_PKGREL…"
command -v cargo >/dev/null || sudo pacman -S --needed --noconfirm --asdeps rust
( cd "$HERE/lpkg/packaging/arch" && PKGDEST="$B/repo" makepkg -f -d --cleanbuild --noconfirm )

# Lumen's kernel: what's published when it's the same (or when told not to build), otherwise built now
if [ -n "$PUB_KERNEL_KEY" ] && { [ "$PUB_KERNEL_KEY" = "$KERNEL_KEY" ] || [ "$KERNEL_MODE" = reuse ]; }; then
  [ "$PUB_KERNEL_KEY" = "$KERNEL_KEY" ] || say "Lumen's kernel changed, but LUMEN_REPO_KERNEL=reuse: keeping the published one. Publish the new one from your computer."
  say "Taking the published linux-lumen packages ($PUB_KERNEL_KEY)…"
  gh release download "$TAG" -R "$GH_REPO" -p 'linux-lumen-*.pkg.tar.zst' -D "$B/repo" --clobber
  echo "$PUB_KERNEL_KEY" >"$B/repo/linux-lumen.build"
elif [ "$KERNEL_MODE" = reuse ]; then
  say "No linux-lumen published yet and LUMEN_REPO_KERNEL=reuse: the repository has no kernel this time."
else
  bash "$HERE/tools/build-kernel.sh" "$B/repo" >"$B/repo/linux-lumen.build"
fi

say "Signing…"
cd "$B/repo"
for p in *.pkg.tar.zst; do
  # GitHub turns ":" (an epoch) in release file names into "."; pacman would then not find the file
  [[ "$p" != *:* ]] || die "$p has a ':' in its name, which GitHub releases can't keep."
  gpg --batch --yes --local-user "$KEY" --detach-sign "$p"
done
repo-add -q --sign --key "$KEY" lumen.db.tar.gz ./*.pkg.tar.zst
# release files can't be symlinks: real copies under the names pacman asks for
for f in lumen.db lumen.files; do rm -f "$f" "$f.sig"; cp -L "$f.tar.gz" "$f"; cp -L "$f.tar.gz.sig" "$f.sig"; done
ls -1

((UPLOAD)) || { say "Built and signed in $B/repo (not uploaded)."; exit 0; }
say "Uploading to $GH_REPO, release “$TAG”…"
gh release view "$TAG" -R "$GH_REPO" >/dev/null 2>&1 \
  || gh release create "$TAG" -R "$GH_REPO" --title "Lumen packages" --latest=false \
       --notes "Lumen's package repository for pacman ([lumen]). Updated by tools/publish-repo.sh; not a Lumen release."
# old package versions go, so the files match the database
for old in $(gh release view "$TAG" -R "$GH_REPO" --json assets -q '.assets[].name'); do
  [ -e "$old" ] || gh release delete-asset "$TAG" "$old" -R "$GH_REPO" -y
done
gh release upload "$TAG" -R "$GH_REPO" --clobber ./*
say "Published. PACKAGE_REPO=https://github.com/$GH_REPO/releases/download/$TAG"
