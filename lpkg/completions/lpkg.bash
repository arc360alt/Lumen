# lpkg (Lumen's package manager): bash completions
_lpkg() {
  local cur="${COMP_WORDS[COMP_CWORD]}" cmd="${COMP_WORDS[1]:-}"
  if [ "$COMP_CWORD" -eq 1 ]; then
    COMPREPLY=($(compgen -W "install remove update search info list clean help --version" -- "$cur"))
    return
  fi
  case "$cur" in -*) COMPREPLY=($(compgen -W "--yes --repo --aur --flatpak" -- "$cur")); return ;; esac
  case "$cmd" in
    install|i|info) COMPREPLY=($(compgen -W "$(/usr/bin/pacman -Slq 2>/dev/null)" -- "$cur")) ;;
    remove|rm) COMPREPLY=($(compgen -W "$(/usr/bin/pacman -Qq 2>/dev/null; flatpak list --app --columns=application 2>/dev/null)" -- "$cur")) ;;
  esac
}
complete -F _lpkg lpkg
