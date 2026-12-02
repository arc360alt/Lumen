#!/bin/bash
# fish is now the shell of Lumen's accounts (with the Starship prompt and fastfetch, /etc/fish/conf.d/lumen.fish).
# Accounts still on bash, Lumen's old default, switch to it; anyone who chose another shell (zsh…) keeps theirs.
# Back to bash: chsh -s /bin/bash
set -euo pipefail
[ -x /usr/bin/fish ] || { echo "fish isn't installed; skipped."; exit 0; }
grep -qx /usr/bin/fish /etc/shells || echo /usr/bin/fish >>/etc/shells
getent passwd | awk -F: '$3 >= 1000 && $3 < 60000 && ($7 == "/bin/bash" || $7 == "/usr/bin/bash") { print $1 }' \
  | while read -r u; do usermod -s /usr/bin/fish "$u" && echo "$u: fish"; done
