# ControlApp design guide

How the 1.2.0 look is built and how to change it. Screenshots are in the [README](../README.md#screenshots).

ControlApp follows the system appearance (Aqua / Dark Aqua). There is no in-app theme switch; every
colour resolves per appearance at draw time, so switching System Settings > Appearance needs no restart.

## Layers

| Layer | Where | What lives there |
|---|---|---|
| Theme and tokens | `Sources/ControlAppKit/Design/` (`CATheme`, `CATokens`, `CAButtonSpec`) | colour roles, context tints, spacing/radius/duration tokens, component specs (`CAButtonSpec`, `CASwitchSpec`, `CARingSpec`, `CAAlertKind`, `CAShapeSpec` for the radii, dash and disabled opacities off the `CARadius` scale, `CAEditorSpec` for the editor sheet layout). Pure Swift, unit-tested |
| SwiftUI bridge | `Sources/ControlAppUI/DesignSystem/Color+CA.swift` | `Color.ca(_ role:)`, `Color.caTint(_ token:)` and `Color.caTintOrAccent(_:)` (accent when there is no context) through `NSColor(name:dynamicProvider:)` |
| Shared components | `Sources/ControlAppUI/DesignSystem/` | the views listed below |
| Screens | `Sources/ControlAppUI/{Panes,Editors,MenuBar}` | compose the components; never hard-code a colour |

Always take colours from `Color.ca(.role)` or `Color.caTint(token)`. Do not use hex literals,
`Color(red:...)`, `.preferredColorScheme` or `NSApp.appearance`.

## Theme roles (`CATheme.Role`)

Values are sRGB hex. The three marked "(adjusted)" were changed from the first mockup values to pass
the contrast tests (see below).

| Role | Light | Dark | Used for |
|---|---|---|---|
| `windowBackground` | #F3F5F8 | #0B0D12 | window and pane background |
| `railBackground` | #FFFFFF | #0F1218 | icon rail |
| `panel` | #FFFFFF | #161A23 | cards, tables, editor fields |
| `panelSunken` | #F8F9FB | #11141B | editor body, disabled rows |
| `border` | #E3E7ED | #262B38 | card and field outlines |
| `separator` | #EDF0F4 | #1E2330 | dividers |
| `text` | #0E1116 | #F2F4F8 | primary text |
| `secondaryText` | #5B6372 | #A3A9B8 | captions, subtitles |
| `tertiaryText` | #868E9C (adjusted) | #7D8496 | disabled content only |
| `accent` | #0D9488 | #2DD4BF | switch on, active ring, links, focus |
| `accentText` | #0B6B60 | #99F6E4 | accent-coloured text |
| `accentSoft` | #E3F8F4 | #153B37 | selected rail item, active card |
| `accentSoftBorder` | #A7E7DC | #1F5C55 | outline of the above |
| `primaryButton` | #14B8A6 | #2DD4BF | primary button fill |
| `onPrimaryButton` | #042F2B | #042F2B | text on the primary button |
| `ringTrack` | #E5E9F0 | #262B38 | unfilled part of a ring |
| `warningBackground` | #FFF7E6 | #2A2110 | permission banners |
| `warningBorder` | #F2D49B | #5C4513 | banner outline |
| `warningText` | #5A3D00 | #FDE7B0 | banner text |
| `warningLink` | #8A5300 | #FCD34D | banner actions |
| `danger` | #B42318 | #F87171 | destructive buttons and text |
| `switchOff` | #8C94A2 (adjusted) | #606878 (adjusted) | off track of a switch |

## Contrast tests

`Tests/ControlAppKitTests/CAThemeTests.swift` fails the test suite when a role changes in a way that
hurts readability. It checks that all 22 roles exist, that every role's light and dark value matches the
table above, and WCAG 2.x contrast (`CATheme.contrastRatio`) in light and dark:

- 4.5:1 for text: `text` and `secondaryText` on `panel` and `windowBackground`; `text` on `accentSoft`
  (checked option card); `accentText` on `accentSoft` and `panel`; `onPrimaryButton` on `primaryButton`; `warningText` and `warningLink` on
  `warningBackground`; `danger` on `panel`.
- 3:1 for non-text UI and disabled text: `accent` and `switchOff` on `panel`; `tertiaryText` on `panel`,
  `windowBackground` and `panelSunken` (disabled button).

Change a value only to pass a test, and note it here and in the plan. `CATokensTests` adds the
context-tint checks below, the pinned palette hex values, and the stable raw values.

## Context tints

Every context has a colour (`CAColorToken`, 19 cases). Its **raw values are persisted** in the
configuration (`ContextItem.iconColor`): never rename, remove or re-spell a case, because old
configurations still decode through them.

Views must not paint a token directly. Use `CAColorToken.contextTint(for:)` (via `Color.caTint`), which
is total over all cases and returns the tint for the given appearance (`Color.caTint` resolves it per
appearance), readable on `panel` and `accentSoft`:
pale tokens (white, ghost gray) are darkened in light mode, dark tokens (black, dark blue) lightened in
dark mode, and readable ones keep their palette colour. `CATokensTests` enforces at least 3:1 for every
token in both appearances and pins which tokens are remapped. The raw palette (`rgb`) is kept for
the fixed brand icon.

## Shared components (`Sources/ControlAppUI/DesignSystem/`)

| Component | Notes |
|---|---|
| `ConfidenceRing` | trimmed circle with the integer percent on the shared `CARingSpec.track`; geometry only from a `CARingSpec` preset (`mainStrip` 52/6, `editor` 58/6, `menuPanel` 40/5, `outline` 40/4 pt); the accessibility label comes from a Kit model; value changes animate unless Reduce Motion is on |
| `StatusDot`, `StatusBadge` (`StatusDot.swift`) | rule match state (matching, not matching, unknown, disabled); the shape differs per state, so state is never colour alone; the badge is the dot plus text in a pill |
| `caPill(_:)`, `CAPillTone` (`Pill.swift`) | capsule pill modifier with `accent`, `neutral` and `warning` tones (status and trigger badges, "Switching is off") |
| `AppTile`, `AppAddTile`, `AppTilesGrid`, `ApplicationIcon` (`AppTile.swift`) | application tiles (icon + name, remove badge) and the "Add application" placeholder; the grid renders the Kit `ApplicationTile`s of the editor draft rows; `ApplicationIcon` draws an installed app's icon or the generic one |
| `Chip`, `ChipFlow` (`Chip.swift`) | small `caPill(.neutral)` label with an optional tinted dot (object chips, active-context chip); `ChipFlow` wraps chips onto new lines |
| `IconRailItem` | 44 x 44 pt rail button with `.help` and accessibility label; selected = `accentSoft`; `showsFocus` adds the 2 pt accent outline of a focused rail |
| `SegmentedFilter` | pill-shaped segmented control on `panel` (Actions filters, General "Menu bar shows"); each segment is a button with the selected trait |
| `CAMenuField` | labelled popup (menu) field used for context and evidence pickers |
| `caPanelChrome(radius:highlighted:)` (`Card.swift`) | panel fill and 1 pt border (accent-soft when highlighted) for fields, filters, tiles, ring cards and editor panels |
| `cardChrome(enabled:isSelected:isFocused:)`, `cardInteractions(...)`, `CardGrid`, `CardIconTile`, `CardHeader`, `CardTitle` (`Card.swift`) | rule and action cards: panel fill (`panelSunken` and a dashed border when disabled), 1 pt accent outline when selected, 2 pt when focused; click selects, double-click or Return edits, Delete removes (also used by the Contexts rows); adaptive 300 pt grid where focus selects; the 32 pt type tile; the header row (tile, title over subtitle, trailing badges) |
| `CACard`, `CAAlertBanner` | settings card and error / warning / success banner (paints from `CAAlertKind`) |
| `SourceAlertBanner`, `ActionTestBanner` (`Banners.swift`) | `CAAlertBanner` for an ignored evidence source (with "Open System Settings" when unauthorized) and for a "Test action" result |
| `FieldLabel`, `IssueText`, `ToggleLabel`, `editorPanel()` (`EditorFields.swift`) | editor field caption, validation message, switch title with caption, and the editor panel card |
| `CAButtonStyle` | variants `primary` (teal), `secondary` and `link`; `destructive: true` (`CAButtonSpec.isDestructive`) draws the label in `danger` (Delete, Remove) |
| `CASwitchToggleStyle` | 34 x 20 pt switch; geometry and colours in `CASwitchSpec`; `CAOptionCardToggleStyle` for option cards |
| `CATextFieldStyle` | text fields on `panel` |

`CAComponentGallery` shows them all; render it with `swift run SnapshotTool gallery`.

Screen-level scaffolding shared by several screens lives next to them: `PaneSearchToolbar`, `PaneEmptyState`
and `removalConfirmation(_:item:titleVisibility:message:onRemove:)` in `Panes/PaneScaffold.swift`, and
`EditorSheet` (header, scrolling content, banners, footer), `EditorHeader`, `EditorFooter` (Delete, extra
buttons, Cancel, save), `LabeledField` and `EditorDescriptionField` in `Editors/EditorChrome.swift`. The
main window's icon rail is `IconRail` (`IconRail.swift`, with `MainPane`); the menu-bar label is
`MenuBarLabel` (`MenuBar/MenuBarLabel.swift`).

## The snapshot gate: how to do UI work

`ControlAppUI` has no test target, so views are verified by looking at them:

1. Make logic testable first. Anything a view shows (status text, ring data, filtering, tile lists,
   accessibility labels) is built in a `ControlAppKit` model with a unit test. Write the failing test,
   then the model.
2. Build the view from roles and shared components only.
3. Render the affected scenes in both appearances and open the PNGs:
   `swift run SnapshotTool <scene...> --appearance both --out "$TMPDIR/snap"`.
   Check for clipping, overflow, wrong-theme colours and missing controls. Scenes are registered in
   `Sources/SnapshotTool/main.swift` and are fed by `PreviewFixtures`; add a scene for any new screen.
4. Run `swift test --no-parallel` (serially, never in parallel).
5. If a README scene changed, run `scripts/readme-screenshots.sh` and commit the new `docs/images/`.

## Rules

- **No bundle IDs in the UI.** Applications are shown by name (and icon); bundle IDs exist only in the
  configuration files.
- **Kit models own derived, status and accessibility strings.** Because the UI has no tests, every
  string built from data (titles, status and caption text, chips, accessibility labels) comes from a
  Kit model so `VisibilitySweepTests` and the model tests can check it. Fixed literals (button titles,
  alert and empty-state wording such as "Evaluate now" or "No contexts") may stay in the view; a view
  never composes text from model data itself.
- No colour outside the theme roles and context tints; no new `CAColorToken` raw values without a
  migration plan.
- State is never conveyed by colour alone (shape, text or icon as well), and every icon-only control
  has `.help` and an accessibility label.
