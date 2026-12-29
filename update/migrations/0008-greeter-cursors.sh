#!/bin/bash
# LiquidDesktop's default cursors are now macOS-Tahoe (in /usr/share/icons, part of liquid-desktop-git). The
# desktop picks them itself; the login screen (cage) only used the system's default cursor, so it gets the same
# theme here. Only the login-screen line Lumen wrote is changed; a line of your own stays as it is.
set -euo pipefail

G=/etc/greetd/config.toml
[ -f "$G" ] || exit 0
old='command = "env WLR_NO_HARDWARE_CURSORS=1 /usr/bin/liquid-desktop-greeter --cage"'
new='command = "env WLR_NO_HARDWARE_CURSORS=1 XCURSOR_THEME=macOS-Tahoe XCURSOR_SIZE=48 /usr/bin/liquid-desktop-greeter --cage"'
if grep -qxF "$old" "$G"; then
  cp -a "$G" "$G.before-cursors"
  sed -i "s|^${old}\$|${new}|" "$G"
  echo "Login screen: LiquidDesktop's cursors (macOS-Tahoe), like the desktop (the old file is $G.before-cursors)."
fi
exit 0
