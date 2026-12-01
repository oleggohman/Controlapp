#!/usr/bin/env bash
# Regenerates the README screenshots in docs/images/<scene>-<light|dark>.png.
# SnapshotTool renders each README scene offscreen in both appearances; any PNG over
# MAX_KB is downscaled with sips (built into macOS, no extra dependency) until it fits.
#
# Usage: scripts/readme-screenshots.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/docs/images"
SCENES=(main-window-rules main-window-actions rule-editor-microphone contexts menu-bar)
MAX_KB=250
WORK="$(mktemp -d "${TMPDIR:-/tmp}/readme-screenshots.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

cd "$ROOT"
swift run SnapshotTool "${SCENES[@]}" --appearance both --out "$WORK"

mkdir -p "$OUT"
for scene in "${SCENES[@]}"; do
    for appearance in light dark; do
        name="$scene-$appearance.png"
        file="$WORK/$name"
        [[ -s "$file" ]] || { echo "error: SnapshotTool did not write $name" >&2; exit 1; }
        # Shrink by 15% per step until the file is small enough (give up below 600 px wide).
        while (( $(stat -f %z "$file") > MAX_KB * 1024 )); do
            width="$(sips -g pixelWidth "$file" | awk '/pixelWidth/ {print $2}')"
            (( width > 600 )) || { echo "error: $name stays above ${MAX_KB} KB" >&2; exit 1; }
            sips --resampleWidth $(( width * 85 / 100 )) "$file" >/dev/null
        done
        cp "$file" "$OUT/$name"
        echo "$name: $(( $(stat -f %z "$OUT/$name") / 1024 )) KB"
    done
done
