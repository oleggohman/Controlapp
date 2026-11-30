# Releasing ControlApp

Each version is a GitHub Release `vX.Y.Z` with `ControlApp-X.Y.Z.zip` (Developer ID signed, hardened
runtime, notarized, stapled, EdDSA-signed for Sparkle). The Sparkle feed is `appcast.xml` on the
`gh-pages` branch, served at `https://oleggohman.github.io/Controlapp/appcast.xml`.

## Prerequisites

- Keychain: the "Developer ID Application" identity for team `6QYNDF2363`, and the Sparkle EdDSA
  private key under the dedicated account `ControlApp` (created by
  `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account ControlApp`). Its public key is
  `SUPublicEDKey` in `Resources/Info.plist`; `release.sh` refuses to run if the two differ.
- Environment (values are never printed by the scripts):
  - `AppleIDENTITY` — codesign identity (or set `CODESIGN_IDENTITY`, which wins).
  - `AppleStoreAPIKey` (key id), `AppleIssuerID`, `ApplePrivateKey` (path to the `.p8` file, or its
    PEM contents) — only needed once, to create the notarytool keychain profile `ControlApp`.
- `gh` authenticated for `oleggohman/Controlapp`; `swift build` done once (resolves Sparkle and its
  `bin/` tools under `.build/artifacts/sparkle/Sparkle/bin`).
- The `gh-pages` branch must exist on origin for a real release (the dry run works without it).

## Steps

1. Bump the version and commit it (the build number is derived from the published feed:
   max `sparkle:version` + 1, or 1 when nothing is published; a version not newer than the latest
   published one is rejected):

   ```bash
   scripts/bump-version.sh 1.0.1
   git commit -am "chore(release): bump version to 1.0.1"
   ```

2. Dry run from the clean tree (no notarization, release or push; HEAD need not be `origin/main`):

   ```bash
   scripts/release.sh 1.0.1 --dry-run
   ```

   It builds `build/release/ControlApp.app` with the Developer ID identity, verifies team, hardened
   runtime, entitlements and version, zips it and runs `generate_appcast` in
   `build/release/archives/` (published `appcast.xml` + only the new zip), then checks the new item
   (`sparkle:version`, `shortVersionString`, url, length, `sparkle:edSignature` via
   `sign_update --verify`). Output: `build/release/appcast.xml`. Launch and test that bundle.

3. Merge/push to `main`, then release the bundle you tested:

   ```bash
   scripts/release.sh 1.0.1 --reuse-bundle [--notes-file notes.md]
   ```

   `--reuse-bundle` skips the build after re-checking the bundle signature (`codesign --verify --deep
   --strict`), Developer ID team, runtime flag, Info.plist version/build and that it was built from
   HEAD (`build/release/source-commit`). A real run requires a clean tree with HEAD == `origin/main`
   and no existing tag. It then notarizes (`notarytool submit --wait`), staples, validates, re-zips,
   regenerates the appcast, creates the GitHub release (`--target <HEAD sha>`), waits until the asset
   URL answers 200 and only then commits and pushes `appcast.xml` to `gh-pages` (through a temporary
   worktree at `build/gh-pages`). The feed never points at a missing archive.
   Without `--reuse-bundle` a real run builds a fresh bundle itself.

## Notes

- **Download URL prefix is per run.** `generate_appcast --download-url-prefix
  https://github.com/oleggohman/Controlapp/releases/download/vX.Y.Z/` only applies to items it creates
  in that run; published items keep their URLs. So the archives directory must hold only the new zip
  plus the published `appcast.xml` — `release.sh` recreates `build/release/archives/` every run. It also
  passes `--maximum-versions 0`, so items whose archives are not in the directory are never pruned
  (verified with Sparkle 2.10.1: three older feed items survived unchanged, URLs and signatures
  included, both with `0` and with the default of 3), and the script fails if the item count is not
  "published + 1".
- **Architecture.** `swift build -c release` builds for the host only, so on Apple silicon the archive
  is arm64 and `generate_appcast` adds `sparkle:hardwareRequirements` `arm64` to the item.
- **Feed source.** The published feed is read from git (`origin/gh-pages:appcast.xml`), not over HTTP.
  A missing `gh-pages` branch or file means an empty feed; any git/network error aborts.
- **Keychain prompts.** `codesign`, `generate_keys`, `generate_appcast`, `sign_update` and `notarytool`
  read the Keychain and may show an "Allow" dialog on first use; click "Always Allow" for the tool.
  Sparkle tool calls run under `timeout`, so an unanswered prompt fails the run instead of hanging.
  Always pass `--account ControlApp` when calling the Sparkle tools by hand.
- **Notary profile.** On the first real run `release.sh` creates the keychain profile `ControlApp`
  (`notarytool store-credentials`). If `ApplePrivateKey` holds PEM contents they are written to a
  mode-600 temp file that is deleted right after (and on any exit). To create it by hand:
  `xcrun notarytool store-credentials ControlApp --key <p8> --key-id <id> --issuer <issuer>`.
- **Back up the EdDSA key.** Losing it means installed copies can never verify another update:
  `.build/artifacts/sparkle/Sparkle/bin/generate_keys --account ControlApp -x <file>` and store the file
  in a password manager, outside the repository. Restore with `-f <file>`.
- **Failure after the GitHub release.** If the gh-pages push fails, the release exists but the feed is
  unchanged; publish `build/release/appcast.xml` to `gh-pages` by hand.
