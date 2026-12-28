# The Arch Linux build environment for Lumen, used by build-docker.sh so the ISO can be built on any Linux
# distribution (Void, Debian, Fedora…) at native speed: a container shares the host's kernel, nothing is emulated.
FROM archlinux:base-devel

# archiso + what build.sh needs, plus LiquidDesktop's build dependencies (build.sh installs any it adds later)
RUN pacman -Syu --noconfirm --needed \
      archiso git nodejs npm curl sudo \
      meson ninja glslang wayland-protocols wlroots0.20 wayland libxkbcommon libinput pixman libdrm mesa libxcb xcb-util-wm pkgconf \
 && pacman -Scc --noconfirm

# a normal user with the host user's UID/GID, so build/ and out/ stay owned by you; makepkg refuses to run as root
ARG UID=1000
ARG GID=1000
RUN (getent group "$GID" >/dev/null || groupadd -g "$GID" builder) \
 && useradd -m -u "$UID" -g "$GID" builder \
 && echo 'builder ALL=(ALL:ALL) NOPASSWD: ALL' >/etc/sudoers.d/builder \
 && mkdir -p /home/builder/.cache /home/builder/.npm \
 && chown -R "$UID:$GID" /home/builder

# makepkg: use every core, and compress the local packages quickly (they end up in the squashfs anyway)
RUN printf '%s\n' 'MAKEFLAGS="-j$(nproc)"' 'COMPRESSZST=(zstd -c -T0 -3 -)' >/etc/makepkg.conf.d/lumen.conf

USER builder
WORKDIR /home/builder
