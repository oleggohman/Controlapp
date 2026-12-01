# ControlApp 1.2.0: "Bold" redesign (direction C), dark and light

## Overview
- Restyle the whole ControlApp UI to direction C, which the user picked on 2026-12-01 from the mockup canvas https://claude.ai/artifact/1QdhcYpCHawcchNVYTD9je (rows "C dark" and "C light").
  - Icon rail instead of the dark-blue sidebar.
  - A confidence ring for each context.
  - A compact rule list with a status dot, type icon, summary, target context, % and an enabled switch.
  - App tiles in the rule and action editors.
  - A menu-bar panel with tappable context rings.
- **Both themes**: every colour follows the system appearance (Aqua / Dark Aqua). There is no in-app theme switch (YAGNI).
- **No behaviour changes**:
  - Config files, engine, rules, actions and Sparkle stay as they are.
  - Every control that exists today is still reachable.
  - All 640 existing tests stay green.
- Release as **1.2.0**: signed, notarized and stapled DMG + zip, through `scripts/release.sh`.

## Context (from discovery)
- Repo `/Users/oleggohman/Documents/GenAIProjects/Controlapp`, `main` = 4797ae0 (v1.1.0 build 2).
  - SwiftPM, macOS 15, Swift 6.
  - Targets: ControlAppKit, ControlAppUI, ControlApp, SnapshotTool, ReleaseTool.
  - 640 tests (Swift Testing).
- Design layer today:
  - `Sources/ControlAppKit/Design/CATokens.swift`: `CAColorToken` palette. Its raw values are **persisted** in config as `ContextItem.iconColor`, so never rename or remove a case. CATokensTests pins the hex values.
  - Spacing, radius and duration tokens: `CAButtonSpec`.
  - `Sources/ControlAppUI/DesignSystem/*`: `Color+CA` semantic aliases (`caSurface`, `caBrandSurface`, …), button, toggle and text-field styles, `CACard`, `AppIconView`, `CAComponentGallery`.
- Views (ControlAppUI):
  - `MainWindow` + `Sidebar` (`MainPane` enum).
  - `Panes/*` (General, Contexts, Rules, Actions, EvidenceSources, Advanced).
  - `Editors/*` (RuleEditor, ActionEditor, ContextEditor, ObjectRowsEditor, ApplicationPicker).
  - `MenuBar/MenuBarContent` (a `.menu`-style MenuBarExtra in `Sources/ControlApp/ControlAppMain.swift`).
- Live data:
  - `ControlAppCoordinator.confidences: [UUID: Double]`.
  - `settings.minimumConfidence`.
  - Active and forced contexts.
  - `MenuBarModel` (force entries, sticky, switching toggle).
- Visual check: `SnapshotTool [scene…] --appearance light|dark|both --out DIR` renders the registered scenes (gallery, main-window, general, rules, rule-editor, actions, action-editor, sources, …) from `PreviewFixtures`.

## Development Approach
- **testing approach**: TDD with Swift Testing. Show the failing test (red) before the code that makes it pass (green) for every behaviour or model change. Run tests only as `swift test --no-parallel` (never in parallel).
- Pure view restyling has no unit test of its own. Its gate is to render the affected SnapshotTool scenes in **both** appearances, look at the PNGs, and compare them with the mockup.
- Logic a view needs (status text, ring data, filtering, tile lists) lives in Kit view models and is unit-tested.
- One task section per subagent run. Conventional Commits, author "Oleg Gohman", no Co-Authored-By. Work on a feature branch in a worktree, never on `main`.
- `swift build`, `swift test`, `codesign` and `git commit` need the sandbox disabled.
- **CRITICAL: every task MUST include new or updated tests (or, for pure view tasks, the snapshot gate)**.
- **CRITICAL: all tests must pass before starting the next task**.
- **CRITICAL: update this plan file when scope changes during implementation**.

## Testing Strategy
- **unit tests** (Kit only — ControlAppUI has no test target, so every string/state a view shows is built in a Kit model):
  - `CAThemeTests` (new): roles defined for both appearances; WCAG contrast 4.5:1 text, 3:1 UI/rings.
  - `CATokensTests`: `contextTint` total over all cases + contrast; raw values unchanged.
  - `ContextOutlineModelTests`: ring entries derived from `ContextOption`/`ContextOutlineRow` (state, status text, accessibility label, cap/overflow).
  - `RuleEditorModelTests`: `RuleTypeInfo.systemImage`, `RuleRow.secondaryText`, `filteredRows(query:)`, `headerText`.
  - `AppVersionTests`: `compactText(info:)`.
  - `MenuBarModelTests`: ring entries, overflow entries, force via ring, Auto toggle.
  - `VisibilitySweepTests`: new panel strings.
  - All existing tests stay unchanged unless a task lists the exact change.
- **snapshot gate**: `swift run SnapshotTool <scenes> --appearance both --out $TMPDIR/snap`, then view each PNG (no clipping/overflow, correct colours in both themes, no missing controls). Scene names are the ones registered in `Sources/SnapshotTool/main.swift` and listed per task.
- No e2e UI tests in this project.

## Progress Tracking
- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview
- **Theme layer in Kit (testable)**: `CATheme` defines semantic roles with an explicit light and dark sRGB hex for each. Values are taken from the mockups:

| role | light | dark |
|---|---|---|
| windowBackground | #F3F5F8 | #0B0D12 |
| railBackground | #FFFFFF | #0F1218 |
| panel | #FFFFFF | #161A23 |
| panelSunken (editor body, disabled row) | #F8F9FB | #11141B |
| border | #E3E7ED | #262B38 |
| separator | #EDF0F4 | #1E2330 |
| text | #0E1116 | #F2F4F8 |
| secondaryText | #5B6372 | #A3A9B8 |
| tertiaryText (disabled) | #868E9C ⚠️ | #7D8496 |
| accent (switch on, active ring, links, focus) | #0D9488 | #2DD4BF |
| accentText (accent-coloured text) | #0B6B60 | #99F6E4 |
| accentSoft (selected rail item, active card) | #E3F8F4 | #153B37 |
| accentSoftBorder | #A7E7DC | #1F5C55 |
| primaryButton | #14B8A6 | #2DD4BF |
| onPrimaryButton | #042F2B | #042F2B |
| ringTrack | #E5E9F0 | #262B38 |
| warningBackground / warningBorder / warningText | #FFF7E6 / #F2D49B / #5A3D00 | #2A2110 / #5C4513 / #FDE7B0 |
| warningLink | #8A5300 | #FCD34D |
| danger | #B42318 | #F87171 |
| switchOff | #8C94A2 ⚠️ | #606878 ⚠️ |

  The implementer may adjust a value only to pass the contrast tests, and must note any change in this plan.

  ⚠️ Changed in Task 1 to pass the contrast tests (WCAG 2.x):
  - light tertiaryText #8A92A1 -> #868E9C: was 2.87:1 on windowBackground, now 3.02:1 (3.30:1 on panel).
  - light switchOff #D4DAE3 -> #8C94A2: was 1.41:1 on panel, now 3.06:1.
  - dark switchOff #2A303D -> #606878: was 1.32:1 on panel, now 3.11:1.
  - Visible effect: the switch's off track becomes a mid-grey instead of a pale grey in both themes. Later snapshot tasks should expect that.
- **Context tints**: `CAColorToken.contextTint` -> light/dark pair, **total over `CAColorToken.allCases`** (persisted/legacy configs can hold any of the 19 tokens; low-contrast tokens such as white, ghost-gray, dark-blue map to a readable tint). No token renamed; persisted raw values unchanged.
- **SwiftUI bridge**: `Color.ca(_ role: CATheme.Role)` and `Color.caTint(_ token:)` via `NSColor(name:dynamicProvider:)`. Old aliases are NOT remapped early (that would give white-on-white in the old sidebar); each screen task moves its own views to roles, and Task 13 removes the aliases and every non-swatch `Color(CAColorToken.…)` use.
- **Shared components** (ControlAppUI/DesignSystem): `ConfidenceRing(value:tint:size:lineWidth:accessibilityLabel:)` (trimmed circle; label string comes from a Kit model), `CASwitchStyle` (34×20), `StatusDot(state:)` (shape differs per state — not colour alone), `IconRailItem`, `AppTile`/`AppTilesGrid`, restyled `CAButtonStyle` (primary teal / secondary / plain), `CATextFieldStyle`, `CACard`.
- **Ring data — reuse, don't rebuild**: extend `ContextOutlineModel` with `ringEntries(limit:)` derived from the existing `ContextOption.options(for:)` / `ContextOutlineRow` (pre-order, confidence missing -> 0, `isActive`, `isForced`, iconColor, "Work › Office" title). Adds: `state` with precedence `forced` > `active` > `activeParent` (= ancestor of an active context, not itself active) > `aboveThreshold` > `belowThreshold`; rule count = all rules targeting the context (enabled and disabled); status text ("Active now · auto", "Active now · forced", "3 rules · active (parent)", "2 rules · below threshold"); accessibility label ("Office, confidence 97 percent, active"); overflow = remaining entries. One ordering everywhere: pre-order. Main strip shows 6 + "+N" (selects Contexts pane).
- **Rule list — reuse `RuleEditorModel.rows`** (presented as B-style cards with object chips, per user decision 2026-12-01): it already has description-or-summary, type title, context name ("Unknown context"), context colour, confidence text, negate, enabled and `matchState` (`.matching/.notMatching/.unknown/.disabled`, refreshed on ticks). Extend test-first: `RuleTypeInfo.systemImage`, `RuleRow.secondaryText` (type title + " · negated"), `filteredRows(query:)` (case/diacritic-insensitive over description/summary, type title, context name), `headerText` ("6 rules · 4 matching"). No new model, no coordinator change.
- **Editors — app tiles over the real draft API**: tiles render `RuleDraft.rows`/`rowIDs` (and the action draft equivalent) for app-taking types (rules: running/active app, microphone; actions: open/quit app). A blank row (from `addRow()`, today "Choose application…") renders as an "Add application" placeholder tile that opens `ApplicationPicker` and fills that row via `addApplication(_:to:focusedRow:)`; remove calls `removeRow(at:)` and is disabled when `!canRemoveRow`; per-row issues (`visibleIssues(row:)`) show under the grid naming the app. Other types keep `ObjectRowsEditor`, restyled. Confidence = ring + slider; Negate/Enabled = switch rows with captions. Existing editor-model and bundle-ID tests stay green; new model API only test-first.
- **Menu bar — window-style panel, no behaviour change**:
  - Task 12 starts with a spike: `.menuBarExtraStyle(.window)`; close mechanism = the panel's own `NSWindow` captured by a `WindowAccessor` background (`@Environment(\.dismiss)` does not close a window MenuBarExtra); per command order is close panel -> `NSApp.activate()` -> action (Open ControlApp, Check for Updates so Sparkle's dialog is front-most); verify Return/Escape/Tab focus. Findings recorded in this plan before building the panel. If the spike fails, fall back to keeping the `.menu` style and restyle only the label + menu text (record as ⚠️).
  - Content: CONTEXTS header + "Auto" switch pill (`toggleSwitching`), ring grid of up to 6 `ringEntries` (tap = `force(id)`, exactly like today's Force submenu; tapping the already-forced ring does the same as today — no un-force), "More contexts…" row listing the overflow `forceEntries` when there are more than 6, hint line, "Stick forced contexts" checkbox (existing `stickyTitle`/`stickyCaption` strings unchanged), command rows (Evaluate now, Open ControlApp, Check for Updates…, Quit) with shortcut hints.
  - Status item: keep `title`/`showsIcon` and `Settings.menuBarDisplay` behaviour; only the glyph changes to a filled dot in a fixed tint (menu bar appearance can differ from the window's).

## Technical Details
- Contrast helper `CATheme.contrastRatio(_ a: RGB, _ b: RGB) -> Double` uses WCAG 2.x relative luminance. Pairs checked in tests (both appearances):
  - text, secondaryText and tertiaryText on panel and on windowBackground
  - accentText on accentSoft and on panel
  - onPrimaryButton on primaryButton
  - warningText and warningLink on warningBackground
  - danger on panel
  - The 3:1 checks: accent on panel; each context tint on panel and on accentSoft; switchOff on panel.
  - Tertiary text is used only for disabled content; WCAG exempts disabled controls from the contrast requirement, but the test still requires ≥ 3:1.
- Ring geometry:

| ring | size | line width |
|---|---|---|
| main strip | 52 pt | 6 pt |
| editor | 58 pt | 6 pt |
| menu panel | 40 pt | 5 pt |

  The value label is the integer percent (font weight bold).
- Window: the rail is 76 pt wide with 44×44 hit targets and keeps today's minimum content size. Each rail item has `.help(title)` and `.accessibilityLabel(title)`; arrow-key navigation works through `List`-like focus or `.focusable()`.
- Motion: ring value changes animate with `.ca(.normal)`. With Reduce Motion on, they don't animate.

## What Goes Where
- **Implementation Steps** (`[ ]` checkboxes): code, tests, snapshots, docs in this repo.
- **Post-Completion** (no checkboxes): the user's manual check of the running app in both appearances, release approval, and the Sparkle 1.1.0 → 1.2.0 update check.

## Implementation Steps

### Task 1: Semantic theme roles + contrast checks (Kit)

**Files:**
- Create: `Sources/ControlAppKit/Design/CATheme.swift`
- Create: `Tests/ControlAppKitTests/CAThemeTests.swift`
- ➕ Modify: `Sources/ControlAppKit/Design/CATokens.swift` (`CARGB.init(hex:)`, now also used by `CAColorToken.rgb`)

- [x] write failing tests: every `CATheme.Role` has a light and dark `CARGB`; `contrastRatio` known values (black/white = 21, equal = 1); every pair from Technical Details meets 4.5:1 / 3:1 in both appearances
- [x] implement `CATheme` (Role enum, `rgb(for: .light/.dark)` stored as `CARGB`, reusing existing `CARGB` hex parsing; `contrastRatio`) with the table values; note any value changed to pass contrast in this plan
- [x] run tests - must pass before next task

### Task 2: Context tints for every token (Kit)

**Files:**
- Modify: `Sources/ControlAppKit/Design/CATokens.swift`
- Modify: `Tests/ControlAppKitTests/CATokensTests.swift`

- [x] write failing tests: `contextTint` defined for every `CAColorToken.allCases`; each tint ≥ 3:1 on `panel` and `accentSoft` in its appearance; existing raw-value test untouched
- [x] implement `contextTint` (light/dark pair; low-contrast tokens mapped to readable tints)
  - API: `CAColorToken.contextTint(for: CATheme.Appearance) -> CARGB` (mirrors `Role.rgb(for:)`). Values: palette colour kept when it already reaches 3:1 on `panel` and `accentSoft`; otherwise HSL lightness shifted (same hue/saturation) to just above 3.3:1. Neutral tokens (white, lightest-gray, dark-muted-gray) all land near #858585 on light, and black becomes #858585 on dark; that overlap is unavoidable for greys.
- [x] run tests - must pass before next task

### Task 3: SwiftUI bridge + new shared components

**Files:**
- Modify: `Sources/ControlAppUI/DesignSystem/Color+CA.swift` (add `Color.ca(_ role:)`, `Color.caTint(_:)`; old aliases untouched)
- Modify: `Sources/ControlAppUI/DesignSystem/CAButtonStyle.swift`, `CAToggleStyle.swift`, `CATextFieldStyle.swift`, `CACard.swift`, `CAComponentGallery.swift`
- Create: `Sources/ControlAppUI/DesignSystem/ConfidenceRing.swift`, `StatusDot.swift`, `AppTile.swift`, `IconRailItem.swift`
- Modify: `Sources/ControlAppKit/Design/CAButtonSpec.swift`, `Tests/ControlAppKitTests/CAButtonSpecTests.swift` (only if spec values change)
- ➕ Create: `Sources/ControlAppUI/DesignSystem/Chip.swift` (object chip for the Task 7 rule cards)
- ➕ Modify: `Sources/ControlAppUI/Editors/RuleEditor.swift` (`ApplicationIcon` gains `size`, default 24, reused by `AppTile`)

- [x] if button/toggle spec values change, update `CAButtonSpecTests` first (red), then the spec (green)
- [x] restyle buttons, switch, text field, card on theme roles (replace their raw `Color(CAColorToken.…)` uses)
- [x] add `ConfidenceRing`, `StatusDot`, `AppTile`/`AppTilesGrid` (placeholder tile, disabled remove), `IconRailItem`; Reduce Motion respected
- [x] extend `CAComponentGallery`; render `gallery` light + dark and inspect (judge only the gallery here: screens show new controls on old backgrounds until their own task — do not restyle screens early)
- [x] run tests - must pass before next task

Notes (Task 3):
- `CAPaint` gained `.role(CATheme.Role)` / `.roleTinted(_:opacity:)`; the button, input, card, alert and option-card specs now use roles. The sizes, radii and padding are unchanged. New Kit specs: `CASwitchSpec` (34×20, accent / switchOff) and `CARingSpec` (geometry presets `.mainStrip/.editor/.menuPanel`, `clamped`, `percentText`).
- Primary hover keeps its `primaryButton` fill and dims to 0.85. No role gives a darker teal that keeps `onPrimaryButton` at 4.5:1 (`accent` is about 3.9:1 in light).
- `inverted` (pane toolbars, Edit/Remove) renders like `secondary` (panel + border + text) until Task 13 retires the variant. `invertedTransparent` now uses `text` foreground.
- `StatusDot` takes Kit's `RuleMatchState` and an optional accessibility label. Without one it is hidden from VoiceOver, so the row has to describe the state.
- `AppTilesGrid` takes plain `AppTileItem(id:title:url:)` values (`title == nil` = blank row → "Add application" placeholder). It is wired to the drafts in Tasks 8–9.

### Task 4: Ring entries in ContextOutlineModel (Kit)

**Files:**
- Modify: `Sources/ControlAppKit/ViewModels/ContextOutlineModel.swift`
- Modify: `Tests/ControlAppKitTests/ContextOutlineModelTests.swift`

- [x] write failing tests: `ringEntries(limit:)` pre-order; state precedence forced > active > activeParent > above/below threshold; rule count (all rules targeting the context); status texts; accessibility labels; `limit` + overflow entries
- [x] implement as a thin derivation over `ContextOption.options(for:)` / `ContextOutlineRow`
- [x] write tests for empty states (no contexts; no rules; missing confidence -> 0; multiple active contexts)
- [x] run tests - must pass before next task

Notes (Task 4):
- API: `ringEntries(limit:) -> ContextRingEntries` (`visible`, `overflow`). Each `ContextRingEntry` carries id, name, title ("Work › Office"), iconColor, confidence (clamped via `CARingSpec.clamped`), `percentText` (`CARingSpec.percentText`, e.g. "97"), isActive, isForced, `state: ContextRingState`, ruleCount, statusText and accessibilityLabel. A limit of 0 or less puts everything in `overflow`.
- `activeParent` = `tree.closure(activeContextIDs)` minus the active set (the coordinator's active set holds no ancestors). The threshold check is `>= settings.minimumConfidence`, like `SwitchingEngine`. The rule count is `rule.contextID == id` (enabled and disabled; `contextActive` object references are not counted).
- Strings added beyond the plan's examples: "N rules · above threshold"; "1 rule" in the singular. Accessibility state words: forced / active / active parent / above threshold / below threshold. The label uses the bare name.

### Task 5: Rule list additions in RuleEditorModel (Kit)

**Files:**
- Modify: `Sources/ControlAppKit/ViewModels/RuleEditorModel.swift`
- Modify: `Tests/ControlAppKitTests/RuleEditorModelTests.swift`

- [x] write failing tests: `RuleRow.chips` (user decision 2026-12-01: B-style rule cards) — one display label per object in row order ("HomeNet", "HomeNet-5G"; app display names, never bundle IDs; "Weekdays 09:00–12:00"; "DELL U2723QE"; "10.20.0.0/16"; power "Battery"); `RuleRow.statusBadge` text ("Matching" / "Idle" / "Unknown" / "Off" for disabled); `RuleRow.targetText` ("→ Home · 90%"); `RuleTypeInfo.systemImage` for every type; `RuleRow.secondaryText` ("Wi-Fi network", "Power source · negated"); `filteredRows(query:)` case/diacritic-insensitive over description/summary, type title, context name; `headerText` ("6 rules · 4 matching", "1 rule · 0 matching")
- [x] implement
- [x] write tests for empty list, blank query (= all rows), no hits
- [x] run tests - must pass before next task

Notes (Task 5):
- ➕ `RuleRow` gained two stored fields filled in `rows`: `chips` (blank objects skipped; time chips read "Weekdays 09:00–12:00", every other type reuses `rowSummary`) and `systemImage` (from `RuleTypeInfo.systemImage`, `RuleTypeInfo.fallbackSystemImage` = "questionmark.square.dashed" for unknown types), because the row has no `type` for the card to look up. `secondaryText`, `targetText` and `statusBadge` are computed. Every catalog symbol is checked with `NSImage(systemSymbolName:)`.
- `filteredRows(query:)` also searches `chips` (the cards show the chips, not the description), so a custom-described Wi-Fi rule is still found by its SSID.
- `headerText` counts all rows, not the filtered ones; singular "1 rule".
- Open for Task 7: its card text says type title + " · not" when negated, while `secondaryText` (as specified here) says " · negated". Task 7 decides which to show.

### Task 6: Icon rail + window chrome

**Files:**
- Modify: `Sources/ControlAppUI/Sidebar.swift` (becomes the icon rail; `MainPane` unchanged), `Sources/ControlAppUI/MainWindow.swift`, `Sources/ControlAppUI/Panes/PaneContainer.swift`
- Modify: `Sources/ControlAppKit/Release/AppVersion.swift`, `Tests/ControlAppKitTests/AppVersionTests.swift`, `Sources/ControlAppUI/PreviewFixtures.swift`, `Sources/ControlApp/ControlAppMain.swift` (pass compact text)

- [x] write failing `AppVersionTests` for `compactText(info:)` ("v1.2.0\n(3)" style two lines; "Dev" when unbundled); `displayText` unchanged; implement
- [x] 76 pt rail: SF Symbols, selected item `accentSoft` + `accentSoftBorder`, `.help` + accessibility labels, arrow up/down changes pane, compact version at bottom
- [x] active contexts (shown in the old sidebar bottom) move to the pane header area of every pane as a status chip; text from a Kit helper `ContextOutlineModel.activeSummary` written test-first in `ContextOutlineModelTests`: one active "Office · auto" / "Office · forced", several "Work, Office · auto", none "No context" (matches `MenuBarModel.title`)
- [x] pane container: `windowBackground`, bold title + subtitle
- [x] render `main-window` light + dark and inspect
- [x] run tests - must pass before next task

Notes (Task 6):
- API: `AppVersion.compactText(info:)` / `compactText(bundle:)` / `currentCompact` ("v1.2.0\n(3)", "v1.2.0" without a build, "Dev" unbundled). `MainWindow`'s default `versionText` is now `currentCompact`; `ControlAppMain` passes it explicitly; `PreviewFixtures.versionText` = "v9.8.7\n(65)". `displayText` is unchanged.
- `ContextOutlineModel.activeSummary`: bare names of the active contexts in pre-order joined by ", ", then " · forced" if any of them is forced, else " · auto"; "No context" when none. (`forceContext` leaves exactly one active context today, so a mixed list can't happen yet.)
- The rail (`Sidebar`, 76 pt) no longer takes the coordinator. `MainWindow` puts `ContextOutlineModel` in the environment; `PaneHeader` reads it as optional and shows the chip (tinted dot of the first active context + `activeSummary`) only when it is present, so standalone pane scenes are unaffected. The old sidebar's "Switching is off" line moved to a warning-role chip beside it.
- ➕ `IconRailItem` gained `caption:` (visible label; tooltip/accessibility keep the full title). "Evidence Sources" shows as "Sources" in the rail, since the full title does not fit 68 pt at 10 pt.
- Arrow keys: the rail is `.focusable()` (focus effect off; the selected item shows where you are), up/down step through `MainPane.allCases` and stop at the ends.
- The window drops the dark-blue surface and the rounded inset panel: rail on `railBackground` with a `separator` hairline, content on `windowBackground`. Pane bodies are not restyled yet (their own tasks).

### Task 7: Rules pane

**Files:**
- Modify: `Sources/ControlAppUI/Panes/RulesPane.swift`

- [x] wiring: `RulesPaneContent` gains a `ContextOutlineModel` and an `onShowContexts` closure (MainWindow sets the selected pane); update the `rules` scene in `Sources/SnapshotTool/main.swift` accordingly
- [x] header: title, `headerText`, search field bound to `filteredRows(query:)`, "New rule" primary button
- [x] ring strip from `ringEntries(limit: 6)` + "+N" button selecting Contexts
- [x] Location warning banner in warning roles (condition/actions unchanged)
- [x] rule CARDS (user decision 2026-12-01: rules presented like mockup B, in C's colours/themes) in a 2-column adaptive grid (`LazyVGrid`, min card width ~300 pt; 1 column when narrow): icon tile (type symbol, tinted with context tint when matching, neutral otherwise), type title (+ " · not" when negated), `targetText` in secondary text, `statusBadge` pill (Matching = accentSoft/accentText, Idle/Unknown = neutral, Off = neutral), chips row (`chips`, wrapping, panelSunken background) , thin confidence bar (context tint when matching, ringTrack-muted otherwise), enabled switch in the card footer; disabled card = panelSunken + dashed border. Selection: click selects (accentSoftBorder outline), double-click / Return edits, Delete key removes (today's confirmation); context menu keeps Edit, Negate, Remove (negate also stays in the editor). VoiceOver: one element per card with a combined label (type, items, context, confidence, status)
- [x] render `rules` + `main-window` light + dark; inspect against the mockup
- [x] run tests - must pass before next task

Notes (Task 7):
- Negated cards use Kit's `secondaryText` (" · negated"), not " · not" (resolves the Task 5 question).
- ➕ `RuleRow.accessibilityLabel` (Kit, test-first): "Wi-Fi network, HomeNet, points to Home, confidence 90%, Matching" is the card's single VoiceOver label.
- Title and subtitle stay in `PaneContainer` (so the active-context chip stays); `headerText`, the search field and "New rule" sit in a toolbar row right below. The old Edit/Remove toolbar buttons are gone: Edit = double-click / Return / context menu, Remove = Delete key / context menu (both confirm as before), Negate in the context menu.
- `RulesPane`/`RulesPaneContent` take `outline:` and `onShowContexts:`. The "+N" button reads "+N more contexts" and shows only when contexts overflow 6. Ring strip is 3 columns.
- Keyboard: cards are `.focusable()`; focus selects the card and draws a 2 pt accent outline (the system focus ring is off). Selected = 1 pt accent outline. Disabled cards use panelSunken + dashed border.
- ➕ SnapshotTool scene `main-window-rules` (window opened on Rules). The `rules` scene now sits on `windowBackground`.


### Task 8: Rule editor

**Files:**
- Modify: `Sources/ControlAppUI/Editors/RuleEditor.swift`, `Sources/ControlAppUI/Editors/ObjectRowsEditor.swift`

- [x] header: type icon tile, title, "Edit rule"/"New rule", live match badge from `matchState`
- [x] app-taking types: `AppTilesGrid` over draft rows (blank row = placeholder tile; remove disabled when `!canRemoveRow`; issues under the grid); preset button "All video-call apps" for microphone; other types: restyled `ObjectRowsEditor`
- [x] POINTS TO / EVIDENCE pickers, ring + slider, Negate/Enabled switch rows with captions, description, footer (Delete rule for existing, Cancel, Save)
- [x] `RuleEditorModelTests`, `BundleIDVisibilityTests` stay green; any new model API test-first
- [x] render `rule-editor`, `rule-editor-wifi`, `rule-editor-wifi-many`, `rule-editor-time`, `rule-editor-microphone`, `rule-editor-microphone-two` light + dark; inspect
- [x] run tests - must pass before next task

Notes (Task 8):
- No new Kit API, so no new tests; `RuleEditorModelTests` and `BundleIDVisibilityTests` are unchanged and green (685 tests).
- ➕ `CAMenuField` (DesignSystem): themed drop-down on `Menu` + inline `Picker`, used for Evidence, Points to, choice and context fields. ➕ `editorPanel()` card modifier, `StatusBadge` (RulesPane) is now internal and reused for the header badge.
- Header badge comes from the saved rule's `RuleRow` (live state of the stored rule, not of unsaved edits); a new rule shows none. "Delete rule" (saved rules only) asks for confirmation like the pane, then `model.remove`. Buttons read "Save rule" / "Add rule".
- Application types (running/active app, microphone) use `AppTilesGrid` + an "Add application" button; the row issue ("Choose an application.") shows once under the grid. The "All video-call apps" preset only appears for microphone rules. Other types keep `ObjectRowsEditor` (remove button restyled, `FieldLabel` is now an uppercase caption shared with the other editors).
- The scrolling middle part is capped at 640 pt, so tall sheets (Wi-Fi with a permission banner, 8 networks) scroll.


### Task 9: Actions pane + action editor

**Files:**
- Modify: `Sources/ControlAppUI/Panes/ActionsPane.swift`, `Sources/ControlAppUI/Editors/ActionEditor.swift`

- [x] action CARDS (user decision 2026-12-01: same card design as rules; mockups "C dark · Actions" / "C light · Actions" on the canvas): header (title, count text "8 actions · 7 enabled", search, "New action"), segmented filters by context (tint dots) and by trigger (Any time / On arrival / On leaving); 2-column adaptive card grid: icon tile tinted with context tint (neutral when disabled), action type title, context name in tint + " · after N s" when delayed, trigger badge (arrow + "On arrival" accentSoft / "On leaving" neutral / "Off" when disabled), chips row (one per object: app display names — never bundle IDs — URL host, file name, notification text, "Output muted"…), enabled switch; disabled = panelSunken + dashed border. Click selects, double-click / Return edits, Delete removes (today's confirmation), context menu Edit/Remove. Strings (count text, chips, badge, subtitle) built in the Kit action list model, written test-first in `ActionEditorModelTests` (or the model that backs ActionsPane today), plus filter tests
- [x] open/quit app actions use `AppTilesGrid` with the same blank-row/remove/issue rules; other types restyled fields
- [x] `ActionEditorModelTests`, `BundleIDVisibilityTests` stay green; new model API test-first
- [x] render `actions`, `action-editor`, `action-editor-new`, `action-editor-script` light + dark; inspect
- [x] run tests - must pass before next task

Notes (Task 9):
- Kit (test-first, `ActionCardTests` in `ActionEditorModelTests.swift`): `ActionRow` gains `contextID`, `title` (description the user wrote, else type title), `chips`, `badgeText` ("On arrival" / "On leaving" / "Arrival and leaving" / "Off"), `subtitleText` ("Home · after 5 s") and `accessibilityLabel`; `ActionTriggerFilter` (any / arrival / leaving; "both" passes arrival and leaving); `ActionEditorModel.filteredRows(contextID:trigger:query:)` and `headerText`. Chips never use bundle IDs; types without a known shape get none.
- ➕ `cardChrome(enabled:isSelected:isFocused:)` (RulesPane.swift) is now shared by the rule and action cards; `ChipFlow` is internal.
- Action cards: toolbar "Edit/Remove/Test" buttons are gone. Edit = double-click / Return / context menu, Remove = Delete key / context menu (confirms), "Test action" moved to the context menu (the editor keeps its own Test button).
- Action editor in the rule editor's style; open/quit use `AppTilesGrid` + "Add application" button + running-app chips. "Delete action" (saved actions only, confirms) added like "Delete rule".
- ⚠️ Fix for Task 8: `.foregroundStyle(danger)` on a `CAButtonStyle` button has no effect (the style sets its own colour), so "Delete rule" rendered in the normal text colour. New `CAButtonStyle(destructive:)` / `.ca(_, size:, destructive: true)` draws the label in the `danger` role; both Delete buttons use it (verified red in light + dark).


### Task 10: Contexts pane + context editor

**Files:**
- Modify: `Sources/ControlAppUI/Panes/ContextsPane.swift`, `Sources/ControlAppUI/Editors/ContextEditor.swift`

- [x] confidence bars -> small rings (context tint) in the tree; threshold text kept
- [x] restyle rows, drag-and-drop affordances, add/remove; colour picker swatches use `contextTint`
- [x] `ContextOutlineModelTests` stay green
- [x] render `contexts`, `context-editor` light + dark; inspect
- [x] run tests - must pass before next task

Notes (Task 10):
- No new Kit API (rows reuse `ringEntries(limit: Int.max)`), so no new tests; `ContextOutlineModelTests` unchanged and green (699 tests).
- Tree rows: 40 pt ring in the context tint, name, status text (replaces the bar); the threshold text moved to the footer ("A context switches on at N% confidence"). Rows are focusable (2 pt accent outline), Return edits, Delete removes; selected/drop target = accentSoft + accent outline (dashed for drop). Remove button is destructive.
- Context editor in the rule editor's style (header tile with tint dot, `CAMenuField` for Parent, swatches in `contextTint`, "Add context"/"Save context"). `Color.caSelection` stays for the application picker until Task 11. Snapshot scene `contexts` now sits on `windowBackground`.

### Task 11: General, Evidence Sources, Advanced panes + application picker

**Files:**
- Modify: `Sources/ControlAppUI/Panes/GeneralPane.swift`, `EvidenceSourcesPane.swift`, `AdvancedPane.swift`, `Sources/ControlAppUI/Editors/ApplicationPicker.swift`

- [x] settings cards (panel + border, switch rows with captions); Updates section incl. "Check Now" icon + label
- [x] Evidence Sources rows + permission banners in warning roles; Advanced event log panel with monospaced timestamps
- [x] application picker restyled (search + icon rows)
- [x] pane model tests stay green
- [x] render `general`, `general-check-enabled`, `sources`, `advanced`, `application-picker`, `application-picker-empty` light + dark; inspect
- [x] run tests - must pass before next task

Notes (Task 11):
- No new Kit API, so no new tests; 699 tests green. Panes keep `CACard` (already on theme roles) and `SettingsRows`; old `ca*` aliases and `CAColorToken` colours replaced by theme roles.
- Default context uses `CAMenuField` (with a "None" option while unset). Evidence Sources: the Wi-Fi "Grant access" action moved from the row into a warning `CAAlertBanner` above the table; status dots/text use accent / tertiary / warning roles. Event log: monospaced timestamps, level badges in accent / warning / danger roles.
- Application picker: panelSunken sheet, panel list, accentSoft + accentSoftBorder highlight. `Color.caSelection` is retired. The four pane scenes sit on `windowBackground`.

### Task 12: Menu-bar panel

**Files:**
- Create: `Sources/ControlAppUI/MenuBar/MenuBarPanel.swift`, `Sources/ControlAppUI/MenuBar/WindowAccessor.swift`
- Modify: `Sources/ControlAppUI/MenuBar/MenuBarContent.swift` (status label only; `MenuBarPreview` removed), `Sources/ControlApp/ControlAppMain.swift`, `Sources/SnapshotTool/main.swift` (`menu-bar` scene renders `MenuBarPanel`)
- Modify: `Sources/ControlAppKit/ViewModels/MenuBarModel.swift`, `Tests/ControlAppKitTests/MenuBarModelTests.swift`, `Tests/ControlAppKitTests/VisibilitySweepTests.swift`

- [x] spike: window-style MenuBarExtra, close via captured `NSWindow`, order close -> activate -> action for Open ControlApp and Check for Updates, Return/Escape/Tab focus; record findings here. Fallback (⚠️ if the spike fails): keep `.menu` style with the existing Force submenu and `MenuBarPreview` (restyled); skip overflow row, panel and scene repurposing; only the status glyph changes
- [x] write failing `MenuBarModelTests`: `ringEntries` (≤ 6), `overflowEntries` = remaining contexts, ring tap calls `force(id)` (same as today), Auto pill reflects/toggles switching; existing `title`/`showsIcon`/`stickyTitle` tests unchanged
- [x] implement model: `ringEntries` delegate to `ContextOutlineModel(coordinator:).ringEntries(limit: 6)` (one source of ring state/labels); `overflowEntries` derive from existing `forceEntries`; add new panel strings ("Auto", hint line, "More contexts…") to `VisibilitySweepTests`
- [x] build `MenuBarPanel` (rings, More contexts…, Stick forced contexts, commands with shortcut hints); status glyph = fixed-tint dot, `menuBarDisplay` honoured
- [x] render `menu-bar` light + dark; inspect
- [x] run tests - must pass before next task

Notes (Task 12):
- Spike result: window style kept (no `.menu` fallback). Code-level findings: `@Environment(\.dismiss)` does not close a window MenuBarExtra, so `WindowAccessor` (an NSView background reporting `view.window` in `viewDidMoveToWindow`) stores the panel's `NSWindow` in a `WindowHandle`; `close()` calls `window.close()`. Every command goes close -> `NSApp.activate()` -> action (`openWindow(id:)` for Open ControlApp, `model.checkForUpdates()` for Check for Updates). Escape is handled with `.onExitCommand` (close). Return/Space activate the focused button; Tab moves between rings, pill, switch, commands; ⌘E/⌘,/⌘Q are `.keyboardShortcut`s on the rows.
- (runtime check pending - manual) the spike cannot run the real MenuBarExtra: verify in the running app that (1) `window.close()` dismisses the panel and a second click on the status item reopens it, (2) Sparkle's dialog and the main window come to front after close -> activate, (3) Escape closes, Tab/Return/Space work and the system focus ring shows on rings, pill, switch and rows, (4) "More contexts…" popup (a `Menu`) works inside the panel with more than 6 contexts, (5) the panel looks right on the system material in both appearances.
- Model: `MenuBarModel.ringEntries` (first `ringLimit` = 6 of `ContextOutlineModel.ringEntries`), `overflowEntries` (force entries of the overflow ids), strings `autoTitle`, `contextsHeaderTitle`, `moreContextsTitle`, `hintText`. Ring tap = `force(id)`; the Auto pill = `toggleSwitching()`. 704 tests green (4 known issues pre-existing).
- UI: `MenuBarContent` (old `.menu` view) and `MenuBarPreview` are gone; the file keeps `MainWindow.sceneID` and `MenuBarLabel`. The label glyph is now a filled dot (`circle.fill`) in the active context's fixed colour (template when none). Evaluate now and ring taps keep the panel open (live rings show the result); the old "Enable/Disable automatic switching" menu item became the Auto pill (title still in the model for accessibility/help).


### Task 13: Remove leftovers + audits

**Files:**
- Modify: `Sources/ControlAppUI/DesignSystem/Color+CA.swift`, `Sources/SnapshotTool/main.swift` (scene backgrounds use `caSecondarySurface`), any file still using old aliases

- [x] remove old aliases (`caSurface`, `caSecondarySurface`, `caBrandSurface`, `caText`, `caSecondaryText`, `caCaption`, `caBorder`, `caDangerText`); `git grep` for each is empty
- [x] `git grep 'Color(CAColorToken\.'`: every hit is a context swatch/tint, `AppIconView` (fixed brand icon) or the theme bridge
- [x] keep all `CAColorToken` cases (persisted)
- [x] render ALL scenes light + dark; fix clipping/overflow/wrong-theme colours
- [x] run tests - must pass before next task

Notes (Task 13):
- Removed the eight old aliases (and their "Semantic aliases" MARK) from `Color+CA.swift`; `git grep` for each name now only hits this plan file. `Color.ca(light:dark:)` (token pair) is kept: still public API, harmless.
- `git grep 'Color(CAColorToken\.'` hits: `AppIconView` (fixed brand icon, 5), `ContextEditor.swift:126` (white check mark on the selected swatch), nothing else; the `Color.init(_ token:)` bridge itself and `CAPaint.shapeStyle` are `Color(token)` calls without the `CAColorToken.` prefix. All `CAColorToken` cases untouched.
- SnapshotTool: only the `actions` scene still used `caSecondarySurface`; moved to `Color.ca(.windowBackground)`. No scene uses an old background any more.
- Render audit (all 24 scenes x light + dark, 48 PNGs, viewed): no clipping, overflow, wrong-theme colour or leftover old palette found. Observations, not bugs: `main-window*` are cropped at the 760/900 pt window height by design (content scrolls); `application-picker`/`app-icon` look identical in both appearances by design (icon is fixed brand art).
- Release build: no warnings. 704 tests green (4 known issues pre-existing).

### Task 14: Verify acceptance criteria
- [x] every screen in the Overview restyled; both appearances follow the system setting with no restart (code audit done: every view colour resolves through `Color.ca(role)` / `caTint` / `ca(light:dark:)`, which wrap `NSColor(name:dynamicProvider:)`; no `.preferredColorScheme`, `Color(red:`, `Color(.sRGB`, hex literals or `NSApp.appearance` in Sources; only `NSColor(srgbRed:)` hits are the bridge in `Color+CA.swift:17,35` and the deliberately fixed-tint status-bar glyph `MenuBarContent.swift:41`; runtime light/dark switching with the app open = manual check pending)
- [x] all existing controls reachable (every 4797ae0 action mapped to file:line, none missing; see Notes (Task 14))
- [x] full suite `swift test --no-parallel` green (≥ 640 + new): 704 tests in 77 suites passed, 4 known issues (pre-existing)
- [x] `swift build -c release` with no new warnings: 0 warnings here (clean rebuild, 70/70 steps) vs 0 warnings at 4797ae0 (temporary worktree, removed)
- [x] full snapshot set both appearances reviewed: 24 scenes x light + dark = 48 PNGs rendered and viewed; no clipping, overflow or wrong-theme colour found (observations below)

Notes (Task 14):
- Control reachability (old 4797ae0 -> now; paths under `Sources/ControlAppUI/`):

| action | now |
|---|---|
| Rule add / edit / remove | `Panes/RulesPane.swift:104` "New rule"; edit = double-click `:248`, Return `:253`, context menu `:256`; remove = Delete key `:254`, context menu `:260`, confirm `:71`; editor "Delete rule" `Editors/RuleEditor.swift:384` |
| Rule negate | context menu `RulesPane.swift:257`; editor switch row `RuleEditor.swift:127` (`switchRow`) |
| Rule enable/disable | card switch `RulesPane.swift:241`; context menu `:258`; editor switch row `RuleEditor.swift:129` |
| Rule app picker / app tiles | `RuleEditor.swift:258` (`AppTilesGrid`), "Add application" `:270`, picker sheet `:59` |
| Rule evidence / context / confidence / description | `RuleEditor.swift:162,343` (`CAMenuField`), slider `:367` |
| Action add / edit / remove | `Panes/ActionsPane.swift:94` "New action"; edit double-click `:236`, Return `:241`, context menu `:244`; remove Delete `:242`, context menu `:248`, confirm `:61`; editor "Delete action" `Editors/ActionEditor.swift:363` |
| Action enable/disable | card switch `ActionsPane.swift:229`; context menu `:246`; editor `ActionEditor.swift:126` |
| Test action | context menu `ActionsPane.swift:245`; editor "Test action" `ActionEditor.swift:366-369`; result banner `ActionsPane.swift:45` |
| Action app tiles / picker / when / delay | `ActionEditor.swift:210,223,60`; When `:310`; Delay stepper `:340` |
| Context add / add child / edit / remove | `Panes/ContextsPane.swift:67,73,77,80` (toolbar), context menu `:271-274`, double-click `:246`, Return `:251`, Delete `:252`, confirm `:53`; editor `Editors/ContextEditor.swift:29` (parent), swatches, save `:68` |
| Force any context incl. > 6 | rings (first 6) `MenuBar/MenuBarPanel.swift:81` -> `model.force`; overflow "More contexts" menu `:96-99` lists every remaining context |
| Sticky forced contexts | `MenuBarPanel.swift:126` |
| Switching on/off (menu) | Auto pill `MenuBarPanel.swift:51` -> `toggleSwitching()`; also General "Switch contexts automatically" `Panes/GeneralPane.swift:55` |
| Evaluate now | `MenuBarPanel.swift:141-143` (⌘E) |
| Check for updates | menu `MenuBarPanel.swift:150-151`; General "Check Now" `GeneralPane.swift:145` |
| Open window / Quit | `MenuBarPanel.swift:146` (⌘,) / `:153` (⌘Q); pane navigation `Sidebar.swift:58` (rail, up/down arrows `:84-85`) |
| General settings | threshold slider `:172`, interval stepper `:230`, smoothing `:59`, default context toggle `:73` + picker `:80`, restore `:85`, start at login `:103`, notifications `:110`, menu bar display `:116`, auto-check `:132`, auto-download `:136` |
| Sources | per-source Enabled switch `Panes/EvidenceSourcesPane.swift:118`; "Grant access" now a banner button `:36` (was a row button) |
| Advanced | multiple active contexts `Panes/AdvancedPane.swift:32`, Reveal in Finder `:39`, Pause/Resume `:103`, Clear `:111` |
| Application picker | search, arrows `Editors/ApplicationPicker.swift:79-87`, Choose… (open panel), Cancel `:53` |

- Nothing is missing. Interaction changes (not defects): the Edit/Remove/Test toolbar buttons of the Rules and Actions panes are gone (Edit = double-click / Return / context menu, Remove = Delete / context menu, Test = context menu + editor); "Negate" is no longer a one-click toggle on the card (context menu + editor). The Evidence Sources "Grant access" button moved into a banner.
- Warnings: release build 0 here, 0 at 4797ae0.
- Snapshot observations (not defects): the menu panel draws the active ring in the accent teal while the Rules strip draws it in the context tint (purple for Office); `Missing App` tile in the gallery is faint in light mode; `main-window*` are cropped at the window height by design.
- Manual checks still pending (runtime only): light/dark switch with the app open, menu panel behaviour (see Notes Task 12), keyboard and VoiceOver passes.

### Task 15: [Final] Update documentation
- [x] README screenshots (user request 2026-12-01): add `scripts/readme-screenshots.sh` that runs SnapshotTool for the README scenes in light + dark and writes them to `docs/images/<scene>-<light|dark>.png` (optimised: ≤ ~250 KB each, e.g. `sips`/`pngquant` if available, no new dependency required). README scenes: `main-window-rules`, a new `main-window-actions` scene (window opened on Actions — add to `Sources/SnapshotTool/main.swift`), `rule-editor-microphone`, `contexts`, `menu-bar`. Run the script, view every PNG, commit the images (done: `scripts/readme-screenshots.sh` executable, `set -euo pipefail`, usage in its header; new `main-window-actions` scene; 10 PNGs in `docs/images/`, 81-250 KB each, all viewed; no pngquant here so `sips --resampleWidth` shrinks anything over 250 KB)
- [x] README: add a "Screenshots" section near the top embedding each scene with `<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/<scene>-dark.png"><img alt="…" src="docs/images/<scene>-light.png" width="…"></picture>` (descriptive alt text), describe the new look (light + dark, rings, rule/action cards, menu-bar panel) and how to regenerate (`scripts/readme-screenshots.sh`); keep README text accurate (no bundle IDs, no old brand) (done: "Screenshots" section with five `<picture>` embeds and alt texts, regeneration note, link to `docs/DESIGN.md`; sidebar wording updated to icon rail; grep for bundle IDs / old brand: only the pre-existing config-format notes mention bundle IDs)
- [x] add `docs/DESIGN.md` (no CLAUDE.md in repo): `CATheme` roles, contrast tests, context tints, snapshot gate as the UI-work pattern (done: roles table with the adjusted values, contrast tests, context tints, shared components, snapshot gate, rules)
- [x] move this plan and `docs/plans/20261201-controlapp-1-1-0.md` to `docs/plans/completed/` (1.1.0 plan moved with `git mv`; this plan is moved by the harness after reviews, not by this task)

Notes (Task 15):
- Decisions: README images are shown at fixed `width` (620/340/300 px) while the files stay at their rendered size (the script only downscales above 250 KB, so light/dark of one scene can differ in pixel size). `main-window-rules` is cropped at 900 pt by design (last card cut off). Version label in the README now describes the rail ("vX.Y.Z" over "(build)", "Dev").
- Review phase 1 fixes: the script now scales each light/dark pair to the same width, takes an optional `X.Y.Z` (default `Resources/Info.plist`) and passes `SNAPSHOT_VERSION_TEXT="vX.Y.Z"` so the rail shows the release version instead of the fixture's; `main-window-rules` is 1000 pt tall so every card is whole. Rule cards show the user's description as title (type title underneath), chips are cut to one line of 40 characters, all-day time ranges read "Weekends · all day"; editor app tiles come from `applicationTiles(in:)` in both Kit editor models; new scene `main-window-switching-off`.

## Post-Completion
*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**:
- The user runs the new build and switches System Settings ▸ Appearance between Light and Dark while the main window and menu panel are open.
- Keyboard-only pass: rail, rule list, editor, menu panel.
- VoiceOver spot check: rings, status dots, tiles.

**Release** (after the user approves the tested build):
- `scripts/bump-version.sh 1.2.0`, then `scripts/release.sh` with release notes.
- The release produces a signed, notarized and stapled DMG + zip and a GitHub release with both assets; the appcast gets a 1.2.0 item.
- Trivy after merge to `main`.
- User checks that the installed 1.1.0 offers 1.2.0 through Sparkle.
