#!/usr/bin/env bash
# Regenerates every platform icon from assets/brand/*.svg (needs rsvg-convert and ImageMagick 7).
set -euo pipefail
cd "$(dirname "$0")/.."
B=assets/brand
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

png() { rsvg-convert -w "$2" -h "$2" "$1" -o "$3"; }

# App-wide PNG (About dialog, Linux window icon).
png $B/icon.svg 256 $B/icon_256.png

# macOS
for s in 16 32 64 128 256 512 1024; do
  png $B/icon.svg $s macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$s.png
done

# Windows
for s in 16 24 32 48 64 256; do png $B/icon.svg $s "$tmp/w$s.png"; done
magick "$tmp"/w16.png "$tmp"/w24.png "$tmp"/w32.png "$tmp"/w48.png "$tmp"/w64.png "$tmp"/w256.png windows/runner/resources/app_icon.ico

# Android: legacy icons + adaptive (foreground in the 66 % safe zone, solid background, monochrome).
res=android/app/src/main/res
# Mark at 62.5 % of the 108 dp canvas (inside the 66 % safe zone), nudged up like on the desktop icon.
layer() { # svg size out
  local m; m=$(awk "BEGIN{print int($2*0.625)}")
  rsvg-convert -w "$m" -h "$m" "$1" -o "$tmp/m.png"
  magick "$tmp/m.png" -background none -gravity center -extent "$2x$2" -geometry +0-0 "$3"
}
for d in mdpi:1 hdpi:1.5 xhdpi:2 xxhdpi:3 xxxhdpi:4; do
  n=${d%%:*}; k=${d##*:}
  mkdir -p $res/mipmap-$n
  png $B/icon.svg "$(awk "BEGIN{print int(48*$k)}")" $res/mipmap-$n/ic_launcher.png
  layer $B/axolotl.svg "$(awk "BEGIN{print int(108*$k)}")" $res/mipmap-$n/ic_launcher_foreground.png
  layer $B/axolotl_mono.svg "$(awk "BEGIN{print int(108*$k)}")" $res/mipmap-$n/ic_launcher_monochrome.png
done
echo "Icons written."
