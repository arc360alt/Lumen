# Lumen's kernel patches

Every `*.patch` file here is applied to the kernel source, in name order, after Arch Linux's patch
(`patch -Np1` from the top of the source tree). Name them so they sort: `0001-something.patch`, `0002-…`.

Make one from a kernel tree with `git format-patch`, or `diff -u`. A change here rebuilds the kernel at the next
`./build.sh`; also raise `pkgrel` in `../PKGBUILD`, so installed systems get the new build.
