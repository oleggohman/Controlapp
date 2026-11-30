#!/usr/bin/env bash
# Builds ControlApp in release mode and assembles build/ControlApp.app with the
# Sparkle framework embedded. Prints the bundle path on success.
#
# Usage: scripts/build-app.sh [--identity <codesign identity>]
# The identity may also come from $CODESIGN_IDENTITY. Default "-" signs ad-hoc
# (no hardened runtime, no timestamp); any other identity signs with the
# hardened runtime and a secure timestamp.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="ControlApp"
PRODUCT="ControlApp"
APP_DIR="$ROOT/build/$APP_NAME.app"
PLIST="$ROOT/Resources/Info.plist"
ENTITLEMENTS="$ROOT/Resources/ControlApp.entitlements"
# Regenerate with scripts/make-icon.sh; Info.plist names it via CFBundleIconFile.
ICON="$ROOT/Resources/AppIcon.icns"
IDENTITY="${CODESIGN_IDENTITY:--}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --identity)
            if [[ $# -lt 2 || -z "$2" ]]; then
                echo "error: --identity needs a value" >&2
                exit 2
            fi
            IDENTITY="$2"
            shift 2
            ;;
        *)
            echo "usage: $0 [--identity <codesign identity>]" >&2
            exit 2
            ;;
    esac
done

cd "$ROOT"

plutil -lint "$PLIST" "$ENTITLEMENTS" >/dev/null
ICON_FILE="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$PLIST")"
if [[ ! -f "$ICON" || "$ICON_FILE.icns" != "$(basename "$ICON")" ]]; then
    echo "error: app icon $ICON missing or not named by CFBundleIconFile ($ICON_FILE)" >&2
    exit 1
fi

swift build -c release --product "$PRODUCT"
BIN_DIR="$(swift build -c release --show-bin-path)"
BIN="$BIN_DIR/$PRODUCT"
if [[ ! -x "$BIN" ]]; then
    echo "error: built executable not found at $BIN" >&2
    exit 1
fi

# Sparkle.framework: SwiftPM copies it next to the binary; fall back to the
# resolved binary artifact.
SPARKLE_SRC="$BIN_DIR/Sparkle.framework"
if [[ ! -d "$SPARKLE_SRC" ]]; then
    SPARKLE_SRC="$ROOT/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
fi
if [[ ! -d "$SPARKLE_SRC" ]]; then
    echo "error: Sparkle.framework not found (looked in $BIN_DIR and .build/artifacts)" >&2
    exit 1
fi

# Assemble a fresh bundle.
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$APP_DIR/Contents/Frameworks"
cp "$BIN" "$APP_DIR/Contents/MacOS/$PRODUCT"
cp "$PLIST" "$APP_DIR/Contents/Info.plist"
cp "$ICON" "$APP_DIR/Contents/Resources/$ICON_FILE.icns"
printf 'APPL????' > "$APP_DIR/Contents/PkgInfo"

FRAMEWORK="$APP_DIR/Contents/Frameworks/Sparkle.framework"
ditto "$SPARKLE_SRC" "$FRAMEWORK"
# The XPC services are only needed by sandboxed apps; drop them and their
# top-level symlink so no dangling link is left in the bundle.
rm -rf "$FRAMEWORK/Versions/B/XPCServices" "$FRAMEWORK/XPCServices"

# Let the executable find the embedded framework.
EXE="$APP_DIR/Contents/MacOS/$PRODUCT"
RPATH="@executable_path/../Frameworks"
if ! otool -l "$EXE" | grep -q "path $RPATH "; then
    install_name_tool -add_rpath "$RPATH" "$EXE"
fi

# Sign inside-out (never --deep). Ad-hoc signing skips the hardened runtime:
# combined with ad-hoc it trips library validation.
if [[ "$IDENTITY" == "-" ]]; then
    SIGN_FLAGS=(--force --sign - --timestamp=none)
else
    SIGN_FLAGS=(--force --sign "$IDENTITY" -o runtime --timestamp)
fi
codesign "${SIGN_FLAGS[@]}" "$FRAMEWORK/Versions/B/Autoupdate"
codesign "${SIGN_FLAGS[@]}" "$FRAMEWORK/Versions/B/Updater.app"
codesign "${SIGN_FLAGS[@]}" "$FRAMEWORK"
# Only the main app gets the entitlements (Apple Events, Location).
codesign "${SIGN_FLAGS[@]}" --entitlements "$ENTITLEMENTS" "$APP_DIR"

# Self-checks.
if ! otool -l "$EXE" | grep -q "path $RPATH "; then
    echo "error: rpath $RPATH missing from $EXE" >&2
    exit 1
fi
if ! otool -L "$EXE" | grep -q "@rpath/Sparkle.framework/"; then
    echo "error: $EXE does not link @rpath/Sparkle.framework" >&2
    exit 1
fi
if [[ -e "$FRAMEWORK/Versions/B/XPCServices" || -L "$FRAMEWORK/XPCServices" ]]; then
    echo "error: Sparkle XPCServices still present" >&2
    exit 1
fi
if [[ ! -s "$APP_DIR/Contents/Resources/$ICON_FILE.icns" ]]; then
    echo "error: app icon $ICON_FILE.icns missing from the bundle" >&2
    exit 1
fi
codesign --verify --deep --strict "$APP_DIR"
SIGNED_ENTITLEMENTS="$(codesign -d --entitlements - --xml "$APP_DIR" 2>/dev/null)"
for key in com.apple.security.automation.apple-events com.apple.security.personal-information.location; do
    if [[ "$SIGNED_ENTITLEMENTS" != *"<key>$key</key>"* ]]; then
        echo "error: entitlement $key missing from the app signature" >&2
        exit 1
    fi
done

echo "$APP_DIR"
