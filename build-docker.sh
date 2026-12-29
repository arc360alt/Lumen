#!/usr/bin/env bash
# Build the Lumen ISO on any Linux distribution (Void, Debian, Fedora…) inside an Arch Linux container.
#
#   ./build-docker.sh                  the same as ./build.sh, in the container: out/lumen-<date>-x86_64.iso
#   ./build-docker.sh --fast           quicker build for testing: lighter squashfs compression (slightly bigger ISO)
#   ./build-docker.sh --clean          remove build/ first (Lumen's kernel stays cached, in cache/)
#   ./build-docker.sh --rebuild-kernel build Lumen's kernel again, even if it hasn't changed
#   ./build-docker.sh --packages-only  stop before mkarchiso
#   ./build-docker.sh --rebuild-image  rebuild the Arch build environment first (it's also rebuilt when older than 7 days)
#   ./build-docker.sh --shell          open a shell in the build environment instead
#
# A container shares your kernel, so the build runs at full native speed: no VM. The package cache (pacman) and the
# npm/Electron downloads are kept in Docker volumes (lumen-pacman-cache, lumen-user-cache) between builds, so only
# what changed is downloaded again. Remove them with:  docker volume rm lumen-pacman-cache lumen-user-cache
#
# Needs: Docker (Void: sudo xbps-install -S docker && sudo ln -s /etc/sv/docker /var/service/, and be in the docker
# group), or Podman with CONTAINER=podman (run as root, e.g. sudo -E: mkarchiso needs a privileged container).
# LIQUID_REPO, LIQUID_BRANCH, LIQUID_OPTDEPENDS_SKIP, LUMEN_KERNEL_GIT and LUMEN_KERNEL_REF are passed on to build.sh.
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
ENGINE="${CONTAINER:-docker}"
IMAGE=lumen-builder
DOCKERFILE="$HERE/tools/container/Dockerfile"

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m==>\033[0m %s\n' "$*" >&2; exit 1; }

command -v "$ENGINE" >/dev/null || die "$ENGINE isn't installed (Void: sudo xbps-install -S docker)."
"$ENGINE" info >/dev/null 2>&1 || die "Can't reach $ENGINE. Is the service running (sudo ln -s /etc/sv/docker /var/service/) and are you in the docker group?"

REBUILD=0 SHELL_ONLY=0 ARGS=()
for a in "$@"; do
  case "$a" in
    --rebuild-image) REBUILD=1 ;;
    --shell) SHELL_ONLY=1 ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) ARGS+=("$a") ;;
  esac
done

# ---------------------------------------------------------------- the build environment
# rebuilt when the Dockerfile or your UID changes, when asked, or once it's a week old (Arch is rolling)
UIDGID="$(id -u):$(id -g)"
WANT="$(sha256sum "$DOCKERFILE" | cut -c1-16)-${UIDGID/:/-}"
HAVE="$("$ENGINE" image inspect -f '{{ index .Config.Labels "lumen.builder" }}' "$IMAGE" 2>/dev/null || true)"
CREATED="$("$ENGINE" image inspect -f '{{ .Created }}' "$IMAGE" 2>/dev/null || true)"
AGE_DAYS=999
[ -n "$CREATED" ] && AGE_DAYS=$(( ( $(date +%s) - $(date -d "${CREATED%%.*}" +%s 2>/dev/null || echo 0) ) / 86400 ))
if ((REBUILD)) || [ "$HAVE" != "$WANT" ] || ((AGE_DAYS >= 7)); then
  say "Building the Arch Linux build environment ($IMAGE)…"
  "$ENGINE" build --pull -t "$IMAGE" --label "lumen.builder=$WANT" \
    --build-arg UID="$(id -u)" --build-arg GID="$(id -g)" -f "$DOCKERFILE" "$HERE/tools/container"
fi

# ---------------------------------------------------------------- run build.sh in it
# --privileged: mkarchiso mounts /proc, /sys and /dev into the new system while installing it
# the checkout is mounted at the same path, so paths in messages match yours
RUN=("$ENGINE" run --rm --privileged
  -v "$HERE:$HERE" -w "$HERE"
  -v lumen-pacman-cache:/var/cache/pacman/pkg
  -v lumen-user-cache:/home/builder/.cache
  -e npm_config_cache=/home/builder/.cache/npm
  -e CARGO_HOME=/home/builder/.cache/cargo
  -e LIQUID_REPO -e LIQUID_BRANCH -e LIQUID_OPTDEPENDS_SKIP -e LUMEN_KERNEL_GIT -e LUMEN_KERNEL_REF -e TERM)
[ -t 0 ] && [ -t 1 ] && RUN+=(-it)

if ((SHELL_ONLY)); then
  exec "${RUN[@]}" "$IMAGE" bash
fi
say "Building in the container: ./build.sh ${ARGS[*]}"
exec "${RUN[@]}" "$IMAGE" ./build.sh "${ARGS[@]}"
