#!/usr/bin/env bash
# Set up the key that signs Lumen: updates (git commits, release tags) and Lumen's packages ([lumen] repository).
#
#   tools/signing-key.sh <key id or e-mail>          use a GnuPG key you already have
#   tools/signing-key.sh --new "Name <e-mail>"       make a new one first (ed25519, no expiry)
#
# It exports the public key to iso/airootfs/usr/share/lumen/keys/<fingerprint>.asc and turns on signing for this
# repository (git config: user.signingkey, commit.gpgsign, tag.gpgsign). Commit and push the key file.
#
# What happens then: every Lumen computer that installs that commit has the key, and from then on (VERIFY=auto in
# /etc/lumen/update.conf) only installs updates signed by it. So from that commit on, every commit you push must be
# signed by you (git does that now). Commits made on github.com (web edits, "Merge pull request") are signed by
# GitHub's key, not yours: Lumen computers refuse them until a commit of yours is on top. Keep the private key safe:
# whoever has it can update every Lumen computer. Back it up: gpg --export-secret-keys --armor <fingerprint>
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
KEYS="$HERE/iso/airootfs/usr/share/lumen/keys"
die() { echo "signing-key: $*" >&2; exit 1; }
command -v gpg >/dev/null || die "gpg isn't installed (sudo pacman -S gnupg)."

if [ "${1:-}" = --new ]; then
  UID_="${2:?--new needs \"Name <e-mail>\"}"
  gpg --quick-gen-key "$UID_" ed25519 sign never
  ID="$UID_"
else
  ID="${1:?which key? (gpg --list-secret-keys shows yours), or --new \"Name <e-mail>\"}"
fi
FPR="$(gpg --with-colons --list-secret-keys "$ID" 2>/dev/null | awk -F: '$1 == "sec" { s = 1; next } s && $1 == "fpr" { print $10; exit }')"
[ -n "$FPR" ] || die "no secret key matches “$ID” (gpg --list-secret-keys)."

mkdir -p "$KEYS"
gpg --armor --export "$FPR" >"$KEYS/$FPR.asc"
git -C "$HERE" config user.signingkey "$FPR"
git -C "$HERE" config gpg.format openpgp
git -C "$HERE" config commit.gpgsign true
git -C "$HERE" config tag.gpgsign true
echo "Key $FPR:"
gpg --list-keys "$FPR" | sed 's/^/    /'
echo "Exported to ${KEYS#"$HERE"/}/$FPR.asc, and this repository now signs commits and tags with it."
echo "Next: git add ${KEYS#"$HERE"/} && git commit -m 'Add the Lumen signing key' && git push"
echo "For packages: LUMEN_SIGN_KEY=$FPR tools/publish-repo.sh"
