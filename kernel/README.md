# Lumen's kernel: linux-lumen

`linux-lumen` is Linux as Arch Linux builds it (the same source, Arch's patch and Arch's configuration), under
Lumen's own name, with Lumen's settings and patches on top. `uname -r` shows it: `7.3.11-arch1-2-lumen`.

It calls itself Lumen where people read it: the boot log's first line and `/proc/version` say `Lumen version …`
([patches/0001-lumen-name.patch](linux-lumen/patches/0001-lumen-name.patch)), `uname -v` says `#1 Lumen SMP …`,
and fastfetch shows `Kernel  Lumen 7.3.11-…`. `uname -s` (the name programs check) stays `Linux`: autotools
(`config.guess`), CMake, Meson and many install scripts only know that name, so changing it would break building
software, AUR packages included.

| | |
|---|---|
| [linux-lumen/PKGBUILD](linux-lumen/PKGBUILD) | how it's built: Arch's `linux` package, renamed, without the documentation package |
| [linux-lumen/lumen.config](linux-lumen/lumen.config) | Lumen's kernel settings, merged over Arch's `config.x86_64` |
| [linux-lumen/patches/](linux-lumen/patches/) | Lumen's patches, applied after Arch's |
| [linux-lumen/config.x86_64](linux-lumen/config.x86_64) | Arch's configuration, as it is (`tools/sync-kernel.sh` updates it) |

**Building.** `./build.sh` (or `./build-docker.sh`) builds it with `tools/build-kernel.sh`, but only when something
in `linux-lumen/` changed (or the kernel source does, with your own tree): otherwise the packages from the last
build are used again, from `cache/kernel/`. A build from scratch takes about 30 to 60 minutes; with ccache (in the
Docker build environment), a build after a small change is much quicker. `./build.sh --rebuild-kernel` builds it
again anyway.

**A newer kernel.** `tools/sync-kernel.sh` takes the version, checksums and configuration of Arch Linux's newest
`linux` package. Commit the result; the next build makes it.

**Your own kernel tree** (a fork of Linux on GitHub, say): `LUMEN_KERNEL_GIT=https://github.com/you/linux.git
LUMEN_KERNEL_REF=lumen ./build.sh`. It's built from that branch as it is (Arch's patch isn't applied, `lumen.config`
and `patches/` are), and rebuilt when the branch moves.

**NVIDIA's driver** is built for this kernel by DKMS (`nvidia-open-dkms`, with `linux-lumen-headers`), when the ISO
is built and again by itself after every kernel or driver update.

**Installed systems** get `linux-lumen` and its updates from Lumen's package repository (`[lumen]`,
`tools/publish-repo.sh`). Until that repository is published, they keep Arch's kernel; Software Update switches them
over by itself once it can (`update/migrations/0006-lumen-kernel.sh`).
