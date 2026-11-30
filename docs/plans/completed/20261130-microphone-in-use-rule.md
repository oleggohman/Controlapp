# "Microphone in Use By" rule + "Pause music" action

## Overview
- New rule type `microphoneInUse` ("Microphone in use by"): matches when **any of a list of applications** is
  capturing microphone input (user decision: one rule holds several bundle IDs, e.g. Zoom, Slack, Teams).
- Use case: switch to a "In a call" context (mute notifications, Do Not Disturb, status script) while a meeting app
  holds the mic; leave it when the call ends.
- Fits the existing evidence-source model: new `MicrophoneSource` + injectable `MicrophoneProbe`, registered in
  `SourceRegistry.systemSources`, editor entry in `RuleTypeInfo.catalog`, icon in `EvidenceSourcesPane`.
- Faster re-evaluation: a new `TriggerEvent.microphoneChange` fires when the set of capturing processes changes and
  runs a cycle right away. With default switch smoothing (two consecutive cycles) the switch completes on the next
  timer cycle (≤ `updateInterval`, default 10 s) — same as existing triggers; no extra confirming tick (not requested).

- ➕ (user request, added 2026-11-30) New action `pauseMusic` ("Pause music"), no parameters: pauses Apple Music
  and Spotify, whichever runs (TIDAL out of scope, user decision) (natural pair: "In a call" context → arrival action). Design in
  "Pause music action" below.

## Context (from discovery)
- SwiftPM package, macOS 15, Swift 6. Build `swift build`, tests `swift test --no-parallel` (Swift Testing).
- Patterns: `Sources/ControlAppKit/Sources/AudioOutputSource.swift` (probe-backed source, cached state,
  `matches` returns `nil` without data), `RunningApplicationSource.swift` + `AppRule` helpers (bundle-ID
  normalisation, app suggestions), `System/HardwareProbes.swift` (`CoreAudioOutputProbe`, thin untested adapter),
  `TriggerSource.swift` (`SystemTriggerSource`, `TriggerEvent`).
- Rule identifiers live in `Sources/ControlAppKit/Sources/EvidenceSource.swift`; editor catalog, validation and
  description in `Sources/ControlAppKit/ViewModels/RuleEditorModel.swift`; icons in
  `Sources/ControlAppUI/Panes/EvidenceSourcesPane.swift`; preview fixture in `Sources/ControlAppUI/PreviewFixtures.swift`.
- README "Rule types" table documents each type.

## Empirical findings (probe run 2026-11-30 on the dev Mac)
- CoreAudio process objects work without any TCC prompt or entitlement: `kAudioHardwarePropertyProcessObjectList`
  on the system object, then per process `kAudioProcessPropertyPID`, `kAudioProcessPropertyBundleID`,
  `kAudioProcessPropertyIsRunningInput` (macOS 14+, target is 15).
- Inside the Claude Code Seatbelt sandbox the list comes back empty (coreaudiod lookup blocked); outside it lists
  ~40 processes. The real app is not sandboxed → fine. Tests use a fake probe, so no impact on `swift test`.
- Meeting apps record through helper processes: Slack `com.tinyspeck.slackmacgap.helper`, Teams
  `com.microsoft.teams2.helper` / `com.microsoft.teams2.modulehost`. → helper match rule below.
- Some process objects have an empty bundle ID; WebKit audio shows as `com.apple.WebKit.GPU` (cannot be attributed
  to Safari by bundle ID → documented limitation).

## Development Approach
- **testing approach**: TDD (tests first), per user's global rules.
- complete each task fully before moving to the next; small focused changes.
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task.
- **CRITICAL: all tests must pass before starting next task** - no exceptions. Tests always run serially.
- **CRITICAL: update this plan file when scope changes during implementation**.
- maintain backward compatibility (existing configs decode unchanged; new rule type is additive).

## Testing Strategy
- unit tests with fake probe for source, matching, suggestions, status; editor-model tests for catalog, validation,
  description; trigger mapping tested through a pure helper. No UI e2e suite in the project.
- CoreAudio adapter and listener are thin adapters, not unit-tested (same convention as `CoreAudioOutputProbe`);
  verified manually (Post-Completion).

## Progress Tracking
- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix; blockers with ⚠️ prefix
- keep plan in sync with actual work done

## Solution Overview
- **Probe** `MicrophoneProbe` (Sendable): `func capturingBundleIDs() async -> [String]?` = bundle IDs of processes with
  `IsRunningInput == 1` (`nil` = HAL query failed → source `.noData`). PID stays inside the adapter: empty bundle IDs are
  resolved via `NSRunningApplication(processIdentifier:)?.bundleIdentifier` inside `MainActor.run` (same pattern as
  `NSWorkspaceProbe`); still empty → dropped. Real adapter `CoreAudioProcessProbe` in `HardwareProbes.swift`.
- **Source** `MicrophoneSource` (`SourceID.microphone`, name "Microphone", rule type `.microphoneInUse`):
  caches capturing bundle IDs on `refresh()`; `matches` = any listed bundle ID owns any capturing ID. For suggestions it
  also calls `workspaceProbe.runningApplications()` in `refresh()`, only when the capturing list is non-empty
  (duplicates `RunningApplicationSource`'s read; accepted, `suggestions()` is synchronous).
- **Match rule** (`AppRule.owns(processBundleID:appBundleID:)`): normalised (trim + lowercase, reuse
  `AppRule.normalizedBundleID`); match if equal **or** process ID has prefix `appID + "."`
  (`com.tinyspeck.slackmacgap.helper` → Slack; `com.microsoft.teams2.modulehost` → Teams). Prefix requires the dot,
  so `us.zoom.xos` does not match `us.zoom.xosfoo`.
- **Parameter**: `bundleIDs` = comma-separated list (rule parameters are `[String: String]`; keeps Codable format
  unchanged). Parsing splits on `,` and whitespace/newlines, drops empties, dedups case-insensitively, **keeps original
  casing** (matching lowercases at compare time) so descriptions read `com.apple.FaceTime`. Empty list → `matches` = `nil`.
- **Prefix limitation**: `com.google.Chrome` also owns `com.google.Chrome.canary.helper` (documented with the WebKit one).
- **Suggestions**:
  1. one "Video call apps" preset: `us.zoom.xos, com.tinyspeck.slackmacgap, com.microsoft.teams2, com.microsoft.teams,
     com.cisco.webexmeetingsapp, com.apple.FaceTime` (described "Microphone in use by Zoom, Slack, Teams, Webex or FaceTime");
  2. one suggestion per regular app currently capturing the mic (helper → owning regular app via **longest** matching
     prefix among running regular apps, so `com.google.Chrome.canary.helper` → Canary, not Chrome).
- **Applying a suggestion** (user decision "list of apps"): for `.microphoneInUse`, `RuleEditorModel.apply` **merges** the
  suggestion's IDs into the draft's existing `bundleIDs` (dedup, order kept) and sets the description only if it is
  empty (known trade-off: description may lag the merged list; noted in a code comment); other rule types keep replace semantics. Chip "selected" state for this type = all suggestion IDs already in
  the draft list (helper on the model, used by `RuleEditor.swift`).
- **Trigger**: `TriggerEvent.microphoneChange`, produced by a small `@MainActor final class MicrophoneActivityObserver`
  (owned by `SystemTriggerSource`, thin adapter):
  - listener on system object `kAudioHardwarePropertyProcessObjectList` → **only** diffs process IDs and re-attaches
    per-process listeners (does not fire by itself — the list changes on any audio playback);
  - per-process listener on `kAudioProcessPropertyIsRunningInput`;
  - after any callback it recomputes the set of capturing process IDs (reading `IsRunningInput` at attach time too) and
    fires only when that set differs from the previous one. The set computed in `start()` is the baseline and does
    not fire (like the initial `NWPathMonitor` path; the coordinator already ticks on start).
  - Lifetime: blocks stored in `[AudioObjectID: AudioObjectPropertyListenerBlock]` plus the system block; removal passes
    the same block instance and the same queue (`.main`); removal errors for dead objects ignored; `stop()` removes all,
    `start()` calls `stop()` first. Blocks use `[weak self]` + `MainActor.assumeIsolated`; must compile under Swift 6
    strict concurrency.
  - Coordinator ignores the event value (`triggers.start { _ in await self?.tick() }`), so no coordinator change.
- **Editor**: catalog entry `Microphone in use by`, field `bundleIDs` "Applications (bundle IDs, comma-separated)",
  placeholder `us.zoom.xos, com.tinyspeck.slackmacgap, com.microsoft.teams2`. Validation: at least one ID.
  Description: "Microphone in use by us.zoom.xos, com.tinyspeck.slackmacgap" (parsed IDs, original casing, ", ").
- **Enabling**: new sources are enabled only on first launch (`ControlAppCoordinator.init`); existing installs must
  turn on "Microphone" in Evidence Sources (README note).
- **Status**: `.noData` until first refresh / when probe returns `nil`; `.ok` otherwise (empty capturing list is valid
  data → rules evaluate to `false`).

## Pause music action (user decisions 2026-11-30)
- One action, no parameters, pauses every supported player; per-player failures do not stop the others, the action
  throws one combined `ActionError.failed` listing them at the end.
- **Apple Music** (`com.apple.Music`) and **Spotify** (`com.spotify.client`): only if running (checked in Swift via new
  `SystemActuator.isApplicationRunning(bundleID:)`, so a missing Spotify never reaches the AppleScript compiler, and the
  script never launches the app), then `if application id "<id>" is running then tell application id "<id>" to pause` (guard repeated in-script
  against quit-after-check race) via `runAppleScript(_, timeout: 10)`. First run: osascript waits on the Automation
  consent prompt and may hit the 10 s timeout (same as existing AppleScript actions) → README: grant via "Test action".
  `timeLimit` reports the worst case 2×10 s = 20 s (added at the merge with main, like the other script
  actions); the watchdog still waits max(60 s, 20 s + 5 s) = 60 s.
  Needs Automation permission per app (existing `NSAppleEventsUsageDescription`). Music verified installed with sdef;
  Spotify not installed on dev Mac (well-known `pause` command; manual check post-completion).
- **TIDAL — OUT OF SCOPE (user decision 2026-11-30)**; notes below kept only for a later plan:
  - "playing" = a process owned by TIDAL (same `<id>` / `<id>.` prefix rule, helpers count) has
    `kAudioProcessPropertyIsRunningOutput` = 1. New `AudioPlaybackProbe { playingBundleIDs() async -> [String]? }`,
    implemented by the same `CoreAudioProcessProbe` (shared process-list walk, conforms to both protocols).
  - ⚠️ **Empirical gate (Task 8 step 1)**: `IsRunningOutput` = stream running, not audible. Electron may keep the stream
    open after pause → the key would *resume* TIDAL. Install TIDAL, play, pause, read IsRunningOutput at 0/5/30 s and
    confirm bundle ID `com.tidal.desktop` + helper IDs. If it stays 1 after pause → stop, report to user, revisit approach.
  - only then `SystemActuator.sendPlayPauseMediaKey()`: `NSEvent.otherEvent(.systemDefined, subtype 8,
    data1 = NX_KEYTYPE_PLAY<<16 | 0xA<<8 / 0xB<<8)` down+up, posted to `.cghidEventTap`. Requires Accessibility:
    if `AXIsProcessTrusted()` is false → prompt once (`AXIsProcessTrustedWithOptions` with prompt) and fail with
    "Allow ControlApp in System Settings › Privacy & Security › Accessibility to pause TIDAL".
  - TIDAL is handled **after** Music/Spotify are paused, which lowers (not removes) the risk that the media key goes
    to another "Now Playing" app. Limitation documented in README.
  - Accessibility prompt shown at most once per app run (process-lifetime flag); otherwise just fail with the message.
    Ad-hoc signed rebuilds (`scripts/build-app.sh`) may lose the grant → re-grant before manual tests.
- `AppRule.owns` and `CoreAudioProcessProbe` get their final names in Tasks 1/3 (no later rename).

## What Goes Where
- Implementation Steps: code, tests, README.
- Post-Completion: manual check with real Zoom/Slack/Teams calls.

## Branch / worktree
- Git worktree `.claude/worktrees/microphone` on branch `feat/microphone-in-use-rule` forked from
  `feat/native-controlapp` (34285b3). `git worktree add` runs outside the sandbox.
- After all tasks: code-reviewer → review-fixer → re-review (max 3 rounds). Commit/push only when user asks.

## Implementation Steps

### Task 1: Rule identifiers and bundle-ID list parsing/matching helpers

**Files:**
- Modify: `Sources/ControlAppKit/Sources/EvidenceSource.swift`
- Modify: `Sources/ControlAppKit/Sources/RunningApplicationSource.swift` (`AppRule.owns`)
- Create: `Sources/ControlAppKit/Sources/MicrophoneSource.swift` (helpers only in this task)
- Create: `Tests/ControlAppKitTests/MicrophoneSourceTests.swift`

- [x] write tests for `MicrophoneRule.bundleIDs(from:)`: comma/whitespace/newline split, trim, case-insensitive dedup keeping first casing, empty → `[]`
- [x] write tests for `AppRule.owns(processBundleID:appBundleID:)`: exact match, case-insensitive, `.helper`/`.modulehost` prefix match, no match without dot (`us.zoom.xosfoo`), empty process ID never matches
- [x] add `SourceID.microphone` and `RuleType.microphoneInUse` (doc comment: parameter `bundleIDs`)
- [x] implement `AppRule.owns` in `RunningApplicationSource.swift` and `enum MicrophoneRule.bundleIDs(from:)` (reuse `AppRule.normalizedBundleID`)
- [x] run `swift test --no-parallel` - must pass before task 2

### Task 2: MicrophoneProbe protocol and MicrophoneSource

**Files:**
- Modify: `Sources/ControlAppKit/System/HardwareProbes.swift` (protocol only)
- Modify: `Sources/ControlAppKit/Sources/MicrophoneSource.swift`
- Modify: `Tests/ControlAppKitTests/MicrophoneSourceTests.swift`

- [x] write tests with `FakeMicrophoneProbe`: status `.noData` before refresh and when probe returns `nil`; `.ok` with empty list
- [x] write tests for `matches`: Slack helper capturing → rule `[zoom, slack]` true; nothing capturing → false; only listed-app-not-capturing → false; wrong rule type / empty `bundleIDs` → `nil`; `stop()` clears data → `nil`
- [x] write tests for `suggestions()`: always contains the video-call preset; adds one per capturing regular app, helper mapped to its parent regular app (longest prefix: Chrome vs Chrome Canary), deduped, sorted; no suggestion for unresolvable IDs; workspace probe not called when nothing captures
- [x] add `MicrophoneProbe` protocol
- [x] implement `MicrophoneSource` (probe + `WorkspaceProbe` for suggestions)
- [x] run `swift test --no-parallel` - must pass before task 3

### Task 3: CoreAudio adapter and registration

**Files:**
- Modify: `Sources/ControlAppKit/System/HardwareProbes.swift` (`CoreAudioProcessProbe`)
- Modify: `Sources/ControlAppKit/Sources/SourceRegistry.swift`
- Modify: `Tests/ControlAppKitTests/HardwareSourcesTests.swift`

- [x] extend `fakeSystemSources(...)` helper with `microphoneProbe: FakeMicrophoneProbe = ...`; extend `HardwareSourcesFactoryTests.factory` expected ID set with `.microphone` and assert `source(for: .microphoneInUse)`
- [x] implement `CoreAudioProcessProbe` (process list → filter `IsRunningInput` → bundle ID, empty ID resolved via `NSRunningApplication` in `MainActor.run`; HAL error → `nil`)
- [x] add `microphoneProbe` parameter to `systemSources`, register `MicrophoneSource`
- [x] smoke-check adapter: build a throwaway scratchpad binary or `swift run` snippet outside the sandbox and confirm it lists capturing processes (record result in plan)
  - result 2026-11-30 (scratchpad binary compiled with `HardwareProbes.swift`, run outside the sandbox): HAL status 0,
    45 process objects, `capturingBundleIDs()` → `[]` (nothing was recording) — HAL query works; non-nil result.
- [x] run `swift test --no-parallel` - must pass before task 4

### Task 4: Re-evaluation on mic start/stop

**Files:**
- Modify: `Sources/ControlAppKit/TriggerSource.swift`
- Create: `Sources/ControlAppKit/System/MicrophoneActivityObserver.swift`
- Modify: `Tests/ControlAppKitTests/CoordinatorTests.swift`
- Create: `Tests/ControlAppKitTests/MicrophoneActivityObserverTests.swift`

- [x] add a `fire(.microphoneChange)` line to the existing `triggersTick` test (`CoordinatorTests.swift` ~406)
- [x] write tests for the pure part of the observer: `MicrophoneActivityObserver.diff(old:new:)` (added/removed object IDs); fire check is inline `!=`
- [x] add `TriggerEvent.microphoneChange`
- [x] implement `MicrophoneActivityObserver` per Solution Overview (stored blocks, same queue on removal, diff re-attach, fire on capturing-set change only); `SystemTriggerSource.start/stop` owns it
  - reuses `CoreAudioProcessProbe.processObjects/isRunningInput/address` (made internal) instead of duplicating HAL reads;
    manual run 2026-11-30 outside the sandbox: `start()` saw 45 process objects, baseline did not fire, `stop()` clean.
- [x] verify strict-concurrency build (`swift build`) has no new warnings
- [x] run `swift test --no-parallel` - must pass before task 5

### Task 5: Rule editor support

**Files:**
- Modify: `Sources/ControlAppKit/ViewModels/RuleEditorModel.swift`
- Modify: `Tests/ControlAppKitTests/RuleEditorModelTests.swift`

- [x] write tests: catalog contains `.microphoneInUse` with field `bundleIDs`; validation fails on empty/only-commas, passes with one ID; description "Microphone in use by a, b" with original casing
- [x] write tests for apply: preset into empty draft fills list + description; per-app suggestion into `us.zoom.xos` draft → `us.zoom.xos, com.tinyspeck.slackmacgap` (merged, deduped, description kept); other rule types still replace; selected-state helper true only when all suggestion IDs present
- [x] add catalog entry, validation case, description case, merge in `apply`, selected-state helper
- [x] use the selected-state helper in `Sources/ControlAppUI/Editors/RuleEditor.swift` chip rendering
- [x] run `swift test --no-parallel` - must pass before task 6

### Task 6: UI icon and preview fixture

**Files:**
- Modify: `Sources/ControlAppUI/Panes/EvidenceSourcesPane.swift`
- Modify: `Sources/ControlAppUI/PreviewFixtures.swift`

- [x] add icon `mic.fill` for `.microphone`; add source to preview fixtures
- [x] `swift build` succeeds (UI target has no unit tests); run `swift test --no-parallel`

### Task 7: "Pause music" action — Apple Music and Spotify

**Files:**
- Create: `Sources/ControlAppKit/Actions/PauseMusicAction.swift`
- Modify: `Sources/ControlAppKit/Actions/SystemActuator.swift` (`isApplicationRunning` + real impl)
- Modify: `Sources/ControlAppKit/Actions/ActionPerformer.swift` (`ActionType.pauseMusic`; register in `appActions` right after `AppleScriptAction`)
- Modify: `Sources/ControlAppKit/ViewModels/ActionEditorModel.swift` (entry "Pause music", icon `pause.circle`, no fields, placed right after `.appleScript`, before `.speak`; summary "Pause music")
- Modify: `Sources/ControlAppUI/PreviewFixtures.swift` (`PreviewActuator` conformance)
- Modify: `Tests/ControlAppKitTests/AppActionsTests.swift` (fake actuator conformance; `registeredTypes` 5 → 6), `Tests/ControlAppKitTests/ActionEditorModelTests.swift` (`catalogCoversBuiltIns` order; `keys(.pauseMusic) == []`)

- [x] write tests (fake actuator): Music running → guarded script for `com.apple.Music`, timeout 10; Spotify running → same for `com.spotify.client`; neither running → no script
- [x] write tests: Spotify running + Music not → only Spotify script
- [x] write tests for errors: Music script fails → Spotify still handled, combined error names Music
- [x] update `registeredTypes` and `catalogCoversBuiltIns` tests, add summary test
- [x] implement actuator method, action, registration, editor entry, preview conformance
- [x] `swift build` (all targets) + `swift test --no-parallel` - must pass before task 9

### ~~Task 8: "Pause music" action — TIDAL via media key~~ — REMOVED

⚠️ Out of scope (user decision 2026-11-30: "leave tidal out of the scope"). No code, no tests, no README mention beyond
"Apple Music and Spotify". Design notes kept in "Pause music action" for a possible later plan.

### Task 9: Verify acceptance criteria
- [x] rule with `[us.zoom.xos, com.tinyspeck.slackmacgap, com.microsoft.teams2]` matches when any (incl. helpers) captures; not otherwise — added `MicrophoneSourceTests.meetingAppsRuleMatchesTeamsHelperOnly` (three apps vs `com.microsoft.teams2.helper` / unrelated captures); also covered by `helperProcessMatchesListedApp`, `nothingCapturingIsFalse`, `otherAppCapturingIsFalse`, `matchingIsCaseInsensitive`, `AppRuleOwnsTests.helperProcessesMatchByDottedPrefix`, `prefixWithoutDotDoesNotMatch`
- [x] `pauseMusic` pauses Apple Music when playing; no launch when not running — `PauseMusicActionTests.musicRunning`, `spotifyRunning`, `bothRunning`, `neitherRunning` (no script, no launch), `musicFailure`, `bothFail`, `metadata`; real Music app not scripted (manual, see Post-Completion)
- [x] existing configs decode unchanged (ModelCodingTests pass) — `✔ Suite "Model coding and defaults" passed`
- [x] run `swift build` and full `swift test --no-parallel`; show output — `swift build`: `Build complete!`, 0 warnings; `swift test --no-parallel`: `✔ Test run with 435 tests in 57 suites passed`, 0 failures, 0 warnings
- [x] build the app (`scripts/build-app.sh`) and run it; enable "Microphone" in Evidence Sources (existing install keeps new sources off); confirm status OK — `scripts/build-app.sh` produced `build/ControlApp.app` (release build complete, `codesign --verify --strict` OK; `build/` is gitignored) (launch/UI check skipped - manual, see Post-Completion)

### Task 10: [Final] Update documentation
- [x] README: `microphoneInUse` row in "Rule types" table (parameter `bundleIDs`, helper matching, WebKit/Safari and Chrome-prefix limitations), trigger list mention, note that existing installs must enable the Microphone source; `pauseMusic` row in "Action types" table (Apple Music and Spotify only; Automation permission per app); Permissions section update
- [x] move this plan to `docs/plans/completed/` (handled by orchestrator)

## Post-Completion
**Manual verification**
- Pause music: Apple Music playing → paused; quit Music → stays closed; Automation prompt on first run.
- Spotify is not installed on the dev Mac: install, play, run the action.
- Start a Zoom/Slack huddle/Teams call → context switches on the next cycle (≤ updateInterval with smoothing on, immediately with smoothing off); end call → leaves context.
- Google Meet in Chrome: capturing process is `com.google.Chrome.helper` → listing `com.google.Chrome` matches.
- Safari meetings show as `com.apple.WebKit.GPU`; not attributable to Safari (known limitation).
