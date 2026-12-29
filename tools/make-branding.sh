#!/usr/bin/env bash
# Regenerates Lumen's boot-screen images and fastfetch logo from the Lumen logo (iso/airootfs/usr/share/pixmaps/lumen.svg).
# The results are checked in, so a normal build doesn't need this. Needs: rsvg-convert, ImageMagick (magick), python-pillow,
# and a LiquidDesktop checkout with its node_modules (LIQUIDDESKTOP_DIR, default ~/LiquidDesktop) for the wallpaper.
#
#   sh tools/make-branding.sh
set -euo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
SVG="$HERE/iso/airootfs/usr/share/pixmaps/lumen.svg"
PLY="$HERE/iso/airootfs/usr/share/plymouth/themes/lumen"
FF="$HERE/iso/airootfs/usr/share/lumen/fastfetch"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# ---- Plymouth: @1x and @2x (the theme picks one from the screen's size and scales it)
rsvg-convert -w 256 -h 256 "$SVG" -o "$PLY/logo@2x.png"
magick "$PLY/logo@2x.png" -resize 128x128 "$PLY/logo@1x.png"
for s in 1 2; do
  # the progress bar
  magick -size $((240 * s))x$((6 * s)) xc:none -fill 'rgba(255,255,255,0.22)' -draw "roundrectangle 0,0 $((240 * s - 1)),$((6 * s - 1)) $((3 * s)),$((3 * s))" "$PLY/track@${s}x.png"
  magick -size $((240 * s))x$((6 * s)) xc:none -fill 'rgba(255,255,255,1)'    -draw "roundrectangle 0,0 $((240 * s - 1)),$((6 * s - 1)) $((3 * s)),$((3 * s))" "$PLY/fill@${s}x.png"
  # the password field: the login screen's glass pill (LiquidDesktop renderer/css/greeter.css .g-field: 260x38,
  # white 18%, a 1px white 35% edge, a brighter top edge)
  W=$((260 * s)) H=$((38 * s)) r=$((19 * s))
  magick -size ${W}x${H} xc:none -fill 'rgba(255,255,255,0.18)' -stroke 'rgba(255,255,255,0.35)' -strokewidth "$s" \
    -draw "roundrectangle $((s / 2)),$((s / 2)) $((W - 1 - s / 2)),$((H - 1 - s / 2)) $r,$r" \
    \( -size ${W}x${H} xc:none -fill none -stroke 'rgba(255,255,255,0.25)' -strokewidth "$s" -draw "roundrectangle $s,$((s * 2)) $((W - 1 - s)),$((H - 1)) $r,$r" \) \
    -compose over -composite "$PLY/entry@${s}x.png"
  # its round "go" button (.g-go: 30px, white 25%, an arrow)
  magick -size $((30 * s))x$((30 * s)) xc:none -fill 'rgba(255,255,255,0.25)' -draw "circle $((15 * s)),$((15 * s)) $((15 * s)),0" \
    -fill none -stroke white -strokewidth $((s * 12 / 5)) -draw "polyline $((8 * s)),$((15 * s)) $((22 * s)),$((15 * s))" \
    -draw "polyline $((17 * s)),$((9 * s)) $((22 * s)),$((15 * s)) $((17 * s)),$((21 * s))" "$PLY/go@${s}x.png"
  magick -size $((8 * s))x$((8 * s)) xc:none -fill white -draw "circle $((4 * s)),$((4 * s)) $((4 * s)),$((s / 2))" "$PLY/bullet@${s}x.png"
done
# the login screen's wallpaper ("Alpine Lake" at night), drawn by LiquidDesktop's own code, per screen shape;
# 256 colours, dithered (the start-up image carries them: ~0.5 MB each instead of ~3.5 MB)
LDE="${LIQUIDDESKTOP_DIR:-$HOME/LiquidDesktop}"
ELECTRON="${ELECTRON:-$LDE/node_modules/electron/dist/electron}"
"$ELECTRON" --ozone-platform=headless --no-sandbox "$HERE/tools/render-wallpaper" "$LDE" "$TMP" \
  wall-16x9=1920x1080 wall-16x10=1920x1200 wall-3x2=1920x1280 wall-4x3=1600x1200
for f in "$TMP"/wall-*.png; do magick "$f" -dither FloydSteinberg -colors 256 -define png:compression-level=9 "PNG8:$PLY/$(basename "$f")"; done

# ---- fastfetch: the drop as text art, in the logo's three colours ($1 $2 $3) with the white highlight ($4)
sed -e 's#viewBox="0 0 100 100"#viewBox="15 5 70 94"#' -e 's#<path d="M30 64[^>]*/>##' "$SVG" >"$TMP/shape.svg"
sed -e 's#viewBox="0 0 100 100"#viewBox="15 5 70 94"#' -e 's#fill="url(\#lg[bh])"#fill="none"#g' "$SVG" >"$TMP/hl.svg"
rsvg-convert -w 420 -h 564 "$TMP/shape.svg" -o "$TMP/shape.png"
rsvg-convert -w 420 -h 564 "$TMP/hl.svg" -o "$TMP/hl.png"
python3 - "$TMP" 32 18 >"$FF/logo.txt" <<'PY'
import sys
from PIL import Image
d, W, H = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
shape = Image.open(f'{d}/shape.png').convert('RGBA').resize((W, H), Image.LANCZOS)
hl = Image.open(f'{d}/hl.png').convert('RGBA').resize((W, H), Image.LANCZOS)
for y in range(H):
    row, cur = '', None
    for x in range(W):
        a, h = shape.getpixel((x, y))[3], hl.getpixel((x, y))[3]
        if a < 90: ch, c = ' ', None
        elif h > 110: ch, c = 'o', '$4'
        else:
            t = (x / W + y / H) / 2
            c = '$1' if t < 0.42 else '$2' if t < 0.62 else '$3'
            ch = 'l' if a > 200 else '.'
        if c and c != cur: row += c; cur = c
        row += ch
    print(row.rstrip())
PY
echo "Updated $PLY and $FF/logo.txt"
