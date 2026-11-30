#!/usr/bin/env bash
# Regenerates Resources/AppIcon.icns from code: SnapshotTool renders the ten exact-pixel
# iconset PNGs (AppIconView in ControlAppUI), then iconutil packs them.
#
# Usage: scripts/make-icon.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/Resources/AppIcon.icns"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/make-icon.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
ICONSET="$WORK/AppIcon.iconset"

cd "$ROOT"
swift run SnapshotTool --app-icon "$ICONSET"

# Every PNG must have exactly the pixel size its iconset name implies.
for size in 16 32 128 256 512; do
    for scale in 1 2; do
        name="icon_${size}x${size}.png"
        [[ $scale == 2 ]] && name="icon_${size}x${size}@2x.png"
        edge=$((size * scale))
        file="$ICONSET/$name"
        width="$(sips -g pixelWidth "$file" | awk '/pixelWidth/ {print $2}')"
        height="$(sips -g pixelHeight "$file" | awk '/pixelHeight/ {print $2}')"
        if [[ "$width" != "$edge" || "$height" != "$edge" ]]; then
            echo "error: $name is ${width}x${height}, expected ${edge}x${edge}" >&2
            exit 1
        fi
    done
done

iconutil -c icns "$ICONSET" -o "$OUT"
echo "$OUT"
