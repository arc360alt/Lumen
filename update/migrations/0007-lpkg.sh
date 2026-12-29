#!/bin/bash
# lpkg, Lumen's package manager (lpkg/): one command for Arch's repositories, the AUR and Flathub. Computers
# installed before it existed get it here, from Lumen's package repository ([lumen]). It also puts a short notice
# about lpkg in front of pacman typed in a terminal (/usr/local/bin/pacman); pacman itself works as before.
# Until the repository has lpkg, nothing changes and this runs again with the next update (exit 75).
set -euo pipefail

if pacman -Q lpkg >/dev/null 2>&1; then echo "lpkg is already installed."; exit 0; fi
if ! pacman -Si lpkg >/dev/null 2>&1; then
  echo "lpkg isn't in a package repository this computer uses yet: it comes with a later update."
  exit 75
fi
if [ -e /usr/local/bin/pacman ] && ! pacman -Qo /usr/local/bin/pacman >/dev/null 2>&1; then
  # a file of your own where lpkg puts its link: kept, under another name
  mv /usr/local/bin/pacman /usr/local/bin/pacman.before-lpkg
  echo "Note: your /usr/local/bin/pacman is now /usr/local/bin/pacman.before-lpkg (lpkg puts its pacman link there)."
fi
pacman -S --noconfirm --needed lpkg
echo "lpkg $(pacman -Q lpkg | cut -d' ' -f2) is installed: try  lpkg help"
