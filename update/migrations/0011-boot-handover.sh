#!/bin/bash
# From the boot screen to the login screen without a flash (docs/boot.md): greetd's own unit (Lumen's
# /etc/systemd/system/greetd.service), no text console on tty1, the login screen ends the boot screen itself
# (LIQUID_PLYMOUTH=1), a quieter kernel and start-up menu. Plus the update units (docs/updates.md): looking for updates in the
# background, finishing an interrupted update at the next start-up.
set -euo pipefail
systemctl daemon-reload || true
# display-manager.service: Lumen's greetd unit, not the package's
if [ -f /etc/systemd/system/greetd.service ] && [ "$(readlink /etc/systemd/system/display-manager.service 2>/dev/null)" = /usr/lib/systemd/system/greetd.service ]; then
  ln -sfn /etc/systemd/system/greetd.service /etc/systemd/system/display-manager.service
fi
systemctl disable getty@tty1.service >/dev/null 2>&1 || true
# the login screen lines Lumen wrote (a greetd config of your own is left alone)
C=/etc/greetd/config.toml
if [ -f "$C" ] && grep -q '^command = "env WLR_NO_HARDWARE_CURSORS=1 XCURSOR_THEME=macOS-Tahoe XCURSOR_SIZE=48 /usr/bin/liquid-desktop-greeter --cage"$' "$C"; then
  cp -a "$C" "$C.before-0011"
  # the login screen in LiquidDesktop's compositor (--compositor; the greeter falls back to cage by itself)
  sed -i -e 's|^command = "env WLR_NO_HARDWARE_CURSORS=1 XCURSOR_THEME=macOS-Tahoe XCURSOR_SIZE=48 /usr/bin/liquid-desktop-greeter --cage"$|command = "env LIQUID_PLYMOUTH=1 LIBSEAT_BACKEND=logind WLR_NO_HARDWARE_CURSORS=1 XCURSOR_THEME=macOS-Tahoe XCURSOR_SIZE=48 /usr/bin/liquid-desktop-greeter --compositor"|' \
         -e 's|^command = "env LIQUID_SKIP_LOGIN=1 /usr/lib/lumen/liquid-desktop-autologin"$|command = "env LIQUID_PLYMOUTH=1 LIBSEAT_BACKEND=logind LIQUID_SKIP_LOGIN=1 /usr/lib/lumen/liquid-desktop-autologin"|' "$C"
fi
# the kernel command line the installer wrote (one you changed is left alone)
G=/etc/default/grub
if [ -f "$G" ] && grep -q '^GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash"$' "$G"; then
  cp -a "$G" "$G.before-0011"
  sed -i 's/^GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash"$/GRUB_CMDLINE_LINUX_DEFAULT="quiet splash loglevel=3 rd.udev.log_level=3 vt.global_cursor_default=0 systemd.show_status=auto"/' "$G"
fi
# the menu: hidden (Esc shows it) when Lumen is the only system and the settings are still Arch's own
if [ -f "$G" ] && grep -q '^GRUB_TIMEOUT=5$' "$G" && grep -q '^GRUB_TIMEOUT_STYLE=menu$' "$G" \
   && ! grep -q '^GRUB_DISABLE_OS_PROBER=false' "$G"; then
  [ -f "$G.before-0011" ] || cp -a "$G" "$G.before-0011"
  sed -i -e 's/^GRUB_TIMEOUT=5$/GRUB_TIMEOUT=3/' -e 's/^GRUB_TIMEOUT_STYLE=menu$/GRUB_TIMEOUT_STYLE=hidden/' "$G"
fi
systemctl enable lumen-update-refresh.timer lumen-update-resume.service >/dev/null 2>&1 || true
systemctl start lumen-update-refresh.timer >/dev/null 2>&1 || true
[ -d /boot/grub ] && grub-mkconfig -o /boot/grub/grub.cfg
# the boot screen's new images go into the start-up image
mkinitcpio -P
