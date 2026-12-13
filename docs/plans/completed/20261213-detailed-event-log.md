# Detailed Event Log

## Overview

Add a **Detailed log** checkbox to the Event log card in the Advanced pane. When the checkbox is on, the
event log shows an exhaustive trace of what the app does: trigger events, source status changes, rule
evaluation results, switching decisions, context transitions, and action scheduling/results. When it is
off, the log keeps today's concise output (context switches, action results, errors).

The immediate motivation is debugging: a call happened but the `pauseMusic` action did not pause the
music. The current log does not show whether the microphone rule matched, whether the OnMeeting context
was entered, whether the action was planned, or why it did not run. The detailed log must answer those
questions without a debugger.

Scope decisions from planning:

- purpose: debug behavior, not a permanent audit trail;
- coverage: everything (rules, sources, triggers, switching decisions, contexts, actions);
- persistence: the checkbox is stored in `settings.json`;
- output: in-app event log only, no log file;
- action diagnostics are in scope: pauseMusic reports which players were running and scripted;
- approach A: detailed entries carry a `detailed` flag and the UI filters them. Entries are always
  recorded while the log exists, so toggling the checkbox can reveal recent detailed entries even if
  the checkbox was off when they happened;
- detailed entries are bounded separately, so they cannot push normal entries out of the log;
- rule and source lines are change-only, with a baseline snapshot after first evaluation, a cleared
  log, or enabling the checkbox, so a 10-second timer and app switching do not flood the log.

## Context (from discovery)

- `Sources/ControlAppKit/Log/EventLog.swift` holds `LogLevel`, `LogEntry` and the ring buffer
  `EventLog`.
- `Sources/ControlAppKit/ControlAppCoordinator.swift` owns the log, `log(_:level:)`,
  `tick(triggeredBy:)`, `evaluate()`, `recomputeConfidences()`, `performPendingActions`,
  `schedule(_:)`, `transition(to:reason:)`, `cancelSupersededActions()` and settings.
- `Sources/ControlAppKit/Model/Settings.swift` is the Codable settings struct; new keys must decode
  with defaults when missing.
- `Sources/ControlAppKit/Sources/SourceRegistry.swift` evaluates rules (`match` returns `nil` for
  no source, disabled source, non-`.ok` status or no definite object answer), refreshes sources and
  knows source status.
- `Sources/ControlAppKit/Engine/SwitchingEngine.swift` decides the target set and exposes
  `pendingActivate`, `pendingDeactivate` and `smoothCounter` after each evaluation.
- `Sources/ControlAppKit/ViewModels/RuleEditorModel.swift` is in the Kit target and already contains
  rule naming logic (`summary`, `rowSummary`, `sentence`, `listTitle`, `storedDescription`) and
  `RuleTypeInfo`.
- `Sources/ControlAppKit/ViewModels/AdvancedSettingsModel.swift` backs the Advanced pane and maps
  `LogEntry` to `LogRow`.
- `Sources/ControlAppUI/Panes/AdvancedPane.swift` renders `EventLogCard` with the log list,
  Pause and Clear.
- `Sources/ControlAppKit/Actions/ActionPerformer.swift` defines `ActionHandler`;
  `PauseMusicAction` lives in `Sources/ControlAppKit/Actions/PauseMusicAction.swift`.
- Tests: Swift Testing suites in `Tests/ControlAppKitTests/`: `AdvancedSettingsModelTests`,
  `CoordinatorTests`, `ModelCodingTests`, `SwitchingEngineTests`,
  `RuleEditorModelTests`, `SourceRegistryMatchingTests`, `VisibilitySweepTests`.
- Conventions: Swift 6, Swift Testing, TDD (CLAUDE.md), settings persist via `updateSettings`,
  comments in English.

## Development Approach

- **testing approach**: TDD. Write the failing test first, watch it fail, then implement.
- work on a feature branch in a git worktree, never on `main` (Task 0)
- complete each task fully before moving to the next
- make small, focused changes
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- run tests after each change: `swift test --no-parallel` (needs `dangerouslyDisableSandbox: true`;
  SwiftPM's own sandbox fails in this environment)
- maintain backward compatibility: an existing settings.json without the new key must decode

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
  - Settings coding: default value and round-trip of the new flag
  - EventLog: the `detailed` flag and separate eviction of normal/detailed entries
  - Coordinator: detailed entries are recorded whatever the setting is; normal entries stay
    byte-identical to today's
  - AdvancedSettingsModel: the filter shows/hides detailed entries, hidden counts respect the filter,
    pause/clear keep working, toggling while paused
  - RuleDisplayText: user descriptions and summaries never contain bundle IDs
  - Visibility sweep: detailed entries are checked with the filter on as well
- apply the swift-testing-pro skill rules to tests; reference files:
  `/Users/oleggohman/.claude/skills/swift-testing-pro/references/core-rules.md`,
  `writing-better-tests.md`, `async-tests.md`, `new-features.md`
- **e2e tests**: none in this project

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

Use approach A: a persisted `detailedLog` setting and a `detailed` flag on `LogEntry`.

- `Settings.detailedLog` (default `false`) persists the checkbox. Decoding a missing key keeps the
  default, so existing configurations are untouched.
- `LogEntry.detailed` and `EventLog.append(_:level:detailed:date:)` record whether an entry belongs to
  the verbose trace. `EventLog.append` gets `detailed: Bool = false`, so existing callers do not
  change.
- `EventLog` bounds the two kinds separately: up to `capacity` normal entries and up to
  `detailedCapacity` detailed entries. Eviction removes the oldest entry of the same kind. A flood of
  detailed entries can never evict normal ones.
- `ControlAppCoordinator.logDetail(_:level:)` appends a detailed entry. It is independent of
  `log(_:level:)`, so normal output is unchanged whether the checkbox is on or off. Detailed entries
  are always recorded; the checkbox only filters the view. This is deliberate: a user can reproduce a
  problem, then turn the checkbox on and inspect what happened.
- `AdvancedSettingsModel.showsDetailedLog` is bound to `coordinator.settings.detailedLog` and persists
  through `updateSettings`. `logRows`, `hiddenEntryCount` and `logSummary` use the filtered
  entry list. `frozenEntries` stays unfiltered; the filter is applied when reading, so toggling
  while paused works.
- `EventLogCard` gets a "Detailed log" toggle in its toolbar with a caption explaining that it shows
  rule evaluations, source changes, triggers, switching decisions and action scheduling.
- `RuleDisplayText` is extracted from `RuleEditorModel` into the Kit, following the existing
  `ActionDisplayText` pattern. `RuleEditorModel` delegates to it. Rule lines never use raw
  `rule.description` blindly and never expose bundle IDs.
- Rule, source, trigger, timer and switching-outcome lines are change-only: the coordinator remembers
  the last logged state and logs only transitions. A baseline snapshot of source statuses and enabled
  rule states is emitted on first evaluation, after `clearLog()`, and when the checkbox is turned
  on; change memos reset at the same points. This keeps the log useful and small.
- Action diagnostics use a `report` callback so lines arrive as the action runs and survive
  failures/timeouts. `PauseMusicAction` reports players by name (Apple Music, Spotify), never by
  bundle ID.

## Technical Details

- New setting: `public var detailedLog = false`, added to `CodingKeys` and `init(from:)` with
  `decodeIfPresent ?? d.detailedLog`.
- `LogEntry` gets `public let detailed: Bool`. `EventLog.append` signature becomes
  `append(_ message: String, level: LogLevel = .info, detailed: Bool = false, date: Date = Date())`.
- `EventLog` gains `detailedCapacity` (default 500) and evicts the oldest entry of the same kind:
  - normal append: evict normal if normal count &gt; capacity;
  - detailed append: evict detailed if detailed count &gt; detailedCapacity.
  The `entries` doc comment is updated: total entries can reach `capacity + detailedCapacity`.
- `ControlAppCoordinator.logDetail(_ message: String, level: LogLevel = .info)` appends a detailed
  entry stamped with `now()`. It is independent of `log(_:level:)`; normal entries are byte-identical
  to today's.
- Detailed logging points (all via `logDetail`, all only in coordinator methods):
  - trigger folded into a running evaluation (event name); other triggers add no line here, and the
    switching-outcome line names the trigger event that caused the evaluation when there was one;
  - smoothing follow-up scheduled. Periodic timer ticks add no line;
  - source status changes (name and status, including `.unauthorized` reason text);
  - rule results, only when the result changes: rule label (via `RuleDisplayText`), type,
    effective result after `negate`, confidence;
  - switching outcome: confidences, threshold, target set, reason, and whether the active set
    changed; only when the outcome changes;
  - transition: target context set, planned actions with phase and delay, and actions that were not
    planned (disabled, invalid delay, wrong phase);
  - action job start and extra result data (duration, job id); normal result lines stay as today;
  - dropped pending actions with action label and context;
  - action diagnostics from conforming handlers (pauseMusic players).
- Rule lines are produced only inside `evaluate()` after `registry.refresh`, by wrapping the
  `isMatch` closure for that evaluation. They are not produced from `recomputeConfidences()`,
  which is also called from `init`, `updateSettings`, `rulesDidChange` and
  `contextsDidChange`.
- The reason for an `unknown` rule result comes from a new `SourceRegistry` method that returns
  the reason: no source for the type, source disabled, `.noData`, `.unauthorized(reason)`, no
  definite answer from the objects, or no objects at all. `match` behavior is unchanged.
- `SwitchingEngine.Decision` gains `target` and a `reason` enum (`disabled`, `sticky`,
  `emptyTargetDefault`, `emptyTargetKeep`, `smoothingPending`, `applied`, `unchanged`) with
  tests. A mixed outcome (some contexts confirmed, others still pending) is represented by the
  pending sets alongside the reason. The coordinator logs these instead of duplicating
  threshold/tie-break logic.
- `AdvancedSettingsModel` filters entries with `entry.detailed == false || showsDetailedLog`.
  `logRows`, `hiddenEntryCount` and `logSummary` use that filtered list. `frozenEntries` stays
  unfiltered; the filter is applied when reading, so toggling while paused works.
- Action diagnostics: a handler can conform to `ActionDiagnostics`, which refines
  `ActionHandler`:

  ```
  public protocol ActionDiagnostics: ActionHandler {
      func perform(
          _ objects: [[String: String]],
          report: @escaping @Sendable @MainActor (String) -> Void
      ) async throws
  }
  ```
  The closure is `@escaping` and `@Sendable` because `withTimeout` runs the work in a detached
  task; calls from the handler are `await report(...)`. `ActionPerformer.perform(_:report:)` calls
  the method when the handler conforms and otherwise calls `perform`. `PauseMusicAction`
  implements `perform(_:report:)` and makes `perform(_:)` delegate to it with a no-op closure, so
  both paths share one implementation. The coordinator passes a closure that calls `logDetail`
  immediately, and `performWithWatchdog` passes it through, so lines reported before a failure or
  timeout are kept. After the watchdog gives up, the abandoned work may still report lines; that is
  accepted, and lines logged after the timeout message are marked as late. Handlers without
  diagnostics produce no extra entries.

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): code, tests and docs in this repository.
- **Post-Completion** (no checkboxes): manual UI verification in the running app.

## Implementation Steps

### Task 0: Create the feature worktree

**Files:**
- none (git operation)

- [x] create worktree `.claude/worktrees/detailed-event-log` on branch `feat/detailed-event-log`
  from `main` (needs `dangerouslyDisableSandbox: true` in this environment)
  (harness pre-created the worktree at this path on branch `detailed-event-log`; it is locked, so the
  branch name was kept as-is rather than renamed to `feat/detailed-event-log`)
- [x] copy this plan into the worktree at `docs/plans/20261213-detailed-event-log.md`
  (the plan already exists at this path in the worktree)
- [x] confirm the worktree is clean and the build works there
  (`swift build` completed successfully with `dangerouslyDisableSandbox: true`; the untracked plan
  file is the only pending item and is committed with this task)
- [x] all paths below are relative to the worktree root
  `/Users/oleggohman/Documents/GenAIProjects/Controlapp/.claude/worktrees/detailed-event-log`

### Task 1: Persist the detailed-log setting

**Files:**
- Modify: `Sources/ControlAppKit/Model/Settings.swift`
- Modify: `Tests/ControlAppKitTests/ModelCodingTests.swift`

- [x] add `public var detailedLog = false` to `Settings`
- [x] add `detailedLog` to `CodingKeys` and decode it with the default when missing
- [x] write tests: default is `false`
- [x] write tests: round-trip preserves `true` and `false`
- [x] write tests: decoding a legacy settings JSON without the key yields `false`
- [x] run `swift test --no-parallel` - must pass before next task

### Task 2: Mark detailed entries, bound them separately, add the coordinator API

**Files:**
- Modify: `Sources/ControlAppKit/Log/EventLog.swift`
- Modify: `Sources/ControlAppKit/ControlAppCoordinator.swift`
- Modify: `Tests/ControlAppKitTests/CoordinatorTests.swift`

- [x] add `public let detailed: Bool` to `LogEntry`
- [x] add `detailed: Bool = false` to `EventLog.append` and store it on the entry
- [x] add `detailedCapacity` (default 500) and per-kind eviction to `EventLog`; update the
  `entries` doc comment because the total can now exceed `capacity`
- [x] add `public func logDetail(_ message: String, level: LogLevel = .info)` to the coordinator,
  stamped with `now()`; keep `log(_:level:)` unchanged
- [x] write tests: an entry appended without the flag is not detailed
- [x] write tests: an entry appended with `detailed: true` is detailed and keeps id/date/level
- [x] write tests: `logDetail` appends a detailed entry and `log` appends a normal entry
- [x] write tests: a flood of detailed entries does not evict normal entries, and vice versa
- [x] run `swift test --no-parallel` - must pass before next task

### Task 3: Expose the checkbox in the Advanced settings model

**Files:**
- Modify: `Sources/ControlAppKit/ViewModels/AdvancedSettingsModel.swift`
- Modify: `Tests/ControlAppKitTests/AdvancedSettingsModelTests.swift`

- [x] add `showsDetailedLog` backed by `coordinator.settings.detailedLog`, persisting through
  `updateSettings`
- [x] add a `visibleEntries` helper that filters `detailed` entries when `showsDetailedLog` is off
- [x] use `visibleEntries` in `logRows`, `hiddenEntryCount` and `logSummary`; keep
  `frozenEntries` unfiltered and filter when reading
- [x] write tests: the setting defaults to off and persists through the model
- [x] write tests: detailed entries are hidden while off and visible while on
- [x] write tests: hidden counts and summary ignore hidden detailed entries
- [x] write tests: toggling the checkbox while paused updates the visible rows correctly
- [x] write tests: the hidden cutoff id comes from the unfiltered frozen entries, so a detailed
  entry frozen before new normal entries does not count as new
- [x] write tests: detailed entries are recorded even while `detailedLog` is off (recording is
  independent of the setting)
- [x] write tests: clear still empties the coordinator log and the visible rows
- [x] run `swift test --no-parallel` - must pass before next task

### Task 4: Extract a Kit-level rule display helper

**Files:**
- Create: `Sources/ControlAppKit/ViewModels/RuleDisplayText.swift`
- Create: `Tests/ControlAppKitTests/RuleDisplayTextTests.swift`
- Modify: `Sources/ControlAppKit/ViewModels/RuleEditorModel.swift`
- Modify: `Tests/ControlAppKitTests/RuleEditorModelTests.swift` (regression coverage)

- [x] create `RuleDisplayText` built from `applications: ApplicationCatalog` and
  `tree: ContextTree`
- [x] move `summary`, `rowSummary`, `sentence`, `listTitle` and `storedDescription` logic from
  `RuleEditorModel` into the helper; do not duplicate it
- [x] make `RuleEditorModel` delegate to the helper, following the existing `ActionEditorModel` /
  `ActionDisplayText` pattern
- [x] write tests: user description wins when present
- [x] write tests: app rules name apps, never bundle IDs
- [x] write tests: legacy 1.0.0-style descriptions do not leak bundle IDs
- [x] write tests: `contextActive` rows resolve the context name through the tree
- [x] run `swift test --no-parallel` (including existing `RuleEditorModelTests`) - must pass
  before next task

### Task 5: Log triggers, timer and source status changes

**Files:**
- Modify: `Sources/ControlAppKit/ControlAppCoordinator.swift`
- Modify: `Sources/ControlAppKit/Sources/SourceRegistry.swift`
  (only if needed to expose source status/name for messages)
- Modify: `Tests/ControlAppKitTests/CoordinatorTests.swift`
- Modify: `Tests/ControlAppKitTests/SourceRegistryMatchingTests.swift`
  (only if source status formatting is added)

- [x] log a trigger only when it is folded into a running evaluation (before the `isTicking`
  guard); routine triggers add no line
- [x] log the smoothing follow-up tick when it is scheduled; periodic timer ticks add no line
- [x] log source status changes only (name, status; include `.unauthorized` reason), not every
  refresh
- [x] keep the last logged status per source so repeated refreshes of the same status are silent
- [x] write tests: a trigger folded into an in-flight tick produces a detailed entry
- [x] write tests: an ordinary app-activation trigger produces no line
- [x] write tests: a source status change produces a detailed entry; repeated same status does not
- [x] run `swift test --no-parallel` - must pass before next task

### Task 6: Extend switching decisions and rule-result reasons

**Files:**
- Modify: `Sources/ControlAppKit/Engine/SwitchingEngine.swift`
- Modify: `Tests/ControlAppKitTests/SwitchingEngineTests.swift`
- Modify: `Sources/ControlAppKit/Sources/SourceRegistry.swift`
- Modify: `Tests/ControlAppKitTests/SourceRegistryMatchingTests.swift`

- [x] extend `SwitchingEngine.Decision` with `target` and a reason enum (`disabled`, `sticky`,
  `emptyTargetDefault`, `emptyTargetKeep`, `smoothingPending`, `applied`, `unchanged`); keep
  behavior unchanged
- [x] define how a mixed outcome is represented (some contexts confirmed, others still pending)
  (reason `applied` with non-empty `Decision.pendingActivate`/`pendingDeactivate`)
- [x] add a `SourceRegistry` method that returns why a rule is `unknown` (no source, source
  disabled, `.noData`, `.unauthorized`, no definite object answer, no objects); keep `match`
  behavior unchanged
  (`SourceRegistry.evaluate(_:enabledSources:) -> RuleEvaluation` with `.result(Bool)` or
  `.unknown(UnknownReason)`; `match` now derives from it)
- [x] write tests for every `Decision` reason, including the mixed smoothing case
- [x] write tests for every `unknown` reason from the registry
- [x] run `swift test --no-parallel` - must pass before next task

### Task 7: Log rule results and switching decisions

**Files:**
- Modify: `Sources/ControlAppKit/ControlAppCoordinator.swift`
- Modify: `Tests/ControlAppKitTests/CoordinatorTests.swift`
- Modify: `Tests/ControlAppKitTests/VisibilitySweepTests.swift`

- [x] produce rule result lines only from `evaluate()` after `registry.refresh`, by wrapping the
  `isMatch` closure; include rule label (via `RuleDisplayText`), type, result and confidence
- [x] log the effective result after `negate`, and mark negated rules in the line
- [x] log the `unknown` reason from the registry method added in Task 6
- [x] log the switching outcome after `switching.evaluate`: confidences, threshold, target set,
  reason, and whether the active set changed; log only when the outcome changes, naming the trigger
  event that caused the evaluation when there was one
- [x] emit a baseline snapshot of source statuses and enabled rule states on first evaluation,
  after `clearLog()`, and when `detailedLog` is turned on (the baseline appears on the next tick);
  reset the change memo at the same points, including the source-status memo from Task 5
- [x] prune change memos for removed rules
- [x] write tests: a rule result change produces a detailed entry with the rule label and result
- [x] write tests: a negated rule's line shows the effective result
- [x] write tests: an `unknown` result names the reason
- [x] write tests: repeated unchanged ticks add no detailed entries
- [x] write tests: a clear followed by a tick logs the baseline again
- [x] write tests: enabling `detailedLog` then ticking logs the baseline
- [x] write tests: a removed rule's memo is dropped, and a rule re-added with the same ID gets a
  fresh line
- [x] update the visibility sweep: with `showsDetailedLog` on, assert rule lines appear and no
  bundle IDs leak into `logRows`; update the stale "no rule lines" comment
- [x] run `swift test --no-parallel` - must pass before next task

### Task 8: Log transitions and action scheduling

**Files:**
- Modify: `Sources/ControlAppKit/ControlAppCoordinator.swift`
- Modify: `Tests/ControlAppKitTests/CoordinatorTests.swift`

- [x] log planned actions (phase, label, delay, context) from `schedule(_:)`, so context moves
  through `ancestorsDidChange(from:)` are covered too
- [x] log actions that were not planned (disabled, invalid delay, wrong phase) by label and context;
  use the `ActionItem.fires(in:)`/`hasValidDelay` rules, and note that invalid-delay actions
  already get a normal warning at load time, so the detailed line must not repeat it verbatim
- [x] log action job start and extra result data only where it adds beyond the normal lines
  (e.g. duration, job id); do not duplicate the normal success/failure lines
- [x] log dropped pending actions with action label and context
- [x] write tests: a transition produces detailed entries for the planned actions
- [x] write tests: a context move (reparent) produces detailed entries for the planned actions
- [x] write tests: an action that was not planned produces a detailed entry with the reason
- [x] write tests: a dropped pending action produces a detailed entry naming the action/context
- [x] write tests: a full transition's normal entries are identical with the checkbox on or off
- [x] run `swift test --no-parallel` - must pass before next task

### Task 9: Add pauseMusic diagnostics

**Files:**
- Modify: `Sources/ControlAppKit/Actions/ActionPerformer.swift`
- Modify: `Sources/ControlAppKit/Actions/PauseMusicAction.swift`
- Modify: `Sources/ControlAppKit/ControlAppCoordinator.swift`
- Modify: `Tests/ControlAppKitTests/AppActionsTests.swift`
- Modify: `Tests/ControlAppKitTests/CoordinatorTests.swift`
- Modify: `Tests/ControlAppKitTests/VisibilitySweepTests.swift`

- [x] add the `ActionDiagnostics: ActionHandler` protocol and `ActionPerformer.perform(_:report:)`;
  the coordinator passes a closure that calls `logDetail` immediately
- [x] make `PauseMusicAction` implement one code path used by both `perform` and the diagnostics
  method, reporting players by name (Apple Music, Spotify), never bundle IDs
  (per-player lines: "<player> is not running, not scripted", "<player> is running, pause script sent",
  "<player> is running, pause script failed: <reason>", plus "No supported player is running")
- [x] pass the report closure through `performWithWatchdog` so lines reported before a failure or
  timeout are kept; note that abandoned work may still report after the timeout
- [x] write tests: reporting lists running/scripted players
- [x] write tests: no supported player running is reported
- [x] write tests: lines reported before a failure or timeout are logged
- [x] write tests: a line reported after the watchdog timed out is marked as late
- [x] write tests: handlers without diagnostics produce no extra entries
- [x] update the visibility sweep for the new player lines (visible with `showsDetailedLog`)
- [x] run `swift test --no-parallel` - must pass before next task

### Task 10: Add the Detailed log checkbox to the Event log card

**Files:**
- Modify: `Sources/ControlAppUI/Panes/AdvancedPane.swift`
- Modify: `Tests/ControlAppKitTests/AdvancedSettingsModelTests.swift`
  (only if model behavior needs extra coverage)

- [x] add a "Detailed log" toggle to the `EventLogCard` toolbar, bound to `model.showsDetailedLog`
  (small checkbox-style `Toggle` between the title and Pause)
- [x] add a caption/help text explaining rule/source/trigger/switching/action traces
  (hover help on the checkbox, `EventLogCard.detailedLogHelp`, to keep the toolbar compact)
- [x] keep Pause and Clear behavior unchanged
- [x] empty-state text stays unchanged; detailed-only entries are hidden by the filter when the
  checkbox is off
- [x] decide and document the Clear button state when only hidden detailed entries exist
  (disabled, matching today's empty view, is acceptable)
  (decided: disabled; the rule moved into `AdvancedSettingsModel.canClearLog` = visible entries or
  paused-hidden new entries, so it is unit-tested)
- [x] write/update tests for any model behavior used by the toggle
- [x] run `swift test --no-parallel` - must pass before next task

### Task 11: Verify acceptance criteria

- [x] verify detailed entries appear for rules, sources, triggers, switching decisions, contexts and
  actions
  (acceptance test `ruleDrivenSwitchTracesEveryCategory` in CoordinatorTests: one rule-driven switch from
  a microphone trigger traces source status, rule result, switching decision with trigger, transition plan,
  planned action and action start)
- [x] verify normal log output is unchanged when the checkbox is off
  (normal entries are recorded independently of the setting; `ruleDrivenNormalEntriesDoNotDependOnSetting`
  added next to the existing forced-transition comparison)
- [x] verify no bundle IDs leak into detailed entries (visibility sweep)
  (`VisibilitySweepTests.eventLog` checks `logRows` with `showsDetailedLog` on; passes)
- [x] run full test suite: `swift test --no-parallel`
  (811 tests in 81 suites passed, 4 known issues, exit 0)

### Task 12: [Final] Update documentation

- [x] update README.md (it already documents the event log) to describe the Detailed log checkbox
  (new "Event log" section before "Configuration")
- [x] move this plan to `docs/plans/completed/` (relative to the worktree, then to the main
  checkout when the branch is merged)
  (skipped - the harness moves the plan after all phases finish)

## Post-Completion
*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**:
- launch the app, enable Detailed log in Advanced, start/end a call, and confirm the log shows the
  microphone rule evaluation, switching decision, OnMeeting entry, and the pause-music action result
  including which players were running/scripted
- reproduce the original problem and confirm the detailed entries explain why the music was not
  paused
