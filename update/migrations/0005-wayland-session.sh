#!/bin/bash
# LiquidDesktop is now a Wayland session (its own compositor, liquid-compositor) instead of X11 with picom.
#  - Automatic login: /etc/greetd/config.toml started the session with startx. It now goes through
#    /usr/lib/lumen/liquid-desktop-autologin, which starts the Wayland session (and still startx while an older,
#    X11 LiquidDesktop is installed, so the order the packages update in doesn't matter).
#  - The login screen: started the way LiquidDesktop's own config does (liquid-desktop-greeter --cage).
#  - Keyboard layout: Wayland doesn't read /etc/X11/xorg.conf.d/00-keyboard.conf; the compositor and the login screen
#    read XKB_DEFAULT_LAYOUT / XKB_DEFAULT_VARIANT, added to /etc/environment from that file.
#  - picom isn't used any more: removed when nothing else needs it.
set -euo pipefail

G=/etc/greetd/config.toml
if [ -f "$G" ]; then
  cp -a "$G" "$G.before-wayland"
  sed -i \
    -e 's|^command = "env XDG_SESSION_TYPE=x11 XDG_SESSION_DESKTOP=liquid-desktop XDG_CURRENT_DESKTOP=LiquidDesktop LIQUID_SKIP_LOGIN=1 startx /usr/bin/liquid-desktop-session -- vt1 -keeptty"$|command = "env LIQUID_SKIP_LOGIN=1 /usr/lib/lumen/liquid-desktop-autologin"|' \
    -e 's|^command = "env WLR_NO_HARDWARE_CURSORS=1 cage -s -d -- /usr/bin/liquid-desktop-greeter"$|command = "env WLR_NO_HARDWARE_CURSORS=1 /usr/bin/liquid-desktop-greeter --cage"|' \
    "$G"
  if cmp -s "$G" "$G.before-wayland"; then rm -f "$G.before-wayland"
  else echo "Login: $G now starts LiquidDesktop's Wayland session (the old file is $G.before-wayland)."; fi
  grep -q 'startx' "$G" && echo "Note: $G still has a startx line of your own; LiquidDesktop is a Wayland session now."
fi

K=/etc/X11/xorg.conf.d/00-keyboard.conf
E=/etc/environment
if [ -f "$K" ] && ! grep -q '^XKB_DEFAULT_LAYOUT=' "$E" 2>/dev/null; then
  layout="$(sed -n 's/^[[:space:]]*Option[[:space:]]*"XkbLayout"[[:space:]]*"\([^"]*\)".*/\1/p' "$K" | head -1)"
  variant="$(sed -n 's/^[[:space:]]*Option[[:space:]]*"XkbVariant"[[:space:]]*"\([^"]*\)".*/\1/p' "$K" | head -1)"
  if [[ "$layout" =~ ^[a-z0-9_,-]+$ ]]; then
    touch "$E"
    printf 'XKB_DEFAULT_LAYOUT=%s\n' "$layout" >>"$E"
    [[ "$variant" =~ ^[a-zA-Z0-9_,-]+$ ]] && printf 'XKB_DEFAULT_VARIANT=%s\n' "$variant" >>"$E"
    echo "Keyboard: $layout${variant:+ ($variant)} for the Wayland session."
  fi
fi

if pacman -Q picom >/dev/null 2>&1 && [ "$(pacman -Qi picom | sed -n 's/^Required By *: //p')" = None ]; then
  pacman -Rns --noconfirm picom >/dev/null && echo "Removed picom (LiquidDesktop has its own compositor now)."
fi
exit 0
