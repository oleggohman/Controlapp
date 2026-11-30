#!/usr/bin/env bash
# Builds ControlPlaneApp in release mode and assembles an ad-hoc signed
# build/ControlPlane.app bundle. Prints the bundle path on success.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="ControlPlane"
PRODUCT="ControlPlaneApp"
APP_DIR="$ROOT/build/$APP_NAME.app"
PLIST="$ROOT/Resources/Info.plist"

cd "$ROOT"

plutil -lint "$PLIST" >/dev/null

swift build -c release --product "$PRODUCT"
BIN_DIR="$(swift build -c release --show-bin-path)"
BIN="$BIN_DIR/$PRODUCT"
if [[ ! -x "$BIN" ]]; then
    echo "error: built executable not found at $BIN" >&2
    exit 1
fi

# Assemble a fresh bundle (no .icns: the app uses an SF Symbol menu-bar icon).
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN" "$APP_DIR/Contents/MacOS/$PRODUCT"
cp "$PLIST" "$APP_DIR/Contents/Info.plist"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

# Ad-hoc signature; identity changes per build, so TCC grants may re-prompt.
codesign --force --sign - --timestamp=none "$APP_DIR"
codesign --verify --strict "$APP_DIR"

echo "$APP_DIR"
