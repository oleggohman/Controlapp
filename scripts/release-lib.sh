# Shared helpers for scripts/release.sh and scripts/bump-version.sh. Source it; do not run it.
# Expects ROOT (repository root) to be set by the caller. Never enable `set -x` around these
# helpers: they handle notary credentials.

SPARKLE_ACCOUNT="ControlApp"
NOTARY_PROFILE="ControlApp"
TEAM_ID="6QYNDF2363"
SPARKLE_BIN="$ROOT/.build/artifacts/sparkle/Sparkle/bin"

# Temporary state removed by release_cleanup (install it with `trap release_cleanup EXIT`).
RELEASE_WORK_DIR=""
NOTARY_KEY_TMP=""
GH_PAGES_WORKTREE=""

die() {
    echo "error: $*" >&2
    exit 1
}

log() {
    echo "==> $*" >&2
}

release_cleanup() {
    if [[ -n "$NOTARY_KEY_TMP" ]]; then
        rm -f "$NOTARY_KEY_TMP"
        NOTARY_KEY_TMP=""
    fi
    if [[ -n "$GH_PAGES_WORKTREE" && -d "$GH_PAGES_WORKTREE" ]]; then
        git -C "$ROOT" worktree remove --force "$GH_PAGES_WORKTREE" >/dev/null 2>&1 || true
        GH_PAGES_WORKTREE=""
    fi
    if [[ -n "$RELEASE_WORK_DIR" ]]; then
        rm -rf "$RELEASE_WORK_DIR"
        RELEASE_WORK_DIR=""
    fi
}

# Creates RELEASE_WORK_DIR (scratch space outside the repository).
make_work_dir() {
    RELEASE_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/controlapp-release.XXXXXX")"
}

# Builds the ReleaseTool CLI and sets RELEASE_TOOL to its path.
build_release_tool() {
    (cd "$ROOT" && swift build --product ReleaseTool >&2) || die "swift build --product ReleaseTool failed"
    RELEASE_TOOL="$(cd "$ROOT" && swift build --show-bin-path)/ReleaseTool"
    [[ -x "$RELEASE_TOOL" ]] || die "ReleaseTool not found at $RELEASE_TOOL"
}

# fetch_published_appcast <out-file>
# Writes the appcast published on origin/gh-pages to <out-file>; the file stays empty when nothing is
# published yet (no gh-pages branch, or no appcast.xml on it). Any git/network failure is fatal, so an
# unreachable remote never masquerades as an empty feed. Sets FEED_BRANCH_PRESENT=1/0.
fetch_published_appcast() {
    local out="$1" rc=0
    : > "$out"
    FEED_BRANCH_PRESENT=0
    git -C "$ROOT" ls-remote --exit-code --heads origin gh-pages >/dev/null || rc=$?
    case "$rc" in
        0) ;;
        2)
            log "origin has no gh-pages branch: empty feed"
            return 0
            ;;
        *) die "git ls-remote origin failed (exit $rc)" ;;
    esac
    FEED_BRANCH_PRESENT=1
    git -C "$ROOT" fetch --quiet origin +refs/heads/gh-pages:refs/remotes/origin/gh-pages \
        || die "git fetch origin gh-pages failed"
    git -C "$ROOT" rev-parse --verify --quiet "origin/gh-pages^{commit}" >/dev/null \
        || die "origin/gh-pages does not resolve after fetch"
    if git -C "$ROOT" cat-file -e "origin/gh-pages:appcast.xml" 2>/dev/null; then
        git -C "$ROOT" show "origin/gh-pages:appcast.xml" > "$out" || die "git show origin/gh-pages:appcast.xml failed"
    else
        log "origin/gh-pages has no appcast.xml: empty feed"
    fi
}

# next_build <appcast-file> <X.Y.Z>: prints the next CFBundleVersion; fails if the version is not newer.
next_build() {
    "$RELEASE_TOOL" next-build --appcast "$1" --version "$2"
}

# plist_value <plist> <key>
plist_value() {
    plutil -extract "$2" raw -o - "$1"
}

# Makes sure the notarytool keychain profile exists; creates it from the App Store Connect API key
# env vars (AppleStoreAPIKey = key id, AppleIssuerID, ApplePrivateKey = .p8 path or PEM contents).
# Values are never printed. PEM contents go to a mode-600 temp file removed right after use (and by
# release_cleanup on any exit).
ensure_notary_profile() {
    case $- in
        *x*) die "do not run with xtrace: it would print the notary key" ;;
    esac
    if xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
        log "notarytool profile '$NOTARY_PROFILE' found"
        return 0
    fi
    log "creating notarytool keychain profile '$NOTARY_PROFILE'"
    local name
    for name in ApplePrivateKey AppleStoreAPIKey AppleIssuerID; do
        [[ -n "${!name:-}" ]] || die "$name is not set"
    done
    local key_path
    if [[ -f "$ApplePrivateKey" ]]; then
        key_path="$ApplePrivateKey"
    elif [[ "$ApplePrivateKey" == *"BEGIN PRIVATE KEY"* ]]; then
        NOTARY_KEY_TMP="$(mktemp "${TMPDIR:-/tmp}/notary-key.XXXXXX")"
        chmod 600 "$NOTARY_KEY_TMP"
        if [[ "$ApplePrivateKey" == *$'\n'* ]]; then
            printf '%s\n' "$ApplePrivateKey" > "$NOTARY_KEY_TMP"
        else
            # Single-line value with literal "\n" separators.
            printf '%b\n' "$ApplePrivateKey" > "$NOTARY_KEY_TMP"
        fi
        key_path="$NOTARY_KEY_TMP"
    else
        die "ApplePrivateKey is neither a .p8 file path nor PEM key contents"
    fi
    local rc=0
    xcrun notarytool store-credentials "$NOTARY_PROFILE" \
        --key "$key_path" --key-id "$AppleStoreAPIKey" --issuer "$AppleIssuerID" </dev/null >&2 || rc=$?
    if [[ -n "$NOTARY_KEY_TMP" ]]; then
        rm -f "$NOTARY_KEY_TMP"
        NOTARY_KEY_TMP=""
    fi
    [[ "$rc" -eq 0 ]] || die "notarytool store-credentials failed (exit $rc)"
}
