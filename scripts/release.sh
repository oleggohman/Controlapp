#!/usr/bin/env bash
# Builds, signs (Developer ID + hardened runtime), notarizes, staples and publishes ControlApp X.Y.Z:
# GitHub Release vX.Y.Z with ControlApp-X.Y.Z.zip (Sparkle's enclosure) and ControlApp-X.Y.Z.dmg (the
# signed, notarized and stapled download), then the Sparkle appcast on the gh-pages branch.
#
# Usage: scripts/release.sh X.Y.Z [--dry-run] [--reuse-bundle] [--notes-file <file.md>]
#   --dry-run       build, sign, make the signed DMG and generate the appcast under build/release only:
#                   no notarization, no GitHub release, no gh-pages push. HEAD need not be origin/main.
#   --reuse-bundle  skip the build and ship build/release/ControlApp.app from the previous run after
#                   re-verifying its signature, team, runtime flag, version and source commit.
#   --notes-file    Markdown release notes (GitHub release body + embedded in the appcast item).
#                   Keep the file outside the work tree or under build/ (the tree must be clean).
#
# The codesign identity comes from $CODESIGN_IDENTITY or $AppleIDENTITY. Every Sparkle tool call uses
# the dedicated Keychain account "ControlApp". See docs/RELEASING.md.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=release-lib.sh
source "$ROOT/scripts/release-lib.sh"

usage() {
    echo "usage: $0 X.Y.Z [--dry-run] [--reuse-bundle] [--notes-file <file.md>]" >&2
    exit 2
}

VERSION=""
DRY_RUN=0
REUSE_BUNDLE=0
NOTES_FILE=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) DRY_RUN=1; shift ;;
        --reuse-bundle) REUSE_BUNDLE=1; shift ;;
        --notes-file)
            [[ $# -ge 2 && -n "$2" ]] || usage
            NOTES_FILE="$2"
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
if [[ -n "$NOTES_FILE" ]]; then
    [[ -f "$NOTES_FILE" ]] || die "notes file not found: $NOTES_FILE"
    NOTES_FILE="$(cd "$(dirname "$NOTES_FILE")" && pwd)/$(basename "$NOTES_FILE")"
fi

IDENTITY="${CODESIGN_IDENTITY:-${AppleIDENTITY:-}}"
[[ -n "$IDENTITY" ]] || die "set CODESIGN_IDENTITY or AppleIDENTITY to the Developer ID Application identity"

TAG="v$VERSION"
PLIST="$ROOT/Resources/Info.plist"
RELEASE_DIR="$ROOT/build/release"
APP="$RELEASE_DIR/ControlApp.app"
SOURCE_COMMIT_FILE="$RELEASE_DIR/source-commit"
ARCHIVES="$RELEASE_DIR/archives"
ZIP_NAME="ControlApp-$VERSION.zip"
ZIP="$ARCHIVES/$ZIP_NAME"
# Per-release prefix: generate_appcast applies it to new items only; published items keep their URLs.
DOWNLOAD_PREFIX="https://github.com/oleggohman/Controlapp/releases/download/$TAG/"
ASSET_URL="$DOWNLOAD_PREFIX$ZIP_NAME"
# The DMG lives next to the archives directory, never in it: generate_appcast would turn it into a feed item.
DMG_NAME="ControlApp-$VERSION.dmg"
DMG="$RELEASE_DIR/$DMG_NAME"
DMG_URL="$DOWNLOAD_PREFIX$DMG_NAME"
# Worktree the feed commit is prepared in (section 5).
FEED_WORKTREE="$ROOT/build/gh-pages"
# Empty until `gh release create` starts, "creating" while it runs, "1" from its success until the feed is pushed.
RELEASE_PUBLISHED=""

# EXIT trap (also runs when a signal ends the script). While the release is out but the feed is not, it keeps
# the prepared feed commit and says how to publish it, whatever ended the script.
release_exit() {
    if [[ -n "$RELEASE_PUBLISHED" && -n "$GH_PAGES_WORKTREE" ]]; then
        local worktree="$GH_PAGES_WORKTREE"
        # Keeps release_cleanup from removing the worktree.
        GH_PAGES_WORKTREE=""
        if [[ "$RELEASE_PUBLISHED" == "creating" ]]; then
            echo "Interrupted while creating the GitHub release $TAG; the appcast is NOT published." >&2
            echo "Check \`gh release view $TAG\`. If the release exists with $ZIP_NAME and $DMG_NAME, run the commands" >&2
            echo "below once both $ASSET_URL and $DMG_URL answer 200;" >&2
            echo "if not, delete the release and tag (docs/RELEASING.md) and run only the second." >&2
        else
            echo "The GitHub release $TAG exists; the appcast is NOT published. Once both $ASSET_URL" >&2
            echo "and $DMG_URL answer 200, run:" >&2
        fi
        echo "    git -C \"$worktree\" push origin HEAD:refs/heads/gh-pages" >&2
        echo "    git -C \"$ROOT\" worktree remove --force \"$worktree\"" >&2
        echo "Do not rerun this script for $VERSION while the tag exists. See docs/RELEASING.md." >&2
    fi
    release_cleanup
}

cd "$ROOT"
trap release_exit EXIT
make_work_dir

# --- 1. Guards -------------------------------------------------------------------------------------
[[ -z "$(git status --porcelain)" ]] || die "working tree is dirty; commit or stash first"
HEAD_SHA="$(git rev-parse HEAD)"
if [[ "$DRY_RUN" -eq 0 ]]; then
    git fetch --quiet origin +refs/heads/main:refs/remotes/origin/main || die "git fetch origin main failed"
    [[ "$HEAD_SHA" == "$(git rev-parse origin/main)" ]] || die "HEAD is not origin/main; release only from the pushed main commit"
else
    log "dry run: skipping the HEAD == origin/main check"
fi

TAG_LINES="$(git ls-remote --tags origin "refs/tags/$TAG")" || die "git ls-remote --tags origin failed"
[[ -z "$TAG_LINES" ]] || die "tag $TAG already exists on origin"

for tool in generate_appcast sign_update generate_keys; do
    [[ -x "$SPARKLE_BIN/$tool" ]] || die "Sparkle tool missing: $SPARKLE_BIN/$tool (run swift build first)"
done

FEED="$RELEASE_WORK_DIR/published-appcast.xml"
fetch_published_appcast "$FEED"
build_release_tool
EXPECTED_BUILD="$(next_build "$FEED" "$VERSION")" || die "version $VERSION rejected (see ReleaseTool message above)"
[[ "$EXPECTED_BUILD" =~ ^[0-9]+$ ]] || die "unexpected build number from ReleaseTool"

PLIST_VERSION="$(plist_value "$PLIST" CFBundleShortVersionString)"
PLIST_BUILD="$(plist_value "$PLIST" CFBundleVersion)"
if [[ "$PLIST_VERSION" != "$VERSION" || "$PLIST_BUILD" != "$EXPECTED_BUILD" ]]; then
    die "Info.plist is $PLIST_VERSION ($PLIST_BUILD), expected $VERSION ($EXPECTED_BUILD); run scripts/bump-version.sh $VERSION and commit"
fi
log "version $VERSION, build $EXPECTED_BUILD"

# The Keychain key must match the public key the app ships with, or installed copies reject the update.
KEYCHAIN_PUBLIC_KEY="$(timeout 120 "$SPARKLE_BIN/generate_keys" --account "$SPARKLE_ACCOUNT" -p)" \
    || die "generate_keys --account $SPARKLE_ACCOUNT -p failed (Keychain prompt? see docs/RELEASING.md)"
[[ "$KEYCHAIN_PUBLIC_KEY" == "$(plist_value "$PLIST" SUPublicEDKey)" ]] \
    || die "Keychain EdDSA key (account $SPARKLE_ACCOUNT) does not match SUPublicEDKey in Info.plist"

if [[ "$DRY_RUN" -eq 0 ]]; then
    [[ "$FEED_BRANCH_PRESENT" -eq 1 ]] || die "origin has no gh-pages branch; create the feed branch first (docs/RELEASING.md)"
    # A kept worktree whose feed commit never reached origin (an earlier release that failed after its GitHub
    # release was created): removing it would drop that item from the feed and hand out its build number again.
    if [[ -e "$FEED_WORKTREE/.git" ]]; then
        UNPUBLISHED="$(git -C "$FEED_WORKTREE" rev-list --count origin/gh-pages..HEAD)" \
            || die "cannot inspect $FEED_WORKTREE; remove it if it holds nothing to publish (docs/RELEASING.md)"
        [[ "$UNPUBLISHED" -eq 0 ]] \
            || die "$FEED_WORKTREE holds an unpublished feed commit from an earlier release; push or remove it first (docs/RELEASING.md)"
    fi
    gh auth status >/dev/null 2>&1 || die "gh is not authenticated"
    ensure_notary_profile
fi

# --- 2. Bundle -------------------------------------------------------------------------------------
verify_bundle() {
    [[ -d "$APP" ]] || die "bundle not found: $APP"
    codesign --verify --deep --strict --verbose=2 "$APP" || die "codesign --verify failed for $APP"
    local info
    info="$(codesign -dv --verbose=4 "$APP" 2>&1)" || die "codesign -dv failed for $APP"
    grep -q "^TeamIdentifier=$TEAM_ID\$" <<< "$info" || die "bundle is not signed by team $TEAM_ID"
    grep -q "^Authority=Developer ID Application: " <<< "$info" || die "bundle is not signed with a Developer ID Application identity"
    grep -Eq "^CodeDirectory .*flags=0x[0-9a-f]+\([^)]*runtime" <<< "$info" || die "bundle lacks the hardened runtime flag"
    local entitlements key
    entitlements="$(codesign -d --entitlements - --xml "$APP" 2>/dev/null)"
    for key in com.apple.security.automation.apple-events com.apple.security.personal-information.location; do
        [[ "$entitlements" == *"<key>$key</key>"* ]] || die "entitlement $key missing from the bundle signature"
    done
    local short build
    short="$(plist_value "$APP/Contents/Info.plist" CFBundleShortVersionString)"
    build="$(plist_value "$APP/Contents/Info.plist" CFBundleVersion)"
    [[ "$short" == "$VERSION" && "$build" == "$EXPECTED_BUILD" ]] \
        || die "bundle is $short ($build), expected $VERSION ($EXPECTED_BUILD)"
}

if [[ "$REUSE_BUNDLE" -eq 1 ]]; then
    log "reusing $APP (no rebuild)"
    [[ -f "$SOURCE_COMMIT_FILE" ]] || die "missing $SOURCE_COMMIT_FILE; run a dry run first"
    [[ "$(cat "$SOURCE_COMMIT_FILE")" == "$HEAD_SHA" ]] || die "bundle was built from another commit than HEAD"
    verify_bundle
else
    rm -rf "$RELEASE_DIR"
    mkdir -p "$RELEASE_DIR"
    "$ROOT/scripts/build-app.sh" --identity "$IDENTITY" >&2
    ditto "$ROOT/build/ControlApp.app" "$APP"
    echo "$HEAD_SHA" > "$SOURCE_COMMIT_FILE"
    verify_bundle
fi
log "bundle verified: Developer ID ($TEAM_ID), hardened runtime, entitlements, $VERSION ($EXPECTED_BUILD)"

# --- 3. Notarize, staple, archive, disk image -----------------------------------------------------
# notarize <file>: submits <file> (zip or DMG) to the notary service, waits and fails unless it is Accepted.
notarize() {
    local file="$1" json status id
    log "submitting $(basename "$file") to the notary service (waits for the result)"
    json="$(xcrun notarytool submit "$file" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json)" \
        || die "notarytool submit failed for $file: $json"
    status="$(plutil -extract status raw -o - - <<< "$json")" || die "cannot read notarytool status for $file"
    id="$(plutil -extract id raw -o - - <<< "$json" 2>/dev/null || true)"
    [[ "$status" == "Accepted" ]] \
        || die "notarization of $(basename "$file") $status (id $id); see: xcrun notarytool log $id --keychain-profile $NOTARY_PROFILE"
}

rm -rf "$ARCHIVES"
mkdir -p "$ARCHIVES"
if [[ "$DRY_RUN" -eq 0 ]]; then
    NOTARY_ZIP="$RELEASE_WORK_DIR/ControlApp-notarize.zip"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$NOTARY_ZIP"
    notarize "$NOTARY_ZIP"
    xcrun stapler staple "$APP" >&2
    xcrun stapler validate "$APP" >&2
    verify_bundle
fi
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

# Disk image from the (stapled) bundle: the app plus an /Applications symlink, compressed (UDZO), then signed
# with the Developer ID identity. Rebuilt every run, so --reuse-bundle never ships the dry run's unnotarized one.
rm -f "$DMG"
DMG_STAGING="$RELEASE_WORK_DIR/dmg"
mkdir -p "$DMG_STAGING"
ditto "$APP" "$DMG_STAGING/ControlApp.app"
ln -s /Applications "$DMG_STAGING/Applications"
# hdiutil sometimes fails with a transient "Resource busy"; retry a few times (it refuses an existing output file,
# so a partial image is removed before each attempt).
for attempt in 1 2 3; do
    rm -f "$DMG"
    if hdiutil create -volname "ControlApp $VERSION" -srcfolder "$DMG_STAGING" -format UDZO "$DMG" >&2; then
        break
    fi
    [[ "$attempt" -lt 3 ]] || die "hdiutil create failed for $DMG (3 attempts)"
    log "hdiutil create failed (attempt $attempt of 3); retrying in 2 s"
    sleep 2
done
codesign --force --timestamp --sign "$IDENTITY" "$DMG" >&2 || die "codesign failed for $DMG"
codesign --verify --strict --verbose=2 "$DMG" || die "codesign --verify failed for $DMG"
DMG_INFO="$(codesign -dv --verbose=4 "$DMG" 2>&1)" || die "codesign -dv failed for $DMG"
grep -q "^TeamIdentifier=$TEAM_ID\$" <<< "$DMG_INFO" || die "$DMG is not signed by team $TEAM_ID"
grep -q "^Authority=Developer ID Application: " <<< "$DMG_INFO" || die "$DMG is not signed with a Developer ID Application identity"
if [[ "$DRY_RUN" -eq 0 ]]; then
    notarize "$DMG"
    xcrun stapler staple "$DMG" >&2 || die "stapler staple failed for $DMG"
    xcrun stapler validate "$DMG" >&2 || die "stapler validate failed for $DMG"
    spctl -a -t open --context context:primary-signature -v "$DMG" >&2 || die "Gatekeeper (spctl) rejects $DMG"
fi
log "disk image ready: $DMG"

# --- 4. Appcast ------------------------------------------------------------------------------------
OLD_ITEMS=0
if [[ -s "$FEED" ]]; then
    cp "$FEED" "$ARCHIVES/appcast.xml"
    OLD_ITEMS="$(xmllint --xpath "count(//*[local-name()='item'])" "$FEED")"
fi
if [[ -n "$NOTES_FILE" ]]; then
    cp "$NOTES_FILE" "$ARCHIVES/ControlApp-$VERSION.md"
fi
# --maximum-versions 0 keeps every published item (their archives are not in the staging dir).
# --embed-release-notes puts the notes into the item's <description>; without it the item would link to
# ControlApp-X.Y.Z.md next to the feed, a file that is never published.
timeout 600 "$SPARKLE_BIN/generate_appcast" --account "$SPARKLE_ACCOUNT" \
    --download-url-prefix "$DOWNLOAD_PREFIX" --maximum-versions 0 --embed-release-notes "$ARCHIVES" >&2 \
    || die "generate_appcast failed (Keychain prompt? see docs/RELEASING.md)"

APPCAST="$ARCHIVES/appcast.xml"
[[ -f "$APPCAST" ]] || die "generate_appcast wrote no appcast.xml"
xpath() {
    xmllint --xpath "$1" "$APPCAST"
}
ITEM="//*[local-name()='item'][*[local-name()='version']='$EXPECTED_BUILD']"
ENCLOSURE="$ITEM/*[local-name()='enclosure']"
[[ "$(xpath "count($ITEM)")" == "1" ]] || die "appcast has no single item for build $EXPECTED_BUILD"
[[ "$(xpath "count(//*[local-name()='item'])")" == "$((OLD_ITEMS + 1))" ]] || die "appcast lost published items"
[[ "$(xpath "string($ITEM/*[local-name()='shortVersionString'])")" == "$VERSION" ]] || die "appcast item has the wrong shortVersionString"
[[ "$(xpath "string($ENCLOSURE/@url)")" == "$ASSET_URL" ]] || die "appcast enclosure url is not $ASSET_URL"
[[ "$(xpath "string($ENCLOSURE/@length)")" == "$(stat -f%z "$ZIP")" ]] || die "appcast enclosure length does not match the zip"
[[ "$(xpath "count($ITEM/*[local-name()='releaseNotesLink'])")" == "0" ]] || die "appcast item links to release notes that are not published"
if [[ -n "$NOTES_FILE" ]]; then
    [[ -n "$(xpath "string($ITEM/*[local-name()='description'])")" ]] || die "appcast item has no embedded release notes"
fi
ED_SIGNATURE="$(xpath "string($ENCLOSURE/@*[local-name()='edSignature'])")"
[[ -n "$ED_SIGNATURE" ]] || die "appcast enclosure has no sparkle:edSignature"
timeout 120 "$SPARKLE_BIN/sign_update" --account "$SPARKLE_ACCOUNT" --verify "$ZIP" "$ED_SIGNATURE" >&2 \
    || die "sign_update --verify failed for $ZIP"
cp "$APPCAST" "$RELEASE_DIR/appcast.xml"
log "appcast verified: build $EXPECTED_BUILD, $ASSET_URL, EdDSA signature ok ($OLD_ITEMS published item(s) kept)"

if [[ "$DRY_RUN" -eq 1 ]]; then
    log "dry run complete (nothing notarized, published or pushed)"
    echo "bundle:  $APP"
    echo "archive: $ZIP"
    echo "disk image: $DMG (signed, not notarized)"
    echo "appcast: $RELEASE_DIR/appcast.xml"
    exit 0
fi

# --- 5. Publish: GitHub release first, feed last (the feed never points at a missing asset) ---------
if [[ -n "$NOTES_FILE" ]]; then
    NOTES_ARGS=(--notes-file "$NOTES_FILE")
else
    NOTES_ARGS=(--notes "ControlApp $VERSION")
fi

# Everything that can fail locally happens before the release exists: the feed commit is prepared and the
# push rehearsed first, so only the asset check and the push itself follow the point of no return.
GH_PAGES_WORKTREE="$FEED_WORKTREE"
if [[ -e "$GH_PAGES_WORKTREE" ]]; then
    git worktree remove --force "$GH_PAGES_WORKTREE" 2>/dev/null || rm -rf "$GH_PAGES_WORKTREE"
fi
# Also clears the record of a worktree whose directory was deleted (e.g. with build/).
git worktree prune
git worktree add --quiet --detach "$GH_PAGES_WORKTREE" origin/gh-pages
cp "$RELEASE_DIR/appcast.xml" "$GH_PAGES_WORKTREE/appcast.xml"
git -C "$GH_PAGES_WORKTREE" add appcast.xml
git -C "$GH_PAGES_WORKTREE" commit --quiet -m "chore(appcast): publish ControlApp $VERSION"
git -C "$GH_PAGES_WORKTREE" push --dry-run origin HEAD:refs/heads/gh-pages >&2 \
    || die "gh-pages push rehearsal failed; nothing was released"

# Point of no return. From here until the push succeeds, any exit (a failure below, Ctrl-C, TERM, HUP) goes
# through release_exit, which keeps the prepared feed commit and prints the commands that publish it.
RELEASE_PUBLISHED="creating"
if ! gh release create "$TAG" "$ZIP" "$DMG" --target "$HEAD_SHA" --title "ControlApp $VERSION" "${NOTES_ARGS[@]}" >&2; then
    RELEASE_PUBLISHED=""
    die "gh release create failed; if the release or tag $TAG exists now, delete it before retrying (docs/RELEASING.md)"
fi
RELEASE_PUBLISHED=1

for url in "$ASSET_URL" "$DMG_URL"; do
    ASSET_STATUS=""
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        ASSET_STATUS="$(curl -sSIL --max-time 30 -o /dev/null -w '%{http_code}' "$url" || true)"
        [[ "$ASSET_STATUS" == "200" ]] && break
        sleep 3
    done
    [[ "$ASSET_STATUS" == "200" ]] || die "release asset $url returned $ASSET_STATUS"
done

# A plain push: it fails (instead of clobbering) if gh-pages moved since the fetch above.
git -C "$GH_PAGES_WORKTREE" push origin HEAD:refs/heads/gh-pages >&2 \
    || die "pushing gh-pages failed"
RELEASE_PUBLISHED=""
log "released ControlApp $VERSION: $ASSET_URL, $DMG_URL"
