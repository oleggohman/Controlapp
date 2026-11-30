# Sparkle auto-update, signed + notarized GitHub releases

## Overview
- Add in-app auto-update to ControlApp with Sparkle 2 (SPM).
- Behaviour (user decision): check daily in the background, show Sparkle's standard dialog and ask before installing;
  "Check for Updates…" in the menu bar; General pane toggles "Check for updates automatically" and
  "Install updates automatically" plus "Check Now".
- Distribution (user decision): each version = GitHub Release `vX.Y.Z` with `ControlApp-X.Y.Z.zip`;
  feed `https://oleggohman.github.io/Controlapp/appcast.xml` on GitHub Pages (`gh-pages` branch).
- Signing (user decision): Developer ID Application (team 6QYNDF2363) + hardened runtime + notarization + stapling;
  Sparkle EdDSA signature on every archive.
- Then: sign, notarize and release v1.0.0 to GitHub (user request).

## Context (from discovery)
- SwiftPM package `ControlApp` (macOS 15, Swift 6): ControlAppKit, ControlAppUI, ControlApp (exe), SnapshotTool, tests.
- `scripts/build-app.sh` assembles `build/ControlApp.app`, ad-hoc signed, no Frameworks dir.
- `Resources/Info.plist`: `me.ohlz.ControlApp`, version 2.0.0 (1), LSUIElement. Version is reset to **1.0.0 (1)**
  intentionally: nothing has been released yet. Update any README/test mentioning 2.0.0.
- The app needs hardened-runtime entitlements: AppleScript actions run `osascript` (Apple Events attributed to ControlApp),
  Wi-Fi SSID needs Location (CoreWLAN + CLLocationManager).
- Keychain: one "Developer ID Application: Oleg Gohman (6QYNDF2363)". Env vars AppleIDENTITY, ApplePrivateKey,
  AppleStoreAPIKey, AppleIssuerID set (values never printed/committed/logged). notarytool 1.1.4.
- GitHub repo oleggohman/Controlapp (public): `main` = 34285b3; no Pages, no releases.

## Branch / worktree
- Tasks 1–6 in a git worktree `.claude/worktrees/controlapp-sparkle` (gitignored path; moved from `.claude/worktrees/sparkle` after Task 1, see there) on branch `feat/sparkle-auto-update`
  forked from `feat/native-controlapp` (= origin/main 34285b3). `git worktree add` runs outside the sandbox.
- After Tasks 1–6: code review → fix → re-review (user's loop), then merge = push the branch to `origin/main`,
  then Trivy. Task 7 releases only from that pushed `main` commit (`gh release create --target <sha>`).

## Development Approach
- TDD for all Swift logic (Swift Testing, `swift test --no-parallel`, never parallel).
- Sparkle is a thin adapter (not unit-tested); app logic sits behind a fakeable protocol in ControlAppKit.
- Secrets: the EdDSA private key lives only in the login Keychain (Sparkle `generate_keys`). Only the public key goes
  into Info.plist. The notary API key is used via a keychain profile; if `ApplePrivateKey` holds key contents, it is
  written to a `mktemp` file (mode 600) and deleted in a `trap`.
- Keychain access by `codesign`, `generate_keys`, `notarytool` may need GUI "Allow" clicks and must run outside the
  sandbox — user-interaction point; agents report it instead of looping.
- Build/test need `dangerouslyDisableSandbox: true` (SwiftPM manifest sandbox).

## Testing Strategy
- Unit tests: updater settings model, menu item enablement, Info.plist Sparkle keys, entitlements file keys,
  version/build-number helper.
- Script self-checks: bundle layout (rpath, framework present, `codesign --verify --deep --strict`).
- `scripts/release.sh X.Y.Z --dry-run`: Developer ID signing + appcast generation without notarization/upload; verified
  with `codesign -dv` (runtime flag, team), `codesign --verify --deep --strict`, `sign_update --verify`.
- Snapshots: General pane Updates card; menu bar preview with "Check for Updates…".

## Solution Overview
- `Package.swift`: `.package(url: "https://github.com/sparkle-project/Sparkle", exact: <latest stable 2.x>)`, ControlApp target only.
- Bundle (`build-app.sh`, shared by release.sh): copy `$(swift build -c release --show-bin-path)/Sparkle.framework`
  (fallback `.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework`) with `ditto`
  into `Contents/Frameworks`; **delete `Sparkle.framework/Versions/B/XPCServices`** (not needed for a non-sandboxed app);
  `install_name_tool -add_rpath @executable_path/../Frameworks` on the binary before signing.
- Signing order (never `--deep`), each with `codesign -f -s "$IDENTITY" -o runtime --timestamp`:
  1. `Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate`
  2. `Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app`
  3. `Contents/Frameworks/Sparkle.framework`
  4. the app with `--entitlements Resources/ControlApp.entitlements`
  Dev path (`build-app.sh` default) signs ad-hoc (`-`) in the same order but WITHOUT `-o runtime` and with `--timestamp=none`
  (hardened runtime + ad-hoc trips library validation); only the Developer ID path adds `-o runtime --timestamp`.
- Entitlements `Resources/ControlApp.entitlements`: `com.apple.security.automation.apple-events` = true,
  `com.apple.security.personal-information.location` = true. Only the main app gets them.
- Kit: `UpdateController` protocol + `UpdatesSettingsModel` (@Observable); `NoUpdateController` for previews and for
  unbundled development runs (`swift run ControlApp`: no bundle identifier / `SUFeedURL`, decided by
  `UpdaterConfiguration.canStartUpdater`), so Sparkle's "Unable to Check For Updates" alert never shows there.
- App: `SparkleUpdateController` wrapping `SPUStandardUpdaterController(startingUpdater: true, updaterDelegate:, userDriverDelegate:)`;
  KVO callbacks hop to MainActor (`Task { @MainActor }` / `MainActor.assumeIsolated`); user driver delegate sets
  `supportsGentleScheduledUpdateReminders = true` (LSUIElement app).
- Gentle reminders (decision: do not steal focus): Sparkle still shows the alert of an update found by a scheduled check
  itself, behind other apps, except when it proposes immediate focus (a check that ends within 3 s of the updater's
  start, e.g. the overdue check at login): `standardUserDriverShouldHandleShowingScheduledUpdate(_:andInImmediateFocus:)`
  returns `!immediateFocus` (`UpdaterConfiguration.standardDriverShowsScheduledUpdate`), so Sparkle shows nothing then
  and the alert opens only when the user asks (menu item, notification click). The delegate (`standardUserDriverWillHandleShowingUpdate`, `!state.userInitiated`) records
  the version as `UpdateController.pendingUpdateVersion`, mirrored by `UpdatesSettingsModel`; while it is set the menu
  item reads "Update Available (x.y.z)…" (choosing it calls `checkForUpdates`, which brings the alert forward) and, once
  per found update and only if `Settings.notificationsEnabled`, the coordinator posts "ControlApp x.y.z is available"
  through its notifier. `standardUserDriverDidReceiveUserAttention` / `standardUserDriverWillFinishUpdateSession` clear it.
  The notification carries the category `UpdateNotification.category`; the app's `UNUserNotificationCenterDelegate`
  (`UpdateNotificationResponder`, set at launch in the bundle only) passes a click to
  `UpdatesSettingsModel.handleNotificationClick`, which calls `checkForUpdates` for that category, and lets that
  notification show as a banner while ControlApp is active.
- Sparkle tools: use `.build/artifacts/sparkle/Sparkle/bin/{generate_keys,sign_update,generate_appcast}` from the SPM
  artifact (version-matched). Only if absent: download the matching release tarball with pinned SHA-256 to `.tools/`.
- Versioning helper (pure, unit-tested, in ControlAppKit + a tiny CLI entry in SnapshotTool or a `ReleaseTool` exe):
  given published appcast items and requested X.Y.Z → CFBundleVersion = max(sparkle:version)+1 (1 if none);
  abort if X.Y.Z ≤ latest shortVersionString. Missing/empty feed → next build 1; a root element other than `<rss>`
  (HTML error page, Atom, plist) or an item without `sparkle:shortVersionString` fails closed. The feed is read from git
  (`git fetch origin gh-pages && git show origin/gh-pages:appcast.xml`; absent branch/file = empty feed), never over HTTP.
  The tag-exists check (`git ls-remote --tags origin vX.Y.Z`) lives in release.sh, keeping the helper pure.
- `scripts/release.sh X.Y.Z [--dry-run] [--reuse-bundle]` (`--reuse-bundle` notarizes/releases the exact bundle produced by the
  preceding dry-run after re-verifying its signature and version, so the manually tested build is the shipped one):
  1. refuse on dirty tree; require HEAD == origin/main (unless --dry-run); require Info.plist version == X.Y.Z and
     build == helper's next build (the bump is a separate committed step: `scripts/bump-version.sh X.Y.Z`, which uses the helper).
     Dry-run never modifies tracked files.
  2. build bundle (Developer ID, order above); `codesign --verify --deep --strict --verbose=2`.
  3. `ditto -c -k --sequesterRsrc --keepParent` zip → `notarytool submit --wait --keychain-profile ControlApp`
     (profile created if missing: `notarytool store-credentials ControlApp --key <p8> --key-id "$AppleStoreAPIKey" --issuer "$AppleIssuerID"`)
     → `stapler staple` → `stapler validate` → re-zip final `ControlApp-X.Y.Z.zip`. (dry-run: skip notarize/staple.)
  4. appcast: staging dir `build/release/archives/` = current `appcast.xml` from gh-pages + only the new zip
     (+ optional `ControlApp-X.Y.Z.md` release notes); `generate_appcast --download-url-prefix
     "https://github.com/oleggohman/Controlapp/releases/download/vX.Y.Z/" --embed-release-notes --account ControlApp
     build/release/archives` (signs with the dedicated Keychain key, account `ControlApp`; every Sparkle tool call passes
     `--account ControlApp`; the notes are embedded in the item's `<description>`, and the script fails if the item
     carries a `sparkle:releaseNotesLink`, which would point at a file that is never published);
     `sign_update --verify` as a check; copy back only `appcast.xml`.
  5. (not dry-run) prepare the feed commit in a temporary `build/gh-pages` worktree and rehearse the push
     (`git push --dry-run`) → `gh release create vX.Y.Z --target <sha> <zip> --notes …` → verify asset URL returns 200
     after redirect → push the prepared commit to gh-pages. Feed never points at a 404. If the asset check or the push
     fails, or a signal (INT/TERM/HUP) ends the script after `gh release create` started, the EXIT trap (`release_exit`,
     `RELEASE_PUBLISHED`) keeps the worktree and prints the push command to finish by hand (the run cannot be repeated:
     the tag exists). A later real run refuses to start (section 1 guard) while `build/gh-pages` still holds a commit
     that is not on `origin/gh-pages`, so a kept feed commit is never deleted silently.

## Implementation Steps

### Task 1: Sparkle embedded in the bundle
**Files:** Modify `Package.swift`, `scripts/build-app.sh`, `.gitignore` (`.claude/worktrees/`, `.tools/`, `build/`)
- [x] add Sparkle 2 (latest stable, exact) to the ControlApp target (pinned `exact: "2.10.1"`, latest stable on 2026-11-30; Package.resolved committed)
- [x] build-app.sh: copy framework (named source path + fallback), delete XPCServices, add rpath, sign inside-out (ad-hoc default; identity via env/arg), self-checks: `otool -l` rpath grep, `otool -L` shows `@rpath/Sparkle.framework`, `codesign --verify --deep --strict`
- [x] record whether `.build/artifacts/sparkle/Sparkle/bin/` exists (decides Task 4 tooling) — YES: `generate_appcast`, `generate_keys`, `sign_update`, `BinaryDelta` present → no `scripts/sparkle-tools.sh` needed
- [x] `swift build`, `swift test --no-parallel` pass; `scripts/build-app.sh` passes its self-checks (387 tests). Verified in an rsync copy (`$TMPDIR/ControlAppCheck`): the worktree dir name `sparkle` gave the root package the SwiftPM identity `sparkle`, colliding with the Sparkle dependency (`product 'Sparkle' ... not found in package 'Sparkle'`); symlinks don't help (realpath). ✅ Resolved: the worktree was moved to `.claude/worktrees/controlapp-sparkle`; `swift build` / `swift test` work there directly (398 tests in Task 2).

### Task 2: Update settings model (Kit, fakeable)
**Files:** Create `Sources/ControlAppKit/Updates/UpdateController.swift`, `Sources/ControlAppKit/ViewModels/UpdatesSettingsModel.swift`, `Tests/ControlAppKitTests/UpdatesSettingsModelTests.swift`
- [x] failing tests first (show red): toggles read/write through controller; "install automatically" disabled while auto-check off; Check Now enabled only when `canCheckForUpdates`; last-check text incl. never (red: `cannot find type 'UpdateController' in scope`)
- [x] implement protocol, model, `NoUpdateController` (protocol has `onChange` callback the adapter fires after KVO; model mirrors values and re-reads on it; writes to "install automatically" ignored while auto-check off; last-check text "Last checked: never" / "Last checked: Jan 15, 2027 at 08:00", en_US_POSIX, injectable time zone)
- [x] tests pass (11 new; full suite 398 tests passed)

### Task 3: Sparkle adapter + UI
**Files:** Create `Sources/ControlApp/SparkleUpdateController.swift`; Modify `ControlAppMain.swift`, `GeneralPane.swift`, `MenuBarContent.swift`, `MenuBarModel.swift`, `PreviewFixtures.swift`, `SnapshotTool/main.swift`, tests
- [x] failing MenuBarModel test for "Check for Updates…" enablement (red first) (red: `extra argument 'updates' in call`, `no member 'canCheckForUpdates'`)
- [x] SparkleUpdateController: SPUStandardUpdaterController, KVO → MainActor, gentle reminders delegate (one shared `UpdatesSettingsModel` in AppDelegate for the menu and the window, since `onChange` is a single slot)
- [x] General pane "Updates" CACard (two switches, last-checked caption, Check Now) — snapshot `general` rendered + viewed (light+dark; Check Now disabled because `NoUpdateController` never can check)
- [x] menu "Check for Updates…" (NSApp.activate first) — snapshot `menu-bar` rendered + viewed (item above "Open ControlApp…", disabled in preview)
- [x] build + tests pass (400 tests). Note: until Task 4 adds SUFeedURL/SUPublicEDKey, a bundle built now shows Sparkle's "updater failed to start" alert at launch — expected mid-plan.

### Task 4: Info.plist Sparkle keys, entitlements, EdDSA key
**Files:** Modify `Resources/Info.plist`, `Tests/ControlAppKitTests/InfoPlistTests.swift`; Create `Resources/ControlApp.entitlements`, `Tests/ControlAppKitTests/EntitlementsTests.swift`; Create `scripts/sparkle-tools.sh` only if SPM `bin/` is absent
- [x] failing tests first: plist has SUFeedURL, SUPublicEDKey (non-empty base64, 32 bytes), SUEnableAutomaticChecks=true, SUScheduledCheckInterval=86400, SUAutomaticallyUpdate=false, version 1.0.0 (1); entitlements file parses with both keys (red: 9 issues — entitlements file missing, version 2.0.0, SU* keys absent)
- [x] `generate_keys` (reuse existing Keychain key if present; `-p` to print public) → public key into SUPublicEDKey; private key never leaves the Keychain (an existing login-Keychain key was found and reused; no new key generated, no Keychain prompt)
- [x] update Info.plist (1.0.0/1) + README/tests mentioning 2.0.0; build-app.sh signs app with entitlements (only Info.plist mentioned 2.0.0; build-app.sh lints the entitlements, signs the app with them on both paths and self-checks both keys in the signature; verified ad-hoc and Developer ID: `flags=0x10000(runtime)`, TeamIdentifier=6QYNDF2363, `--verify --deep --strict` ok)
- [x] tests pass (406 tests)

➕ Key decision (user): ControlApp uses its own EdDSA key (Keychain account `ControlApp`, created 2026-11-30); SUPublicEDKey updated. The shared default-account key from Task 4 is no longer used.

### Task 5a: Version helper + ReleaseTool CLI
**Files:** Create `Sources/ControlAppKit/Release/ReleaseVersioning.swift`, `Tests/ControlAppKitTests/ReleaseVersioningTests.swift`, `Sources/ReleaseTool/main.swift` (exe target); Modify `Package.swift`
- [x] failing tests first: next build = max+1; 1 for missing/empty appcast; reject X.Y.Z ≤ latest; reject malformed versions; parse appcast items (sparkle:version, shortVersionString) (red: `cannot find 'SemanticVersion' / 'ReleaseVersioning' in scope`; also covers numeric compare 1.10.0 > 1.9.0, latest = max across items, item-less RSS, child-element and enclosure-attribute shapes, delta enclosures ignored, malformed XML / missing or non-integer build fail closed)
- [x] implement helper + ReleaseTool CLI (`next-build --appcast <file|-> --version X.Y.Z`, empty input = empty feed) (stdout = build number only; missing file / empty stdin = build 1; exit 1 = rejected version or malformed appcast, exit 2 = usage; verified on the built binary)
- [x] tests pass (423 tests)

### Task 5b: Release scripts (dry-run verified)
**Files:** Create `scripts/bump-version.sh`, `scripts/release.sh`, `scripts/release-lib.sh` (shared feed/notary helpers), `docs/RELEASING.md`; Modify `Tests/ControlAppKitTests/InfoPlistTests.swift` (version test pins the shape X.Y.Z + build ≥ 1, since bump-version.sh rewrites the values)
- [x] bump-version.sh (edits Info.plist via plutil using the helper); release.sh per Solution Overview (dirty-tree / HEAD==origin/main / version guards; dry-run modifies nothing tracked) (feed: `ls-remote --exit-code` 2 = empty feed, any other git error aborts — verified with an `insteadOf` to an invalid host → exit 1, not build 1; bump-version tested on a `$TMPDIR` plist copy → 1.0.1 (1); dirty tree → "working tree is dirty", HEAD≠origin/main real run → refused; `git status` clean after all runs; gh-pages-present path verified with a local bare-repo fixture: item-less RSS → build 1 and generate_appcast yields exactly one item, one 0.9.0 (1) item → build 2, republishing 0.9.0 rejected, branch without appcast.xml → empty feed)
- [x] notary profile creation per Solution Overview (temp p8 with trap if needed; never echo values) (`ensure_notary_profile` in release-lib.sh, real run only; verified with a fake `xcrun` shim: .p8 path used directly; PEM contents → mode-600 temp file removed on success and failure; garbage / missing var → error. Profile `ControlApp` does not exist yet (Keychain lookup rc 44) → `notarytool history` not run; nothing sent to Apple)
- [x] run `scripts/release.sh 1.0.0 --dry-run`: verify Developer ID + runtime flag (`codesign -dv`), `codesign --verify --deep --strict --verbose=2`, entitlements present (`codesign -d --entitlements -`), appcast item has `sparkle:edSignature`, `sparkle:version`=1, length, url prefix; `sign_update --verify` ok (Authority=Developer ID Application, TeamIdentifier=6QYNDF2363, flags=0x10000(runtime), secure timestamp; both entitlements; item 1.0.0 (1), length 2250134 = zip size, url `.../releases/download/v1.0.0/ControlApp-1.0.0.zip`; `sign_update --verify` rc 0, tampered signature rc 1; Keychain key = SUPublicEDKey checked by the script; no Keychain prompt)
- [x] confirm `generate_appcast` keeps items whose archives are not in the staging dir: run it on a fixture appcast with one fake older item + new zip, check the old item survives (pass `--maximum-versions` explicitly if needed) (fixture with three older items 0.7/0.8/0.9: all kept with URLs + signatures unchanged, both with `--maximum-versions 0` and the default 3; release.sh passes `0` and checks count = published + 1)
- [x] `--reuse-bundle` path verified on the dry-run output (signature + version re-check, no rebuild) (`--dry-run --reuse-bundle`: CDHash and executable mtime unchanged; refuses a tampered bundle (codesign) and a bundle from another commit (`build/release/source-commit` ≠ HEAD))
- [x] RELEASING.md (incl. per-run download-url-prefix note, Keychain prompts, key backup)
- [x] tests pass (423 tests)

### Task 6: GitHub Pages feed
- [x] create `gh-pages` orphan branch in a worktree at `build/gh-pages` (outside sandbox; `git worktree add --orphan` if git ≥ 2.42 else `--detach` + `checkout --orphan`) with a valid empty RSS `appcast.xml` (Sparkle namespace) + `index.html`; push (git 2.54 `--orphan`; commit 89a338a "chore: initialize update feed" = `appcast.xml` (item-less RSS 2.0, title "ControlApp Updates", repo link) + `index.html` + empty `.nojekyll`; `xmllint --noout` ok; ReleaseTool on the file → 1; pushed to `origin/gh-pages`)
- [x] enable Pages: `gh api -X POST repos/oleggohman/Controlapp/pages -f 'source[branch]=gh-pages' -f 'source[path]=/'`; wait until the feed URL returns 200 and parses (POST → 409 "already enabled": GitHub auto-enabled Pages on the `gh-pages` push; PUT with the same source → ok; status `built`, source gh-pages `/`, https enforced; feed URL 200 on first poll, byte-identical to the committed file, `xmllint --noout` ok; index 200; ReleaseTool → 1 from both `git show origin/gh-pages:appcast.xml` and the live URL)
- [x] remove the gh-pages worktree when done (release.sh recreates it as needed) (`git worktree remove build/gh-pages`; local + remote `gh-pages` branch kept)

### Task 7: Review, merge, release v1.0.0
Closed with the v1.0.0 release (2026-11-30: notarized, stapled, zip + DMG, feed live); the individual Task 7/8 steps were not re-verified here. Plan moved to docs/plans/completed/ during the 1.1.0 cycle; the README Updates section with the docs/RELEASING.md link landed in that cycle (1.1.0 Task 11).

- [x] code-reviewer → review-fixer → re-review (max 3 rounds) on `feat/sparkle-auto-update`
- [x] merge: CONFIRM WITH USER, then push branch to `origin/main`; Trivy
- [x] `scripts/release.sh 1.0.0 --dry-run` on main → launch that hardened-runtime Developer ID bundle → STOP for user manual test (menu bar, Location/SSID rule, an AppleScript action + Automation prompt, Check for Updates → "up to date" from the live feed)
- [x] after approval: `scripts/release.sh 1.0.0 --reuse-bundle` (notarize, staple, appcast, GitHub release `v1.0.0` --target main sha, gh-pages push)
- [x] verify: `spctl -a -vv -t exec` → "Notarized Developer ID"; `xcrun stapler validate`; asset URL 200; feed contains 1.0.0 item; downloaded zip passes `sign_update --verify`

### Task 8: Verify + docs
- [x] full tests, build, snapshots; Trivy
- [x] README: Updates section + link to docs/RELEASING.md
- [x] move plan to docs/plans/completed/

## Post-Completion
- End-to-end update test needs a second release (1.0.1): install 1.0.0, release 1.0.1, confirm Sparkle offers and installs it.
- Back up the Sparkle EdDSA private key (`generate_keys -x <file>`) somewhere safe outside the repo — losing it means existing
  installs can't verify future updates.
- Remove the worktree `.claude/worktrees/controlapp-sparkle` after merge.
