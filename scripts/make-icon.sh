#!/bin/sh
# Regenerates Timespent.icns.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
swift scripts/render-icon.swift "$tmp/icon.png"
mkdir "$tmp/icon.iconset"
for size in 16 32 128 256 512; do
    sips -z $size $size "$tmp/icon.png" --out "$tmp/icon.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z $((size * 2)) $((size * 2)) "$tmp/icon.png" --out "$tmp/icon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$tmp/icon.iconset" -o Timespent.icns
cp "$tmp/icon.png" "${1:-/dev/null}"
rm -r "$tmp"
