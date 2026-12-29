#!/bin/bash
# The font cache copied from the live ISO could miss most fonts (the ISO's build gives every folder the same date, so
# fontconfig never noticed fonts installed after its first cache): the terminal's Nerd Font (0xProto, for the
# prompt's icons) showed as squares, and Noto and others were missing too. Rebuilt in full here; new ISOs build it
# correctly (iso/airootfs/etc/pacman.d/hooks/zzzz98-lumen-font-cache.hook).
set -euo pipefail
command -v fc-cache >/dev/null || exit 0
fc-cache -f -s
echo "Font cache rebuilt: $(fc-list | wc -l) fonts. Log out and back in (or restart apps) to see them everywhere."
