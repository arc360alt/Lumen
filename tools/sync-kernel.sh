#!/usr/bin/env bash
# Bring Lumen's kernel (kernel/linux-lumen) up to Arch Linux's newest linux package: its version, checksums,
# configuration (config.x86_64) and signing keys. Lumen's own settings (lumen.config) and patches stay.
#
#   tools/sync-kernel.sh            the newest version in Arch's packaging repository
#   tools/sync-kernel.sh 7.3.12.arch1-1   a particular one (a tag of Arch's linux package)
#
# pkgrel goes back to 1 for a new kernel version, and up by one when only Arch rebuilt the same version.
# Then: look at `git diff kernel/`, commit, and build (./build.sh builds the kernel again).
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
K="$HERE/kernel/linux-lumen"
ARCH_GIT=https://gitlab.archlinux.org/archlinux/packaging/packages/linux.git
say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
say "Fetching Arch Linux's linux package${1:+ ($1)}…"
git clone -q --depth 1 ${1:+--branch "$1"} "$ARCH_GIT" "$T/linux" || die "Couldn't fetch it."

# Arch's values, read from its PKGBUILD (in a subshell: only variables come out)
read_arch() {
  ( startdir="$T/linux"; CARCH=x86_64
    # shellcheck disable=SC1091
    source "$T/linux/PKGBUILD" >/dev/null 2>&1
    printf 'A_VER=%q\nA_REL=%q\n' "$pkgver" "$pkgrel"
    printf 'A_B2=('; printf ' %q' "${b2sums[@]}"; printf ' )\n'
    printf 'A_SHA=('; printf ' %q' "${sha256sums[@]}"; printf ' )\n' )
}
eval "$(read_arch)"
[ "${#A_B2[@]}" = 4 ] && [ "${#A_SHA[@]}" = 4 ] || die "Arch's PKGBUILD has a different layout now: update kernel/linux-lumen/PKGBUILD by hand."

OLD_VER="$(sed -n 's/^pkgver=//p' "$K/PKGBUILD")"
OLD_AREL="$(sed -n 's/^_archrel=//p' "$K/PKGBUILD")"
OLD_REL="$(sed -n 's/^pkgrel=//p' "$K/PKGBUILD")"
if [ "$A_VER" != "$OLD_VER" ]; then NEW_REL=1
elif [ "$A_REL" != "$OLD_AREL" ]; then NEW_REL=$((OLD_REL + 1))
else NEW_REL="$OLD_REL"; fi

block() {
  echo '# >>> synced from Arch Linux'"'"'s linux package by tools/sync-kernel.sh: don'"'"'t edit by hand'
  echo "pkgver=$A_VER"
  echo "_archrel=$A_REL"
  printf "_archsrc_b2=('%s'\n             '%s'\n             '%s'\n             '%s')\n" "${A_B2[@]}"
  printf "_archsrc_sha256=('%s'\n                 '%s'\n                 '%s'\n                 '%s')\n" "${A_SHA[@]}"
  echo '# <<< synced from Arch Linux'
}
block >"$T/block"
awk -v bf="$T/block" '
  /^# >>> synced from Arch Linux/ { while ((getline l < bf) > 0) print l; skip = 1; next }
  /^# <<< synced from Arch Linux/ { skip = 0; next }
  !skip' "$K/PKGBUILD" >"$T/PKGBUILD"
sed -i "s/^pkgrel=.*/pkgrel=$NEW_REL/" "$T/PKGBUILD"
cp "$T/PKGBUILD" "$K/PKGBUILD"
cp "$T/linux/config.x86_64" "$K/config.x86_64"
rm -rf "$K/keys/pgp"; mkdir -p "$K/keys"; cp -r "$T/linux/keys/pgp" "$K/keys/pgp"

if [ "$A_VER-$A_REL" = "$OLD_VER-$OLD_AREL" ]; then say "Already at Arch's $A_VER-$A_REL (the configuration was copied again)."
else say "linux-lumen: $OLD_VER-$OLD_REL → $A_VER-$NEW_REL (Arch's $A_VER-$A_REL)."; fi
echo "    Look at it:  git diff kernel/    then commit; the next ./build.sh builds the new kernel."
