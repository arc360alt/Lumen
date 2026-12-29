# lpkg (Lumen's package manager): fish completions
set -l cmds install i remove rm update up search s info list ls clean help

complete -c lpkg -f
complete -c lpkg -n "not __fish_seen_subcommand_from $cmds" -a install -d 'Install (repositories, AUR, Flathub)'
complete -c lpkg -n "not __fish_seen_subcommand_from $cmds" -a remove -d 'Remove packages or apps'
complete -c lpkg -n "not __fish_seen_subcommand_from $cmds" -a update -d 'Update everything'
complete -c lpkg -n "not __fish_seen_subcommand_from $cmds" -a search -d 'Search all sources'
complete -c lpkg -n "not __fish_seen_subcommand_from $cmds" -a info -d 'Details of a package or app'
complete -c lpkg -n "not __fish_seen_subcommand_from $cmds" -a list -d "What's installed"
complete -c lpkg -n "not __fish_seen_subcommand_from $cmds" -a clean -d 'Free space'
complete -c lpkg -n "not __fish_seen_subcommand_from $cmds" -a help -d 'Help'

complete -c lpkg -s y -l yes -d "Don't ask"
complete -c lpkg -l repo -d "Only Arch's repositories"
complete -c lpkg -l aur -d 'Only the AUR'
complete -c lpkg -l flatpak -d 'Only Flathub'
complete -c lpkg -s V -l version -d "lpkg's version"

# names: repository packages to install, installed packages and apps to remove
complete -c lpkg -n "__fish_seen_subcommand_from install i info" -a "(/usr/bin/pacman -Slq 2>/dev/null)"
complete -c lpkg -n "__fish_seen_subcommand_from remove rm" -a "(/usr/bin/pacman -Qq 2>/dev/null; flatpak list --app --columns=application 2>/dev/null)"
