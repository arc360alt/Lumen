#!/usr/bin/env bash
# Build Lumen's kernel (kernel/linux-lumen: linux-lumen and linux-lumen-headers), only when it changed.
#
#   tools/build-kernel.sh OUTDIR            put the packages in OUTDIR: the cached ones, or built now
#   tools/build-kernel.sh OUTDIR --rebuild  build it again anyway
#   tools/build-kernel.sh --key             print what the packages are made from (a hash), and nothing else
#
# The key covers every file in kernel/linux-lumen (PKGBUILD, Arch's configuration, lumen.config, patches) and, with
# LUMEN_KERNEL_GIT, the commit that branch is at. Packages are kept in cache/kernel/<key>/, the kernel source in
# cache/kernel-src/, so a build that changes nothing about the kernel takes seconds. Runs as a normal user (makepkg);
# sudo only to install what compiling it needs. ccache is used when it's there (CCACHE_DIR, ~/.cache/ccache).
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
KDIR="$HERE/kernel/linux-lumen"
CACHE="$HERE/cache/kernel"
SRCDEST_DIR="$HERE/cache/kernel-src"
WORK="$HERE/build/kernel-work"
say() { printf '\033[1;34m==>\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }

kernel_key() {
  local extra=""
  if [ -n "${LUMEN_KERNEL_GIT:-}" ]; then
    local ref="${LUMEN_KERNEL_REF:-HEAD}" c
    c="$(git ls-remote "$LUMEN_KERNEL_GIT" "$ref" 2>/dev/null | awk 'NR == 1 { print $1 }')"
    [ -n "$c" ] || die "Couldn't find $ref in $LUMEN_KERNEL_GIT."
    extra="git $LUMEN_KERNEL_GIT $ref $c"
  fi
  # file names and contents, in a fixed order; build leftovers (src/, pkg/, packages) don't count
  { cd "$KDIR" && find . -type f ! -path './src/*' ! -path './pkg/*' ! -name '*.pkg.tar*' -print0 | sort -z \
      | xargs -0 sha256sum; echo "$extra"; } | sha256sum | cut -c1-16
}

if [ "${1:-}" = --key ]; then kernel_key; exit 0; fi
OUT="${1:?usage: tools/build-kernel.sh OUTDIR [--rebuild] | --key}"
REBUILD=0; [ "${2:-}" = --rebuild ] && REBUILD=1
[ "$(id -u)" -ne 0 ] || die "Run this as a normal user (makepkg refuses root)."
mkdir -p "$OUT" "$CACHE"
# one kernel build at a time (build.sh, publish-repo.sh): they share the work folder and the cache
exec 8>"$CACHE/.lock"
if ! flock -n 8; then say "Another build of the kernel is running: waiting for it…"; flock 8; fi
KEY="$(kernel_key)"
HIT="$CACHE/$KEY"

if ! ((REBUILD)) && ls "$HIT"/linux-lumen-*.pkg.tar.zst >/dev/null 2>&1; then
  say "Lumen's kernel hasn't changed ($KEY): using the packages built before."
else
  say "Building Lumen's kernel ($KEY). This takes a while (30 to 60 minutes from scratch)…"
  # what compiling it needs (makepkg -d below doesn't install anything itself)
  mapfile -t MAKEDEPS < <(cd "$KDIR" && makepkg --printsrcinfo | awk '$1 == "makedepends" { print $3 }')
  mapfile -t MISSING < <(pacman -T "${MAKEDEPS[@]}" || true)
  if [ "${#MISSING[@]}" -gt 0 ]; then
    say "Installing what building the kernel needs: ${MISSING[*]}"
    sudo pacman -S --needed --noconfirm --asdeps "${MISSING[@]}"
  fi
  # the source is signed by Linus Torvalds / Greg Kroah-Hartman, Arch's patch by its maintainer: their keys are in
  # keys/pgp; a keyring of the build's own, so nothing is added to yours
  export GNUPGHOME="$HERE/cache/kernel-gnupg"
  mkdir -p "$GNUPGHOME"; chmod 700 "$GNUPGHOME"
  gpg --batch --quiet --import "$KDIR"/keys/pgp/*.asc 2>/dev/null
  if command -v ccache >/dev/null && [ -d /usr/lib/ccache/bin ]; then
    export PATH="/usr/lib/ccache/bin:$PATH" CCACHE_MAXSIZE="${CCACHE_MAXSIZE:-20G}"
    # kept in ccache's own settings too, so its other uses (ccache -s, cleanups) don't shrink it back to 5 GB
    ccache -M "$CCACHE_MAXSIZE" >/dev/null 2>&1 || true
    say "Using ccache ($(ccache -k cache_dir 2>/dev/null || echo ~/.cache/ccache))."
  fi
  export MAKEFLAGS="${MAKEFLAGS:--j$(nproc)}"
  TMP="$CACHE/.new-$KEY"
  rm -rf "$TMP" "$WORK"; mkdir -p "$TMP" "$WORK" "$SRCDEST_DIR"
  ( cd "$KDIR" && BUILDDIR="$WORK" SRCDEST="$SRCDEST_DIR" PKGDEST="$TMP" makepkg -f -d --cleanbuild --noconfirm ) >&2  # stdout is only the key
  rm -rf "$HIT"; mv "$TMP" "$HIT"
  # the kernel's build tree is ~20 GB: not kept (ccache has what makes the next build quick)
  rm -rf "$WORK"
  # keep the two newest builds, so going back to the previous kernel is instant too
  ls -1dt "$CACHE"/*/ 2>/dev/null | tail -n +3 | while read -r d; do rm -rf "$d"; done
fi

rm -f "$OUT"/linux-lumen-*.pkg.tar.zst "$OUT"/linux-lumen-headers-*.pkg.tar.zst
cp "$HIT"/*.pkg.tar.zst "$OUT/"
ls -1 "$HIT" | sed 's/^/    /' >&2
echo "$KEY"
