#!/usr/bin/env bash
set -euo pipefail

# Render the app icon from icon.svg into every size Android and the web use.
# Needs rsvg-convert and ImageMagick. Run after changing icon.svg.

cd "$(dirname "$0")/.."
SVG=icon/icon.svg
BG="#121212"

png() { rsvg-convert -w "$2" -h "$2" "$SVG" -o "$1"; }

# A maskable icon may be cropped to a circle of 80% width, so the art is
# shrunk onto a plain background to keep it inside that safe zone.
maskable() {
  local inner=$(( $2 * 70 / 100 ))
  rsvg-convert -w "$inner" -h "$inner" "$SVG" \
    | magick - -background "$BG" -gravity center -extent "$2x$2" "$1"
}

png web/favicon.png              32
png web/icons/Icon-192.png       192
png web/icons/Icon-512.png       512
maskable web/icons/Icon-maskable-192.png 192
maskable web/icons/Icon-maskable-512.png 512

for d in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  png "android/app/src/main/res/mipmap-${d%%:*}/ic_launcher.png" "${d##*:}"
done

echo "Icons written."
