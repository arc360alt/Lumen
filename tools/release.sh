#!/usr/bin/env bash
# Make a Lumen release: a signed tag v<YYYY.MM.DD>[.N] on the current commit, pushed to GitHub.
#
#   tools/release.sh ["what's in it"]
#
# Computers with CHANNEL=release in /etc/lumen/update.conf only update to these tags (CHANNEL=branch, the default,
# follows every commit on BRANCH). The tag is signed with your key (tools/signing-key.sh), which they check.
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
cd "$HERE"
[ -z "$(git status --porcelain)" ] || { echo "release: commit your changes first." >&2; exit 1; }
git config user.signingkey >/dev/null || { echo "release: no signing key; run tools/signing-key.sh first." >&2; exit 1; }
base="v$(date +%Y.%m.%d)"; tag="$base"; n=1
while git rev-parse -q --verify "refs/tags/$tag" >/dev/null; do n=$((n + 1)); tag="$base.$n"; done
git tag -s "$tag" -m "${1:-Lumen $tag}"
git push origin "$tag"
echo "Released $tag ($(git rev-parse --short HEAD))."
