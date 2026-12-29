#!/bin/bash
# Lumen has its own kernel now, linux-lumen (kernel/linux-lumen: Linux as Arch builds it, under Lumen's name, with
# Lumen's settings and patches). Computers installed before get it here, from Lumen's package repository ([lumen]):
#  - linux-lumen and linux-lumen-headers are installed; Arch's linux stays, as a second entry in the start-up menu
#  - NVIDIA's driver: nvidia-open (built only for Arch's kernel) becomes nvidia-open-dkms, built for every kernel
#    that has its headers (linux-lumen's) by DKMS
#  - the start-up menu (GRUB) is written again
# Until the repository has linux-lumen, nothing changes and this runs again with the next update (exit 75).
set -euo pipefail

if pacman -Q linux-lumen >/dev/null 2>&1; then echo "Lumen's kernel is already installed."; exit 0; fi
if ! pacman -Si linux-lumen >/dev/null 2>&1; then
  echo "Lumen's kernel isn't in a package repository this computer uses yet: staying on Arch's kernel for now."
  exit 75
fi

pacman -S --noconfirm --needed linux-lumen linux-lumen-headers
if pacman -Q nvidia-open >/dev/null 2>&1; then
  # the prebuilt modules go, the DKMS ones (the same driver version, from Arch) come; -dd: nvidia-utils stays
  pacman -Rdd --noconfirm nvidia-open
  pacman -S --noconfirm --needed nvidia-open-dkms
  echo "NVIDIA's driver: now built for Lumen's kernel by DKMS (nvidia-open-dkms)."
fi
if [ -x /usr/bin/grub-mkconfig ] && [ -f /boot/grub/grub.cfg ]; then
  grub-mkconfig -o /boot/grub/grub.cfg >/dev/null 2>&1 || echo "Note: couldn't write the start-up menu again (grub-mkconfig)."
fi
echo "Lumen's kernel ($(pacman -Q linux-lumen | cut -d' ' -f2)) is used from the next start; Arch's kernel is still in the start-up menu."
