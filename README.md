# ControlApp

ControlApp is a standalone, context-aware menu-bar automation app for macOS, written in Swift and
SwiftUI. It uses the ControlApp design system for its visual language, with the system font throughout.

ControlApp watches the system through **evidence sources**. **Rules** add confidence to **contexts**,
which are arranged in a tree. When a context wins, ControlApp switches to it and runs the departure
and arrival **actions** along the way through the tree.

The app has its own icon (Finder, Dock, notifications and the update dialog), and the main window
shows the running version at the bottom of the icon rail on the left ("vX.Y.Z" over "(build)", or
"Dev" when run with `swift run`).

## Screenshots

ControlApp follows the system appearance: the same window is shown in light and dark below (your
browser picks the matching image). Every context has a confidence ring, rules and actions are cards
with a status badge and an enable switch, and the menu-bar panel lets you tap a ring to force a
context.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/main-window-rules-dark.png">
  <img alt="Main window on the Rules pane: icon rail on the left, a strip of confidence rings for Home, Work and Office, and rule cards with match status, context, confidence bar and enable switch" src="docs/images/main-window-rules-light.png" width="620">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/main-window-actions-dark.png">
  <img alt="Main window on the Actions pane: action cards with arrival or leaving badge, target context, delay and enable switch, plus filters by context and timing" src="docs/images/main-window-actions-light.png" width="620">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/rule-editor-microphone-dark.png">
  <img alt="Rule editor for Microphone in use: application tiles for zoom.us, Slack and FaceTime, context and evidence menus, a confidence ring with slider, and Negate and Enabled switches" src="docs/images/rule-editor-microphone-light.png" width="340">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/contexts-dark.png">
  <img alt="Contexts pane: a tree of Home, Work and the nested Office, each with a confidence ring and a status such as active now, forced or below threshold" src="docs/images/contexts-light.png" width="620">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/menu-bar-dark.png">
  <img alt="Menu-bar panel: Auto pill, a tappable ring for each context, Stick forced contexts switch, and the Evaluate now, Open ControlApp, Check for Updates and Quit commands" src="docs/images/menu-bar-light.png" width="300">
</picture>

The images are rendered from the code by `SnapshotTool`; regenerate them after a UI change with
`scripts/readme-screenshots.sh [X.Y.Z]` (it writes `docs/images/<scene>-<light|dark>.png`, each at most
about 250 KB and the same size in both appearances; the rail shows "vX.Y.Z", by default the version in
`Resources/Info.plist`). The look is described in [docs/DESIGN.md](docs/DESIGN.md).

## Install and updates

Each release on GitHub has two downloads built from the same signed, notarized and stapled app:

- `ControlApp-X.Y.Z.dmg` — the download for people: open it and drag ControlApp to Applications.
- `ControlApp-X.Y.Z.zip` — the archive the built-in updater (Sparkle) installs.

ControlApp checks for updates once a day when "Check for updates automatically" is on (General ▸
Updates), and asks before installing unless "Install updates automatically" is on. "Check Now" in
General ▸ Updates and "Check for Updates…" in the menu-bar panel check straight away. How releases are
built and published is described in [docs/RELEASING.md](docs/RELEASING.md).

Going back from 1.1.0 to 1.0.0 is possible, but once 1.0.0 saves the configuration it keeps only the
first item of each rule and action (the first Wi-Fi network, time range, application, …). Microphone
rules are the exception: 1.0.0 keeps all their applications. An application changed in 1.0.0 keeps the
name 1.1.0 stored for the previous one, so after upgrading again an app that is not installed may show
that outdated name until it is picked again. Back up `~/Library/Application Support/ControlApp` before
downgrading.

## Requirements

- macOS 15 or later
- Xcode 27 (Swift 6 toolchain); the package builds in Swift 6 language mode with strict concurrency

## Build, test, run

```sh
swift build                      # debug build
swift test --no-parallel         # unit tests (Swift Testing); always run serially
scripts/build-app.sh             # release build -> ad-hoc signed build/ControlApp.app
open build/ControlApp.app      # launch (menu-bar only app, LSUIElement)
swift run SnapshotTool           # render every pane to build/snapshots/<scene>-<light|dark>.png
```

`SnapshotTool` accepts scene names, `--appearance light|dark|both` and `--out DIR`. It renders
offscreen and needs no window server permissions. `scripts/readme-screenshots.sh` renders the README
scenes into `docs/images/`.

## Permissions

- **Location**: macOS treats the Wi-Fi network name (SSID/BSSID) as location data. Without this
  permission the Wi-Fi source reports "unauthorized" and its rules are ignored. The Evidence Sources
  and Rules panes show a "Grant access" link.
- **Automation (Apple Events)**: requested the first time an AppleScript action controls another app.
  The Pause music action asks once per player (Music, Spotify) the first time it pauses that app. Its
  script is given up on after 10 s, and the consent prompt can stay open longer than that, so the first
  run may fail. To grant access beforehand, run the action with "Test action" (the action card's context
  menu in the Actions pane, or the action editor) while the player is open, once per player: Test action
  skips players that are not running and still reports success, so it brings up no prompt for them.
- **Microphone**: none. The Microphone source reads which processes capture audio input from CoreAudio
  and needs no permission prompt.
- **Notifications**: used for "Switched to …" and "ControlApp x.y.z is available" notices
  (General → Notifications) and the Notification action. Clicking the "is available" notice opens the update.
  ControlApp asks at launch when the notices are on. A Notification action never waits for the prompt:
  without permission it fails with a message in the event log (and brings the prompt up if you were
  never asked), so the next one works once you allow it.
- A bundle built with `scripts/build-app.sh` is ad-hoc signed, so its code identity changes with every
  build. macOS may ask for the permissions again after a rebuild. Released builds are Developer ID
  signed and keep the same code identity from one version to the next.

## Event log

The Event log card in the Advanced pane lists context switches, action results and errors. Pause stops
the list from updating (new entries are counted as hidden), Clear empties it. Clear removes detailed
entries too, also those hidden while the Detailed log checkbox is off; it is disabled while the visible
list is empty, even when hidden detailed entries exist.

The **Detailed log** checkbox in the card's toolbar adds a trace for debugging: trigger events, source
status changes, rule results, switching decisions (with the trigger that caused them), transition plans,
planned, started and dropped actions, and what the Pause music action found (which players were running
and whether the pause script was sent). The checkbox is stored as `detailedLog` in `settings.json`.
Detailed entries are recorded even while the checkbox is off, so turning it on shows what just happened;
they are kept in their own bounded buffer and never push normal entries out of the log. Rule and source
lines are written only when a line would change (a new result, or an edited label, context or
confidence), with a full snapshot after the first evaluation, after Clear and when the checkbox is turned
on; Clear and turning the checkbox on start that evaluation straight away. A trigger that arrives while
an evaluation runs is folded into it and reported once per evaluation; the re-run it causes names the
latest folded trigger, or none when a timer tick came in after it. With the checkbox off the log looks exactly as before.

## Configuration

All configuration is JSON in `~/Library/Application Support/ControlApp/`:
`contexts.json`, `rules.json`, `actions.json`, `settings.json`. A save writes all four to temporary
files first and then renames them into place, so a save that fails leaves the previous one intact. A
`minimumConfidence` outside 0.5–1.0 or an `updateInterval` outside 1–300 s is clamped when the settings
are read. A file that cannot
be read or decoded is renamed to `<name>.json.bak` and replaced by defaults. Advanced → "Reveal in
Finder" opens the folder.

### Configuration file format

Every rule and action stores its items as a list `objects` (one dictionary per Wi-Fi network, time
range, application, …, in the order shown in the editor) and, for 1.0.0, a copy of the first item as
`parameter` (microphone rules: every application as one comma-separated `bundleIDs` value). A file
written by 1.0.0 (only `parameter`) loads unchanged. Applications are stored internally as `bundleID`
plus the display `name` captured when the app was added; the name is shown when the app is no longer
installed. The app never shows bundle IDs. A microphone rule's application also matches its helper
processes, whose bundle IDs start with the app's bundle ID and a dot.

## Architecture

SwiftPM package with four targets:

| Target | Kind | Contents |
|---|---|---|
| `ControlAppKit` | library | models, context tree, engines, config store, evidence sources, actions, coordinator, view models, design tokens and theme roles |
| `ControlAppUI` | library | ControlApp SwiftUI components, main window, icon rail, panes, editors, menu-bar content |
| `ControlApp` | executable | `@main` app: `MenuBarExtra` + `Window(id: "main")`, `AppDelegate` owning the coordinator |
| `SnapshotTool` | executable | headless PNG renderer for the UI (offscreen `NSHostingView` + `cacheDisplay`) |

Every system access sits behind a small protocol (probes, actuators, `CommandRunner`, `TriggerSource`,
`LoginItemService`), and tests replace it with a fake. The real adapters are thin and are not unit-tested,
except `CoreAudioMicrophoneHAL`, whose listener registry is tested with injected HAL calls.

### Engine pipeline

`ControlAppCoordinator` (`@MainActor`) runs one `tick()` per evaluation:

```
evidence sources (SourceRegistry.refresh)
  -> ConfidenceEngine    per-context guesses
  -> SwitchingEngine     new active context set (threshold, smoothing, default, sticky, multi mode)
  -> TransitionPlanner   departure/arrival actions with delays
  -> ActionPerformer     runs each action through its ActionHandler
```

Ticks come from a timer (`updateInterval`, default 10 s). They also run straight away on wake, on a
network or Wi-Fi change, when an app launches, quits or becomes active, and when the set of processes
capturing microphone input changes. With smoothing on, a microphone trigger that leaves a change
awaiting confirmation schedules one follow-up evaluation after 0.2 s, so that switch does not wait for
the next timer tick. A change first seen on a timer tick or on another trigger is still confirmed by the
next evaluation, at the latest the next timer tick (up to one `updateInterval`); falling back to the
default context is immediate.

**Confidence.** A rule holds one or more items (Wi-Fi networks, time ranges, applications, …) and
matches when ANY of them matches. If none matches but the source cannot tell for at least one of them
(for example a host that has not been pinged yet), the rule is ignored for this evaluation; it counts
as not matching only when every item is known not to match. "Negate" flips only these known results,
so a negated rule is ignored in the same cases. A rule is also ignored when it is disabled, when its
source is disabled, or when its source has no data. For each matching rule with
confidence `c` on context `X`, every context `D` in the subtree of `X` gets

```
acc[D] *= 1 - c * (1 - 0.03 * (depth(D) - depth(X)))      # acc starts at 1
guess[D] = 1 - acc[D]                                       # 0 when no rule matches
```

This is a noisy-OR with a 3 % decay per tree level.

**Switching.** Nothing changes while switching is disabled or while a forced context is sticky. The
target set is the best context at or above `minimumConfidence` (default 0.75), or, in multiple-context
mode, every context at or above it. If the target set is empty and a default context is set, the
default is applied straight away. If there is no default, the current set stays. With smoothing on,
a change must survive two evaluations in a row before it is applied. In single-context mode the
current context is kept until its replacement is confirmed; extra active contexts (left over from
multiple-context mode) are dropped after the usual two evaluations.

**Transition.** Departures are the contexts left, including their ancestors, deepest first. Arrivals
are the contexts entered, shallowest first. Departure actions run in descending delay order. Arrival
actions start after the largest departure delay and run in ascending delay order. Actions run one at
a time: an action starts at its planned time or when the action before it has finished, whichever is
later, so every departure finishes before the first arrival starts. At launch the saved contexts are
restored without running arrival actions. Forcing a context runs a full transition.

An action that has not started yet is dropped when a later change makes it moot: an arrival action
of a context that is no longer active (or was removed), or a departure action of a context that is
active again. Pending actions of contexts whose state did not change are kept. Actions with a `delay`
that is negative, not finite or longer than one day (possible only in a hand-edited file) never run and
are reported in the event log.

Leaving a context and coming back before anything happened runs nothing. When a change drops all
pending arrival actions of a context before the first of them had its turn, that context counts as
never entered and its departure actions are skipped in that change; likewise a context whose pending
departure actions were all dropped counts as never left and its arrival actions are skipped. Example:
Home → Work → Home within the delay of Home's departure action runs no action at all. Once one action
of the phase had its turn, the counterpart runs as usual. A context without actions for the phase has
nothing pending, so its counterpart always runs.

A pending action is looked up again when its turn comes. It runs as it is configured at that moment,
and it is skipped (with a line in the event log) when it was removed, disabled, or moved to another
context or phase in the meantime.

An action that does not return is given up on after 60 s, with an error in the event log, and the next
action starts; the action itself is not stopped. Script, pause music and speak actions stop themselves at
their own limit; for them the wait is that limit plus 5 s when this is longer than 60 s. Open and Quit
application actions give each app 10 s and their limit is 10 s per app plus 2 s, so a long list of apps
is never cut short.

The coordinator runs every action through `ActionHandler.perform(_:report:)` and writes each line the
handler reports to the detailed log at once, so lines reported before a failure or a timeout are kept.
Handlers without diagnostics use the default implementation, which calls `perform(_:)` and reports
nothing; Pause music reports, per player, whether it was running and how its script went. A line
reported after the watchdog gave up on the action is marked "(reported after the action was given up
on)"; the watchdog closes the action's report window at the moment its time is up.

Moving a context in the tree while it (or a descendant) is active is a transition too: the departure
actions of the ancestors it leaves and the arrival actions of the ancestors it enters run; the active
set itself does not change. Removing a context runs no actions.

Enabled evidence sources are refreshed concurrently. Disabled shell-script and host rules are not
run or pinged.

### Rule types

Fields are named as in the rule editor. A rule holds one or more rows of these fields ("Add network",
"Add time range", "Add application", …) and matches when any row matches (see Confidence above). Power
source is limited to one row, because AC power or battery would always match. Time of day accepts
several ranges, e.g. 09:00–12:00 and 13:00–18:00 on weekdays.

| Rule type | Source | Fields (per row) | Matches when |
|---|---|---|---|
| Wi-Fi network | Wi-Fi | Network name (SSID) | connected to a network with this exact name (needs Location) |
| Wi-Fi access point | Wi-Fi | Access point (BSSID, `aa:bb:cc:dd:ee:ff`) | connected to this access point (needs Location) |
| IP address | IP Address | Network (CIDR) or address, IPv4/IPv6 | any interface has an address in the network |
| Time of day | Time of Day | Day (every day, weekdays, weekends, Monday … Sunday), From, Until (`HH:mm`) | the time is in [From, Until); From later than Until wraps past midnight |
| Running application | Running Application | Application | the app is running |
| Active application | Active Application | Application | the app is frontmost |
| Power source | Power | Power source (AC power or battery); one row only | the Mac runs on this power source |
| Monitor | Monitor | Display name and/or Display ID (`vendor:model:serial`) | a connected display matches every given field |
| Mounted volume | Mounted Volume | Volume name | a volume with this name is mounted (startup volume excluded) |
| USB device | USB | Vendor ID, optional Product ID (hex `0x05ac` or decimal) | a matching USB device is connected |
| Audio output | Audio Output | Output device | this is the default output device |
| Host availability | Host Availability | Host name or address | the host answers a single ping |
| Shell script | Shell Script | Command | `/bin/sh -c command` exits 0; killed after 5 s = no match |
| Context is active | Active Context | Context | that context is active |
| Microphone in use | Microphone | Application | the app is capturing microphone input, itself or through one of its helper processes |

Applications are picked by name: "Add application" (or "Choose application…" on an empty row) opens a
search over the apps in `/Applications`, `/Applications/Utilities`, `/System/Applications`,
`/System/Applications/Utilities` and `~/Applications` (plus one subfolder level); type part of the name,
then click a result or press Return. "Choose…" picks any app from a folder. Each app gets its own row with
its icon and name. The rule editor also suggests the running apps, and microphone rules can add all
common video-call apps (Zoom, Slack, Microsoft Teams, Webex, FaceTime) at once.

Notes on Microphone in use:

- An app's helper processes count as the app: choosing Google Chrome also matches Chrome's helpers and
  Chrome Canary. The rule editor's suggestions credit a capturing process to the most specific running
  app (Chrome Canary rather than Chrome).
- Safari and other WebKit pages capture through a shared WebKit process that cannot be attributed to
  Safari, so a Safari meeting does not match Safari.
- New evidence sources are turned on only on first launch. Existing installs must enable "Microphone"
  in Evidence Sources.

Names and other text compare case-insensitively, except the SSID.

### Action types

Fields are named as in the action editor.

| Action type | Fields | Effect |
|---|---|---|
| Open application | Applications (one row each, opened in order) | launches or activates each app in turn |
| Quit application | Applications (one row each, quit in order) | asks each running app to quit, in turn |
| Open URL | URL (with scheme) | opens it with the default handler |
| Shell script | Command, optional Timeout (s, default 5, at most 3600) | runs `/bin/sh -c command`; killed on timeout; a nonzero exit is an error |
| AppleScript | Script, optional Timeout (s, default 5, at most 3600) | runs the script with `/usr/bin/osascript`, outside the app's main thread; killed on timeout; a script error is an error, reported with the message `osascript` printed |
| Speak text | Text to speak | speaks with the system voice; stopped if it has not finished after 0.5 s per character (at least 30 s) |
| Mute | Sound output (mute, unmute, toggle) | changes the default output device's mute state |
| Notification | Title, optional Message | posts a user notification; fails without waiting when the permission is missing |
| Desktop picture | Image file (absolute or `~` path) | sets the desktop picture on every screen |
| Wi-Fi power | Wi-Fi (turn on, turn off) | turns the Wi-Fi radio on or off |
| Pause music | none | pauses Apple Music and Spotify, each only if it is running; never launches them. Needs Automation permission for each app; a failure of one player does not stop the other and is reported as one error |

Open and Quit application pick their apps the same way as rules ("Add application", search by name,
"Choose…"). A failure on one app does not stop the others; afterwards one error names every app that
failed, e.g. "Could not open Zoom, Slack". In the Actions pane such an action without a description
is listed by its apps, e.g. "Open Zoom, Slack +1".

Every action also has when (arrival, departure, both), delay (0–3600 s in the editor; a hand-edited
file may go up to 86400 s), enabled and a description.
"Test action" (in the action card's context menu or in the action editor) runs an action straight away.

### Working with rules and actions

Rules and actions are shown as cards. Click a card to select it; double-click it or press Return to
edit it. Press Delete, or choose "Remove…" from the card's context menu, to remove it (ControlApp asks
for confirmation first). The switch on each card enables or disables it. The context menu also has
"Negate" for a rule and "Test action" for an action; both are in the editors too. A card's title is the
description you wrote, or the rule or action type when there is none.

## Not implemented yet

- privileged-helper actions: firewall, sharing services, Time Machine, display and system sleep
- app-specific AppleScript actions for Messages and Mail, and for Music beyond pausing (the generic
  AppleScript action covers them)
- Bluetooth, map-based location, ambient light, laptop lid, Bonjour, DNS/search-domain and remote
  desktop sources
- waiting for the screen saver to exit or the screen to unlock before running actions
