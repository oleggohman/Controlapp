#!/usr/bin/env bash
# Regenerates the README screenshots in docs/images/<scene>-<light|dark>.png.
# SnapshotTool renders each README scene offscreen in both appearances; any PNG over
# MAX_KB is downscaled with sips (built into macOS, no extra dependency) until it fits,
# and the light/dark pair of a scene is then brought to the same width.
# The rail shows "vX.Y.Z" of the version given (default: CFBundleShortVersionString of
# Resources/Info.plist), not the fixture's made-up version.
#
# Usage: scripts/readme-screenshots.sh [X.Y.Z]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/docs/images"
SCENES=(main-window-rules main-window-actions rule-editor-microphone contexts menu-bar)
MAX_KB=250
VERSION="${1:-$(plutil -extract CFBundleShortVersionString raw "$ROOT/Resources/Info.plist")}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "error: version must be X.Y.Z, got '$VERSION'" >&2; exit 1; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/readme-screenshots.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

width_of() { sips -g pixelWidth "$1" | awk '/pixelWidth/ {print $2}'; }

cd "$ROOT"
SNAPSHOT_VERSION_TEXT="v$VERSION" swift run SnapshotTool "${SCENES[@]}" --appearance both --out "$WORK"

mkdir -p "$OUT"
for scene in "${SCENES[@]}"; do
    for appearance in light dark; do
        file="$WORK/$scene-$appearance.png"
        [[ -s "$file" ]] || { echo "error: SnapshotTool did not write $scene-$appearance.png" >&2; exit 1; }
        # Shrink by 15% per step until the file is small enough (give up below 600 px wide).
        while (( $(stat -f %z "$file") > MAX_KB * 1024 )); do
            width="$(width_of "$file")"
            (( width > 600 )) || { echo "error: $scene-$appearance.png stays above ${MAX_KB} KB" >&2; exit 1; }
            sips --resampleWidth $(( width * 85 / 100 )) "$file" >/dev/null
        done
    done
    # Same pixel size for both appearances: scale the wider one down to the narrower.
    light="$WORK/$scene-light.png" dark="$WORK/$scene-dark.png"
    target="$(( $(width_of "$light") < $(width_of "$dark") ? $(width_of "$light") : $(width_of "$dark") ))"
    for file in "$light" "$dark"; do
        (( $(width_of "$file") == target )) || sips --resampleWidth "$target" "$file" >/dev/null
        name="$(basename "$file")"
        cp "$file" "$OUT/$name"
        echo "$name: $(width_of "$OUT/$name") px, $(( $(stat -f %z "$OUT/$name") / 1024 )) KB"
    done
done
