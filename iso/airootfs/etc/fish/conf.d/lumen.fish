# Lumen's shell setup for every user: the Starship prompt, and fastfetch when a terminal opens.
# Your own ~/.config/fish/config.fish runs after this, so it can change any of it.
#   The prompt's look: /etc/lumen/starship.toml. A ~/.config/starship.toml of your own replaces it.
#   No fastfetch:      set -U lumen_fastfetch off      (back on: set -e lumen_fastfetch)
#   Icons need a Nerd Font: 0xProto Nerd Font is installed and is the Terminal's default font.
status is-interactive; or return

# fastfetch is the greeting
set -g fish_greeting

# the text console (Ctrl+Alt+F2…) can't draw Nerd Font icons: fish's own prompt there
if command -q starship; and test "$TERM" != linux
    if not set -q STARSHIP_CONFIG; and not test -f ~/.config/starship.toml
        set -gx STARSHIP_CONFIG /etc/lumen/starship.toml
    end
    starship init fish | source
end

# once per terminal: not again in a shell started inside it (fish, tmux…)
if command -q fastfetch; and test "$lumen_fastfetch" != off; and not set -q LUMEN_FASTFETCH_SHOWN
    set -gx LUMEN_FASTFETCH_SHOWN 1
    fastfetch
end
