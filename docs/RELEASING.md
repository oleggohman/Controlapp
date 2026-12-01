# Releasing ControlApp

Each version is a GitHub Release `vX.Y.Z` with two assets built from the same stapled bundle:

- `ControlApp-X.Y.Z.dmg` — the download for people (Developer ID signed, notarized, stapled disk
  image holding the app and an `Applications` symlink, volume name `ControlApp X.Y.Z`).
- `ControlApp-X.Y.Z.zip` — Sparkle's update archive (Developer ID signed, hardened runtime, notarized,
  stapled, EdDSA-signed in the feed).

The Sparkle feed is `appcast.xml` on the `gh-pages` branch, served at
`https://oleggohman.github.io/Controlapp/appcast.xml`; it only ever references the zip.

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
   `sign_update --verify`). It also builds `build/release/ControlApp-X.Y.Z.dmg` (UDZO, the app plus an
   `Applications` symlink; `hdiutil create` gets three attempts two seconds apart for a transient
   "Resource busy") and signs it with `codesign --timestamp` and the Developer ID identity; the
   dry run does not notarize it, so Gatekeeper still rejects that DMG. Output:
   `build/release/appcast.xml`. Launch and test that bundle.

3. Get that exact commit onto `main`, then release the bundle you tested:

   ```bash
   scripts/release.sh 1.0.1 --reuse-bundle [--notes-file build/notes.md]
   ```

   `--reuse-bundle` skips the build after re-checking the bundle signature (`codesign --verify --deep
   --strict`), Developer ID team, runtime flag, Info.plist version/build and that it was built from
   HEAD (`build/release/source-commit`). A real run requires a clean tree with HEAD == `origin/main`
   and no existing tag. Together that means `origin/main` must be fast-forwarded to the very commit
   the dry run was made from: a merge commit, squash or rebase gives `main` another commit, and the
   bundle is refused. In that case check out `main`, run a new dry run there and test again.

   Keep the notes file outside the work tree or under `build/` (gitignored): an untracked file
   elsewhere in the repository makes the tree dirty and the run stops. The notes become the GitHub
   release body and are embedded in the appcast item (`generate_appcast --embed-release-notes`), so
   Sparkle shows them without a separate published file.

   The run then notarizes (`notarytool submit --wait`), staples, validates and re-zips the app, builds
   the DMG again from the stapled app (the dry run's unnotarized DMG is never shipped), signs it
   (`codesign --timestamp`), notarizes and staples it and checks it with
   `spctl -a -t open --context context:primary-signature`, then regenerates the appcast. Any failure
   up to here leaves nothing published. Before anything is published it commits `appcast.xml` in a temporary worktree at
   `build/gh-pages` and rehearses the push (`git push --dry-run`). Then it creates the GitHub release
   (`--target <HEAD sha>`) with the zip and the DMG, waits until both asset URLs answer 200 and only
   then pushes the prepared commit to `gh-pages`. The feed never points at a missing archive.
   Without `--reuse-bundle` a real run builds a fresh bundle itself.

## Notes

- **The DMG stays out of `archives/`.** It is written to `build/release/`, next to the archives
  directory. `generate_appcast` opens every archive it finds, DMGs included: with the zip and the DMG
  of the same build side by side it fails ("Duplicate updates are not supported", Sparkle 2.10.1), and
  a lone DMG would become a feed item. The item-count check ("published + 1") catches any stray one.
- **Downgrading.** Downgrading to 1.0.0 keeps only the first item of each rule/action, except
  microphone rules, which keep all their applications: 1.1.0 stores every object (several apps, Wi-Fi
  networks, time ranges …) plus a legacy copy of the first one that 1.0.0 reads (for microphone rules
  every bundle ID as one comma-separated value); once 1.0.0 saves the configuration, the other items are
  gone. An application changed in 1.0.0 keeps the display name 1.1.0 stored for the previous app, so
  after upgrading again a rule or action whose new app is not installed shows the old app's name until
  the app is picked again in 1.1.0. A 1.0.0 rule or action whose type was changed from an application
  type to another type keeps the description 1.0.0 generated for the app (it may name a bundle ID) until
  the user edits it, since 1.1.0 only replaces such text on application types. Mention this in the release
  notes of 1.1.0.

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
- **Do not trace the scripts.** A real run stops at the notary profile check when started under
  `bash -x` / `set -x` (also when the profile already exists): the trace would print the API key.
- **Failure after the GitHub release.** Creating the release is the point of no return: the tag exists,
  so `release.sh` cannot be run again for that version. If the asset check or the gh-pages push fails
  after it, or the script is interrupted there (Ctrl-C, a closed terminal, `kill`), the release exists,
  the feed is unchanged (no installed copy sees the update yet) and the script keeps the worktree
  `build/gh-pages` with the feed commit and prints the commands to finish:

  ```bash
  for asset in ControlApp-X.Y.Z.zip ControlApp-X.Y.Z.dmg; do      # both must print 200
      curl -sIL -o /dev/null -w '%{http_code}\n' \
          "https://github.com/oleggohman/Controlapp/releases/download/vX.Y.Z/$asset"
  done
  git -C build/gh-pages push origin HEAD:refs/heads/gh-pages
  git worktree remove --force build/gh-pages
  ```

  If the push is rejected because `gh-pages` moved, or the worktree is gone, rebuild the commit from
  the kept appcast:

  ```bash
  git fetch origin +refs/heads/gh-pages:refs/remotes/origin/gh-pages
  git worktree remove --force build/gh-pages 2>/dev/null; git worktree prune
  git worktree add --detach build/gh-pages origin/gh-pages
  cp build/release/appcast.xml build/gh-pages/appcast.xml    # check first that no newer item is lost
  git -C build/gh-pages commit -am "chore(appcast): publish ControlApp X.Y.Z"
  git -C build/gh-pages push origin HEAD:refs/heads/gh-pages
  git worktree remove --force build/gh-pages
  ```

  To abandon the release instead (nothing was offered to users, the feed never changed):
  `gh release delete vX.Y.Z --cleanup-tag`, `git worktree remove --force build/gh-pages`, then start
  again from the dry run.

  An interruption while `gh release create` itself was running leaves it open whether the release
  exists: the script keeps the worktree and says so. Check `gh release view vX.Y.Z`, then finish or
  abandon as above.
- **A kept feed commit blocks the next release.** While `build/gh-pages` holds a commit that is not on
  `origin/gh-pages`, a real run of `release.sh` (any version) stops in its guards: publishing over it
  would drop that release from the feed and reuse its build number. Push the commit or remove the
  worktree (commands above) first. A leftover worktree without unpublished commits is replaced silently.
- **Failure of `gh release create` itself.** Nothing is pushed to `gh-pages`. If a release or tag was
  left behind, delete it (`gh release delete vX.Y.Z --cleanup-tag`) before running `release.sh` again.
