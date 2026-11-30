#!/usr/bin/env bash
# Sets CFBundleShortVersionString = X.Y.Z and CFBundleVersion = the next build number derived from the
# appcast published on origin/gh-pages (max sparkle:version + 1, or 1 when nothing is published).
# Refuses a version that is not newer than the latest published one. Commit the result before
# running scripts/release.sh.
#
# Usage: scripts/bump-version.sh X.Y.Z [--plist <path>]   (default plist: Resources/Info.plist)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=release-lib.sh
source "$ROOT/scripts/release-lib.sh"

usage() {
    echo "usage: $0 X.Y.Z [--plist <path>]" >&2
    exit 2
}

VERSION=""
PLIST="$ROOT/Resources/Info.plist"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --plist)
            [[ $# -ge 2 && -n "$2" ]] || usage
            PLIST="$2"
            shift 2
            ;;
        -*) usage ;;
        *)
            [[ -z "$VERSION" ]] || usage
            VERSION="$1"
            shift
            ;;
    esac
done
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
[[ -f "$PLIST" ]] || die "plist not found: $PLIST"
plutil -lint "$PLIST" >/dev/null || die "invalid plist: $PLIST"

trap release_cleanup EXIT
make_work_dir
FEED="$RELEASE_WORK_DIR/published-appcast.xml"
fetch_published_appcast "$FEED"
build_release_tool
BUILD="$(next_build "$FEED" "$VERSION")" || die "version $VERSION rejected (see ReleaseTool message above)"
[[ "$BUILD" =~ ^[0-9]+$ ]] || die "unexpected build number from ReleaseTool"

plutil -replace CFBundleShortVersionString -string "$VERSION" "$PLIST"
plutil -replace CFBundleVersion -string "$BUILD" "$PLIST"
plutil -lint "$PLIST" >/dev/null

echo "$PLIST: $(plist_value "$PLIST" CFBundleShortVersionString) ($(plist_value "$PLIST" CFBundleVersion))"
