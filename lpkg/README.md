# lpkg: Lumen's package manager

One command for everything you can install on Lumen: **Arch's repositories** (through pacman), the **AUR**
(built on your computer with makepkg) and **Flathub** (through flatpak). Written in Rust.

```sh
lpkg install firefox            # from Arch's repositories when they have it, otherwise the AUR, otherwise Flathub
lpkg install flatpak/firefox    # choose the source: repo/NAME, aur/NAME, flatpak/NAME (or --repo/--aur/--flatpak)
lpkg install spotify            # not in the repositories: the AUR (lpkg shows what it builds and asks first)
lpkg remove firefox             # a package or a Flatpak app, with what nothing else needs any more
lpkg update                     # everything: pacman -Syu, AUR packages with newer versions, flatpak update
lpkg search video editor        # all three sources
lpkg info obs-studio
lpkg list                       # installed: on purpose from the repositories, from the AUR, Flatpak apps
lpkg clean                      # old package downloads, AUR build folders, unused Flatpak runtimes
```

`-y` / `--yes` answers every question with its default. lpkg asks for your password (sudo) when it needs it; run it
as yourself, not as root (AUR packages can't be built as root).

## The AUR

AUR packages are written by other users, not by Arch or Lumen. Before building, lpkg lists everything it will build
(an AUR package's own AUR dependencies included, in the order they have to be built), marks the ones that are out of
date or have no maintainer, and asks: **[Y]es / [n]o / [v]iew the PKGBUILDs**. Their build folders are in
`~/.cache/lpkg/aur/<name>` (`lpkg clean` removes them). Checks (`check()`) are skipped (`makepkg --nocheck`).

`lpkg update` updates AUR packages when the AUR has a newer version. VCS packages (`-git`…) are only rebuilt when
their AUR version goes up; reinstall one to get its newest commit: `lpkg install aur/NAME`.

## pacman

pacman works exactly as before. lpkg puts a link at `/usr/local/bin/pacman`, which comes before `/usr/bin/pacman`
on PATH (sudo's too). Typed in a terminal, pacman first shows a short notice:

```
lpkg  Lumen has its own package manager: lpkg installs from Arch's repositories, the AUR and Flathub.
      Next time, try:  lpkg install firefox
      (pacman works too: carrying on with pacman)
```

then runs as pacman, with the same arguments. Nothing waits for a key. The notice is on standard error and only when
that's a terminal, so scripts, Software Update, other package tools and apps that run pacman never see it (nor
anything that runs `/usr/bin/pacman`). `LPKG_NO_PACMAN_NOTICE=1` turns it off.

## Building

`build.sh` builds the package (`packaging/arch/PKGBUILD`) into the ISO's repository on every build. By hand:

```sh
cargo build --release      # target/release/lpkg
cargo test                 # the pacman → lpkg suggestions
cd packaging/arch && makepkg -f
```

Change the version in both `Cargo.toml` and `packaging/arch/PKGBUILD` (the package build checks they match).
Installed computers get new versions from Lumen's package repository (`tools/publish-repo.sh`).
