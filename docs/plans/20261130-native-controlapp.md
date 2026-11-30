# Native ControlApp (SwiftUI, CloudZone design)

## Overview
- Build ControlApp, a context-aware menu-bar automation app, as a native Swift/SwiftUI macOS app.
- Behaviour (see Technical Details): context tree, rules → noisy-OR confidence with depth decay, smoothing,
  sticky/forced contexts, default context, multiple active contexts, departure/arrival actions along the tree walk.
- Visual language: CloudZone design system. **Token source:** `/Users/oleggohman/.claude/skills/cloudzone-design-system/SKILL.md`.
  **Fonts overridden by user: system font only** (ignore Landour / Wix Madefor rules).
- Greenfield project.

## Context (from discovery)
- Repo: `/Users/oleggohman/Documents/GenAIProjects/Controlapp`, feature branch.
  ⚠️ Repo has no commits yet, so a worktree cannot be created (needs a base commit) and user rule says commit only
  when asked. Work happens on the feature branch in the main checkout; move to a worktree once the user allows an initial commit.
- Toolchain: Xcode 27.2, macOS 27.2. No xcodegen/tuist → Swift Package Manager.

## Development Approach
- **testing approach**: TDD (tests first) — Swift Testing (`import Testing`).
- complete each task fully before the next; small focused changes.
- **CRITICAL: every task MUST include new/updated tests; all tests pass before next task.**
- **CRITICAL: update this plan file when scope changes.**
- Never run tests in parallel: `swift test --no-parallel`.
- All system access sits behind small protocols with fakes. Real probe/actuator implementations are thin
  adapters and are intentionally **not** unit-tested (verified via build + manual run).
- Swift 6 language mode, strict concurrency. Engine types are `Sendable` value types; coordinator is `@MainActor`.

## Testing Strategy
- **unit tests** in `Tests/ControlAppKitTests`, every task.
- **visual snapshots**: `swift run SnapshotTool` (or test) renders each pane via offscreen `NSHostingView` + `cacheDisplay` to
  `build/snapshots/*.png` — headless, no TCC/LaunchServices needed. Used for UI tasks.
- No UI e2e framework.

## Progress Tracking
- mark `[x]` immediately; ➕ for new tasks; ⚠️ for blockers; keep plan in sync.

## Solution Overview
SwiftPM package, **macOS 15+** (`.defaultLaunchBehavior(.suppressed)`, `MenuBarExtra`, `@Observable`):
- `ControlAppKit` (library): models, tree, engines, store, sources, actions, coordinator, view-models, design tokens.
- `ControlAppUI` (library, depends on Kit): DesignSystem, MainWindow, Sidebar, Panes, Editors, MenuBar views.
- `ControlApp` (executable): only the `@main` App struct (`MenuBarExtra` + `Window(id: "main")`) using ControlAppUI.
- `SnapshotTool` (executable, depends on ControlAppUI): renders panes to PNG via offscreen `NSHostingView` in a borderless `NSWindow` + `cacheDisplay(in:to:)` (ImageRenderer cannot draw AppKit-backed List/Table/TextField/Slider).
- `scripts/build-app.sh` + `Resources/Info.plist`: assemble `build/ControlApp.app`, ad-hoc sign.

## Technical Details
**Design tokens (from skill):** blue `#2fa8f7`, purple `#5d77f9`, pink `#af85f5`, dark-blue `#0e1e4d`, muted-blue `#323f68`,
white `#ffffff`, black `#000000`, ghost-gray `#e4e5eb`, lightest-gray `#ededed`, muted-gray `#ced0d9`, light-gray `#aaaebd`,
medium-gray `#666a80`, dark-muted-gray `#909090`, pale-blue `#eef2fb`, lightest-blue `#dfe4fe`, light-blue `#c5d3f4`,
medium-blue `#9fb2e8`, red `#f96c5d`, orange `#f8a23a`. Spacing 4/8/16/24/32/40/48/64/80/96. Radii 4/16/20/32/40.
Durations 0.1/0.15/0.25/0.35/0.5 ease-in-out. Buttons: PRIMARY/SECONDARY/INVERTED/INVERTED_TRANSPARENT/TRANSPARENT/LINK;
sizes SMALL 24/16, NORMAL 38/40, LARGE 50/48, HUGE 60/24; disabled bg muted-gray. Card: 2px ghost-gray border, radius 20, padding 32.
Input: 1px muted-gray border, radius 16, min-height 46. Layout: dark-blue sidebar, pale-blue content radius 40.

**Models**
- `ContextItem { id: UUID, parentID: UUID?, name, iconColor: CZColorToken }`
- `Rule { id, type: RuleType, parameter: [String:String], contextID, confidence 0...1, description, negate, enabled }`
- `ActionItem { id, type: ActionType, parameter: [String:String], contextID, when: .arrival|.departure|.both, delay: TimeInterval, enabled, description }`
- `Settings { enableSwitching=true, switchSmoothing=true, minimumConfidence=0.75, useDefaultContext=false, defaultContextID?,
  allowMultipleActiveContexts=false, restorePersistentContext=true, persistentContextIDs, updateInterval=10s,
  menuBarDisplay=.iconAndName, enabledSources: Set<SourceID>, notificationsEnabled=true, startAtLogin=false }`

**Confidence**: for each matching rule (c) on context X and each D ∈ subtree(X): `acc[D] *= 1 − c·(1 − 0.03·(depth(D) − depth(X)))`;
`guess[D] = 1 − acc[D]`; no matching rule → 0. Rule matches if `source.matches(rule) XOR negate`; ignored if rule disabled,
source disabled, or source has no data.

**Switching** (per evaluation, set-based for both modes):
- switching disabled or sticky forced → no change.
- target set: single mode = {argmax guess ≥ threshold}; multi mode = {all ≥ threshold}.
- empty target + useDefaultContext → {defaultContext}, applied immediately (bypasses smoothing); empty and no default → keep current.
- smoothing on: `toActivate = target − current`, `toDeactivate = current − target`; each pending candidate set is intersected
  with the previous cycle's; changes are applied only for elements present in two consecutive cycles. `smoothCounter = 0`
  when nothing pending else 1. Smoothing off → apply immediately.
- single mode with smoothing: a confirmed deactivation is held back only while a replacement activation is still
  unconfirmed; with no activation candidate (target already active, e.g. two active contexts after multi mode was
  turned off) the extra contexts are deactivated after the usual two cycles.
- `minimumConfidence` is clamped to 0.5...1.0 when settings are decoded (same range as the General pane).
- `updateInterval` is clamped to 1...300 s when settings are decoded (`Settings.updateIntervalRange`, shared with the
  General pane); `TaskRepeatingTimer` clamps to the same range, so no interval is too long to sleep for.

**Transition** `plan(fromActive: Set<UUID>, toActive: Set<UUID>, tree, actions)`:
- closure(S) = S ∪ ancestors(S). departures = closure(old) − closure(new), deepest first; arrivals = closure(new) − closure(old), shallowest first.
- `.both` actions fire in either phase; disabled skipped; actions with a negative, non-finite or longer than
  86400 s delay (`ActionItem.maximumDelay`) skipped (and reported in the event log at load).
- departure actions sorted by delay **descending**, each scheduled at its own delay; `maxDelay` = largest departure delay;
  arrival actions start after `maxDelay`, sorted ascending by delay, each at `maxDelay + delay`.
- Launch: restored persistent context set without arrival actions. Manual force: full transition.
- Execution: actions run strictly one after another. An action starts at its `fireAfter` or when the previous action
  has finished, whichever is later, so all departures complete before the first arrival starts.
- Superseded actions: a planned action that has not started is dropped when a later change (transition, context
  moved, context removed) makes it moot — an arrival of a context no longer in closure(active) or no longer in the
  tree, or a departure of a context that is in closure(active) again. Other pending actions are kept.
- Bounce netting: when a change drops every pending action of a context's arrival phase before any of them had its
  turn, the context is left out of the departures of the plan made for that change (it was never entered); when it
  drops every pending action of a departure phase that had not begun, the context is left out of the arrivals (it was
  never left). Home → Work → Home within Home's departure delay therefore runs nothing; the same holds for moving a
  context away and back. A phase has "begun" once one of its actions was taken off the queue; then the counterpart
  runs as usual. A context with no actions for the phase has nothing pending and is never netted out.
- Lookup at fire time: a pending action is identified by id and read from the current `actions` when its turn comes.
  It runs in its current form; it is skipped and logged when it no longer exists, is disabled, has an invalid delay,
  belongs to another context, or no longer fires in the planned phase.
- Action watchdog: `perform` is raced against a time limit (`withTimeout`); on expiry the coordinator logs an error
  and goes on with the next action, the abandoned task is cancelled but not waited for. Limit = `actionTimeout`
  (60 s, injectable), or `ActionHandler.timeLimit(parameter) + 5 s` when that is longer (shell/AppleScript timeout,
  pause music 2 × 10 s, speech allowance), so self-limiting handlers stop themselves first.
- Reparenting (`reparentContext`, or `updateContext` with a new parent): if closure(active) changes, departure actions
  run for `closure_old − closure_new` (walked in the old tree) and arrival actions for `closure_new − closure_old`
  (walked in the new tree), with the usual delays; the active set itself is unchanged and no notification is posted.
  Removing a context runs no actions.

**Storage**: `~/Library/Application Support/ControlApp/{contexts,rules,actions,settings}.json` (dir injectable).
A save encodes and writes all four files to temporary files, then renames them into place (contexts last); a failure
while encoding or writing leaves the previous save untouched.

**Sources**: enabled sources refresh concurrently each tick. Shell-script and host-availability sources track only
enabled rules. `start()` is idempotent for every source (only Wi-Fi implements it: it asks for Location only while
the authorization is undetermined).

**Triggers**: timer every `updateInterval`, plus immediate `tick()` on wake (`NSWorkspace.didWakeNotification`),
WiFi/network change, app launch/terminate notifications (via injectable `TriggerSource`).

**Shell scripts** (source + action): run off main actor with timeout (default 5 s, kill on expiry).
The `timeout` parameter of the shell and AppleScript actions must be greater than 0 and at most
`ActionItem.maximumTimeout` (3600 s); anything else is `invalidParameter("timeout")`, in the editor and at run time.

**AppleScript action**: run out of process with `/usr/bin/osascript -e <script>` through the same command runner,
optional `timeout` parameter (default 5 s, kill on expiry); a nonzero exit is an error. Never runs on the main actor.
The runner keeps the first 4 KB of standard error for this call (`runCapturingErrorOutput`; shell rules and shell
actions still discard all output); a script error throws `ActionError.failed(<that text>)`, `exitStatus` only when
nothing was printed.

**Speak action**: stopped and reported as failed if speech has not ended after max(30 s, 0.5 s × characters)
(`SpeakAction.speechTimeout`); the race is `withTimeout`, whose cancellation stops the synthesizer.

**Notification action**: checks the authorization status and throws when not authorized instead of awaiting
`requestAuthorization` (an unanswered prompt would block the action queue); when undetermined it starts the
request without waiting. Authorization is requested at coordinator start when notifications are enabled.

**General pane interval**: stepper and field changes are staged in `GeneralSettingsModel.stageUpdateInterval` and
saved after 300 ms without a further change (macOS reports no begin/end of a held stepper). The model registers
with the coordinator (`registerPendingEdits`, held weakly) and `AppDelegate.applicationWillTerminate` calls
`coordinator.commitPendingEdits()`, so a value staged right before quitting is saved even with the window closed.

## What Goes Where
- **Implementation Steps**: code, tests, bundle script, docs in this repo.
- **Post-Completion**: live launch, permission prompts.

## Implementation Steps

### Task 1: Package scaffold, placeholder app, design tokens

**Files:**
- Create: `Package.swift`, `.gitignore`
- Create: `Sources/ControlApp/ControlAppMain.swift` (placeholder `@main` MenuBarExtra with Quit)
- Create: `Sources/ControlAppKit/Design/CZTokens.swift`
- Create: `Tests/ControlAppKitTests/CZTokensTests.swift`

- [x] Package.swift: tools 6.x, macOS 15, Swift 6 mode, targets ControlAppKit / ControlApp / ControlAppKitTests
- [x] write tests: each color token hex exactly as in Technical Details; spacing scale; radii; durations
- [x] implement `CZColorToken` (hex + RGB), `CZSpacing`, `CZRadius`, `CZDuration`
- [x] `swift build` + `swift test --no-parallel` pass

### Task 2: App bundle script and Info.plist

**Files:**
- Create: `scripts/build-app.sh`, `Resources/Info.plist`
- Create: `Tests/ControlAppKitTests/InfoPlistTests.swift`

- [x] write test: Info.plist parses and contains CFBundleIdentifier `me.ohlz.ControlApp`, LSMinimumSystemVersion 15.0, LSUIElement true,
      NSLocationWhenInUseUsageDescription, NSLocationUsageDescription, NSAppleEventsUsageDescription
- [x] add Info.plist; script: `swift build -c release`, assemble `build/ControlApp.app` (MacOS, Info.plist; no .icns — SF Symbol menu-bar icon), `codesign -s -`, print path
- [x] run script; verify bundle with `plutil -lint` and `codesign -dv`
- [x] tests pass

### Task 3: Models and context tree

**Files:**
- Create: `Sources/ControlAppKit/Model/{ContextItem,Rule,ActionItem,Settings,ContextTree}.swift`
- Create: `Tests/ControlAppKitTests/{ContextTreeTests,ModelCodingTests}.swift`

- [x] write tests: depth, subtree traversal, ancestors, closure(set), reparent rejects cycles, recursive removal returns removed IDs
- [x] write tests: Codable round-trip; Settings defaults
- [x] implement models + `ContextTree`
- [x] tests pass

### Task 4: Confidence engine

**Files:**
- Create: `Sources/ControlAppKit/Engine/ConfidenceEngine.swift`, `Tests/ControlAppKitTests/ConfidenceEngineTests.swift`

- [x] write tests: single rule; noisy-OR (0.6, 0.5 → 0.8); child decay (0.8 at depth+1 → 0.776; +2 → 0.752); negate; disabled rule; disabled source; empty
- [x] implement `ConfidenceEngine.guesses(rules:isMatch:tree:) -> [UUID: Double]`
- [x] tests pass

### Task 5: Switching engine

**Files:**
- Create: `Sources/ControlAppKit/Engine/SwitchingEngine.swift`, `Tests/ControlAppKitTests/SwitchingEngineTests.swift`

- [x] write tests: threshold; smoothing requires two consecutive cycles; candidate change mid-wait restarts (intersection empty); smoothing off immediate;
      default fallback immediate (no smoothing); keep current when nothing qualifies and no default; multi mode activate/deactivate;
      sticky blocks; switching disabled; no-op when target == current
- [x] implement `SwitchingEngine` (Sendable struct: pendingActivate, pendingDeactivate, smoothCounter; `evaluate(...) -> Decision{newActive}`)
- [x] tests pass

### Task 6: Transition planner

**Files:**
- Create: `Sources/ControlAppKit/Engine/TransitionPlanner.swift`, `Tests/ControlAppKitTests/TransitionPlannerTests.swift`

- [x] write tests: sibling switch (shared ancestor not departed); deepest-first departures, shallowest-first arrivals; multi-mode shared ancestor kept;
      `.both`; disabled skipped; departure descending delays; arrivals offset by maxDelay; nil→context (all arrivals)
- [x] implement `TransitionPlanner.plan(fromActive:toActive:tree:actions:) -> [ScheduledAction(action, phase, fireAfter)]`
- [x] tests pass

### Task 7: JSON persistence

**Files:**
- Create: `Sources/ControlAppKit/Store/ConfigStore.swift`, `Tests/ControlAppKitTests/ConfigStoreTests.swift`

- [x] write tests: round-trip in temp dir; missing → defaults; corrupt → defaults + `.bak` kept + error reported
- [x] implement `ConfigStore(directory:)`, atomic writes
- [x] tests pass

### Task 8: Evidence source framework + logic-only sources

**Files:**
- Create: `Sources/ControlAppKit/Sources/{EvidenceSource,SourceRegistry,CommandRunner}.swift`
- Create: `Sources/ControlAppKit/Sources/{TimeOfDay,ContextEvidence,ShellScript,HostAvailability}Source.swift`
- Create: `Tests/ControlAppKitTests/LogicSourcesTests.swift`

- [x] protocol: id, name, ruleTypes, status (.ok/.noData/.unauthorized(String)), start/stop, `refresh() async`, `matches(rule)`, `suggestions()`
- [x] write tests: time ranges incl. overnight + weekday/weekend/any/specific day; context source; shell exit 0 match / nonzero / timeout kill (fake runner); host reachability (fake prober)
- [x] implement with injected clock/runner/prober; real `ProcessCommandRunner` with timeout
- [x] tests pass

### Task 9a: Network sources (WiFi, IP address) + Location authorization

**Files:**
- Create: `Sources/ControlAppKit/Sources/{WiFi,IPAddress}Source.swift`, `Sources/ControlAppKit/System/{WiFiProbe,LocationAuthorizer,InterfaceProbe}.swift`
- Create: `Tests/ControlAppKitTests/NetworkSourcesTests.swift`

- [x] write tests: SSID/BSSID match; unauthorized → status `.unauthorized`, no match; nearby networks suggestions; IPv4 CIDR + IPv6 prefix match
- [x] implement sources + real CoreWLAN / CLLocationManager (`requestWhenInUseAuthorization`) / getifaddrs probes
- [x] tests pass

### Task 9b: Application sources

**Files:**
- Create: `Sources/ControlAppKit/Sources/{RunningApplication,ActiveApplication}Source.swift`, `Sources/ControlAppKit/System/WorkspaceProbe.swift`
- Create: `Tests/ControlAppKitTests/AppSourcesTests.swift`

- [x] write tests: bundle-id match running / frontmost; suggestions list
- [x] implement with NSWorkspace probe
- [x] tests pass

### Task 9c: Hardware sources

**Files:**
- Create: `Sources/ControlAppKit/Sources/{Power,Monitor,MountedVolume,USB,AudioOutput}Source.swift`, `Sources/ControlAppKit/System/HardwareProbes.swift`
- Create: `Tests/ControlAppKitTests/HardwareSourcesTests.swift`

- [x] write tests: AC vs battery; monitor by name/ID; volume by name; USB vendor/product id; audio output device by name
- [x] implement with IOKit (IOPS, IOUSB registry), NSScreen, FileManager mounted volumes, CoreAudio default output
- [x] tests pass

### Task 10a: Actions — apps, URLs, scripts

**Files:**
- Create: `Sources/ControlAppKit/Actions/{ActionPerformer,SystemActuator}.swift`
- Create: `Sources/ControlAppKit/Actions/{OpenApplication,OpenURL,QuitApplication,ShellScript,AppleScript}Action.swift`
- Create: `Tests/ControlAppKitTests/AppActionsTests.swift`

- [x] write tests: correct actuator call per action; invalid parameter error; shell timeout
- [x] implement registry + actuator protocol + real NSWorkspace/Process/NSAppleScript actuator
- [x] tests pass

### Task 10b: Actions — system

**Files:**
- Create: `Sources/ControlAppKit/Actions/{Speak,Mute,Notification,DesktopBackground,WiFiPower}Action.swift`
- Create: `Tests/ControlAppKitTests/SystemActionsTests.swift`

- [x] write tests: speak text; mute on/off/toggle; notification title/body; wallpaper path validation; WiFi on/off
- [x] implement (NSSpeechSynthesizer/AVSpeech, CoreAudio mute, UNUserNotificationCenter, NSWorkspace.setDesktopImageURL, CWInterface.setPower)
- [x] tests pass

### Task 11: Coordinator

**Files:**
- Create: `Sources/ControlAppKit/{ControlAppCoordinator,TriggerSource}.swift`, `Sources/ControlAppKit/Log/EventLog.swift`
- Create: `Tests/ControlAppKitTests/CoordinatorTests.swift`

- [x] write tests (fakes): tick → guesses → switch → actions in planned order with timings; force (+sticky / unstick); toggle switching;
      launch restore fires no arrival actions; wake/network trigger causes immediate tick; context removal cascades rules/actions + clears default/persistent IDs;
      edits persisted; log ring buffer (cap 500)
- [x] implement `@MainActor @Observable ControlAppCoordinator`
- [x] tests pass

### Task 12: CloudZone SwiftUI components + snapshot tool

**Files:**
- Modify: `Package.swift` (add `ControlAppUI` library and `SnapshotTool` executable targets; `ControlApp` depends on `ControlAppUI`)
- Create: `Sources/ControlAppKit/Design/CZButtonSpec.swift`, `Sources/ControlAppUI/DesignSystem/{Color+CZ,CZButtonStyle,CZCard,CZTextFieldStyle,CZToggleStyle}.swift`
- Create: `Sources/SnapshotTool/main.swift`
- Create: `Tests/ControlAppKitTests/CZButtonSpecTests.swift`

- [x] write tests: variant → bg/fg/hover tokens; size → min-height/radius; disabled → muted-gray
- [x] implement spec + SwiftUI styles; SnapshotTool renders a component gallery PNG
      (➕ also `CZAlertBanner` error/warning, `CZComponentGallery`, switch toggle; `swift run SnapshotTool [scene…] [--appearance light|dark|both] [--out DIR]`)
- [x] tests pass, snapshot generated (`build/snapshots/gallery-{light,dark}.png`)

### Task 13a: Window shell + General pane
- **Files:** `Sources/ControlAppUI/{MainWindow,Sidebar}.swift`, `Sources/ControlAppUI/Panes/GeneralPane.swift`, `Sources/ControlAppKit/ViewModels/GeneralSettingsModel.swift`, tests
- [x] write tests: GeneralSettingsModel (threshold clamp 0.5–1.0, interval 1–300 s, default context picker options, start at login via injectable `LoginItemService`)
- [x] implement dark-blue sidebar (active item blue pill), pale-blue content radius 40, General pane
      (➕ `LoginItemService` + `MainAppLoginItemService` (SMAppService.mainApp) in `System/LoginItemService.swift`; `Panes/PaneContainer.swift` (header + scroll + placeholder pane); `PreviewFixtures` sample coordinator for snapshots)
- [x] tests pass, snapshot (`build/snapshots/{main-window,general}-{light,dark}.png`)

### Task 13b: Contexts pane
- **Files:** `Sources/ControlAppUI/Panes/ContextsPane.swift`, `Sources/ControlAppUI/Editors/ContextEditor.swift`, `Sources/ControlAppKit/ViewModels/ContextOutlineModel.swift`, tests
- [x] write tests: outline flattening with depth/indent, confidence %, reparent drag validation (no cycles), remove confirmation lists children
- [x] implement tree list with confidence bars, add/edit (name + color token)/remove
      (➕ threshold tick on each bar, "Active"/"forced" badges, drag a row onto another to nest / onto the column header for top level;
      editor offers `ContextOutlineModel.iconColorOptions` — tokens visible on light and dark-blue surfaces)
- [x] tests pass, snapshot (`build/snapshots/{contexts,context-editor}-{light,dark}.png`)

### Task 13c: Rules pane
- **Files:** `Sources/ControlAppUI/Panes/RulesPane.swift`, `Sources/ControlAppUI/Editors/RuleEditor.swift`, `Sources/ControlAppKit/ViewModels/RuleEditorModel.swift`, tests
- [x] write tests: validation per rule type (CIDR, time range, non-empty), suggestions from source, confidence default 0.75
      (➕ also source alerts unauthorized/disabled/unavailable, live match state rows, save/update/remove/toggle)
- [x] implement table (match status dot, description, context, confidence, negate) + editor sheet
      (➕ `RuleTypeInfo.catalog` with per-type fields; card-based table with inline negate checkbox + enable switch and
      status legend; warning `CZAlertBanner` per unauthorized/disabled source; editor offers source suggestions and
      "Scan for networks" for Wi-Fi types; empty description saved as a parameter summary;
      `PreviewFixtures` gained an unauthorized Wi-Fi source, preview suggestions and a disabled rule)
- [x] tests pass, snapshot (`build/snapshots/{rules,rule-editor}-{light,dark}.png`)

### Task 13d: Actions pane
- **Files:** `Sources/ControlAppUI/Panes/ActionsPane.swift`, `Sources/ControlAppUI/Editors/ActionEditor.swift`, `Sources/ControlAppKit/ViewModels/ActionEditorModel.swift`, tests
- [x] write tests: parameter validation per action type; when/delay defaults; "Test action" calls performer
      (➕ validation delegates to each handler's `validate()`; delay 0–3600 s; running-app bundle ID suggestions; save/update/remove/toggle; row texts)
- [x] implement table + editor sheet
      (➕ `ActionTypeInfo.catalog` with per-type fields; card table: icon + description/type, context, when badge, delay, enable switch;
      "Test action" in toolbar, row menu and editor with `CZAlertBanner` (new `.success` kind); running-app chips for bundle IDs;
      shared `CZSwitchToggleStyle` now honours `labelsHidden()` (fixes tall rows), RulesPane height workaround removed;
      `PreviewFixtures` uses `.standard` performer with no-op actuators)
- [x] tests pass, snapshot (`build/snapshots/{actions,action-editor,action-editor-script}-{light,dark}.png`)

### Task 13e: Evidence Sources + Advanced panes
- **Files:** `Sources/ControlAppUI/Panes/{EvidenceSourcesPane,AdvancedPane}.swift`, tests for any VM logic
- [x] write tests: source list rows (enabled, status text incl. unauthorized with "Grant access" hint)
      (➕ `EvidenceSourcesModel` + `AdvancedSettingsModel` in `ControlAppKit/ViewModels`: rule-type titles, rule counts,
      "Turned off" state (unauthorized wins), toggle persists `enabledSources`; log rows newest first, level → token,
      pause freezes the list and counts hidden entries, clear while paused)
- [x] implement sources list; Advanced (multiple active contexts, log viewer with pause/clear)
      (➕ card table: icon, name + rule types, rule count, status dot/text + reason + "Grant access" (Location Services link,
      shared with RulesPane via `EvidenceSourcesModel.locationServicesSettingsURL`), enable switch; Advanced: multiple
      active contexts, configuration folder + "Reveal in Finder" (`coordinator.configurationDirectory`), event log card
      with Pause/Resume + Clear, auto-scroll to newest unless paused. "Restore contexts at launch" stays on General only.
      `coordinator.log(_:level:)` made public; `PreviewFixtures` registers stand-ins for all 13 built-in sources
      (Wi-Fi unauthorized, Host Availability no data, USB/Shell Script off) plus sample log lines; `PlaceholderPane` removed)
- [x] tests pass, snapshot (`build/snapshots/{sources,advanced}-{light,dark}.png`)

### Task 14: Menu bar extra
- **Files:** `Sources/ControlAppUI/MenuBar/MenuBarContent.swift`, Modify `Sources/ControlApp/ControlAppMain.swift`, `Sources/ControlAppKit/ViewModels/MenuBarModel.swift`, tests
- [x] write tests: title per menuBarDisplay; force-context hierarchy entries; sticky label
      (➕ icon colour, header lines, switching toggle, Evaluate now; coordinator "Switched to …" notification on/off)
- [x] implement icon tinted with context color; menu (active contexts, Force context submenu, Stick forced contexts, Enable/Disable switching,
      Open ControlApp via `openWindow(id:)` + `NSApp.activate()`, Quit); main window `.defaultLaunchBehavior(.suppressed)`
      (➕ `MenuBarModel`; `MenuBarLabel` uses a non-template palette SF Symbol; "Evaluate now" item; `AppDelegate` owns the
      single `ControlAppCoordinator.live()`, starts it at launch, stops it on terminate; coordinator gained an injectable
      `notifier` (SystemControlActuator) posting "Switched to <names>" when `notificationsEnabled`, authorization requested at start;
      Advanced pane card buttons use SECONDARY (INVERTED had no visible pill on white cards); `menu-bar` snapshot via `MenuBarPreview`)
- [x] tests pass; bundle builds (`build/snapshots/menu-bar-{light,dark}.png`)

### Task 15: Verify acceptance criteria
- [x] all Overview requirements implemented; edge cases handled
      (audited against Technical Details: noisy-OR + 0.03 depth decay (clamped ≥ 0), negate/disabled rule/disabled source/no data ignored;
      set-based switching with two-cycle smoothing, default fallback bypassing smoothing, keep-current, multi mode, sticky, ties;
      transition closure walk, `.both`, disabled skipped, departure delays descending + arrivals offset by maxDelay; launch restore without
      arrivals; atomic JSON store in `~/Library/Application Support/ControlApp`; timer + wake/network/app triggers; shell timeout 5 s with kill;
      system font only, no ad-hoc colours in UI/App targets. Headless smoke test (throwaway package in the session scratchpad depending on this
      package, notifications off because a CLI has no app bundle): `ControlAppCoordinator.live(store:)` on a temp dir → 13 sources registered
      and enabled on first launch, `start()` switched to Office (0.90) and ran its arrival shell action, Wi-Fi `.unauthorized` (no Location grant),
      force Home, `stop()`; relaunch restored Home with no arrival action. No code gaps found.)
      ⚠️ Not implemented (not in plan scope): waiting for screen-saver exit / screen unlock before running actions.
- [x] `swift test --no-parallel`, `swift build -c release`, `scripts/build-app.sh`, snapshot tool — all outputs shown
      (341 tests / 42 suites passed; release build complete; bundle `build/ControlApp.app` passes `plutil -lint` and `codesign --verify --strict`, adhoc arm64;
      SnapshotTool wrote 26 PNGs to `build/snapshots/`)

### Task 16: [Final] Update documentation
- [x] README.md (build/run, architecture, not-implemented-yet list)
      (➕ requirements, permissions, config location, confidence/switching/transition summary, rule and action type tables
      with parameters taken from `RuleTypeInfo.catalog` / `ActionTypeInfo.catalog`; not-implemented list includes the screen-saver/unlock wait noted in Task 15)
- [x] move this plan to `docs/plans/completed/` (not moved by the agent - the exec harness moves the plan file)

## Post-Completion
**Manual verification**:
- launch `build/ControlApp.app` (agent sandbox blocks LaunchServices): `open build/ControlApp.app`
- grant Location (WiFi SSID) and Automation (AppleScript) when prompted
- ad-hoc signing changes code identity per build → TCC grants may re-prompt after rebuilds
- create Home/Work contexts with WiFi rules; verify switching and menu-bar tint in light/dark

**Not implemented yet**: privileged-helper actions (firewall, sharing services, Time Machine, display/system sleep),
app-specific AppleScript actions for Music/Messages/Mail, Bluetooth, map-based location rule, ambient light, laptop lid,
Bonjour, DNS/search-domain and remote desktop sources, in-app updates, waiting for screen-saver exit / screen unlock before running actions.
