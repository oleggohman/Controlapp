# ControlApp

ControlApp is a standalone, context-aware menu-bar automation app for macOS, written in Swift and
SwiftUI. It uses the ControlApp design system for its visual language, with the system font throughout.

ControlApp watches the system through **evidence sources**. **Rules** add confidence to **contexts**,
which are arranged in a tree. When a context wins, ControlApp switches to it and runs the departure
and arrival **actions** along the way through the tree.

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
offscreen and needs no window server permissions.

## Permissions

- **Location**: macOS treats the Wi-Fi network name (SSID/BSSID) as location data. Without this
  permission the Wi-Fi source reports "unauthorized" and its rules are ignored. The Evidence Sources
  and Rules panes show a "Grant access" link.
- **Automation (Apple Events)**: requested the first time an AppleScript action controls another app.
  The Pause music action asks once per player (Music, Spotify) the first time it pauses that app. Its
  script is given up on after 10 s, and the consent prompt can stay open longer than that, so the first
  run may fail. To grant access beforehand, run the action with "Test action" in the Actions pane while
  the player is open, once per player: Test action skips players that are not running and still reports
  success, so it brings up no prompt for them.
- **Microphone**: none. The Microphone source reads which processes capture audio input from CoreAudio
  and needs no permission prompt.
- **Notifications**: used for "Switched to …" and "ControlApp x.y.z is available" notices
  (General → Notifications) and the Notification action. Clicking the "is available" notice opens the update.
  ControlApp asks at launch when the notices are on. A Notification action never waits for the prompt:
  without permission it fails with a message in the event log (and brings the prompt up if you were
  never asked), so the next one works once you allow it.
- The bundle is ad-hoc signed, so its code identity changes with every build. macOS may ask for the
  permissions again after a rebuild.

## Configuration

All configuration is JSON in `~/Library/Application Support/ControlApp/`:
`contexts.json`, `rules.json`, `actions.json`, `settings.json`. A save writes all four to temporary
files first and then renames them into place, so a save that fails leaves the previous one intact. A
`minimumConfidence` outside 0.5–1.0 or an `updateInterval` outside 1–300 s is clamped when the settings
are read. A file that cannot
be read or decoded is renamed to `<name>.json.bak` and replaced by defaults. Advanced → "Reveal in
Finder" opens the folder.

## Architecture

SwiftPM package with four targets:

| Target | Kind | Contents |
|---|---|---|
| `ControlAppKit` | library | models, context tree, engines, config store, evidence sources, actions, coordinator, view models, design tokens |
| `ControlAppUI` | library | ControlApp SwiftUI components, main window, sidebar, panes, editors, menu-bar content |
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
capturing microphone input changes. With smoothing on, a switch to another context needs a second
evaluation, at the latest the next timer tick (up to one `updateInterval`); falling back to the default
context is immediate.

**Confidence.** A rule matches when `source.matches(rule) XOR negate`. A rule is ignored when it is
disabled, when its source is disabled, or when its source has no data. For each matching rule with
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
their own limit; for them the wait is that limit plus 5 s when this is longer than 60 s.

Moving a context in the tree while it (or a descendant) is active is a transition too: the departure
actions of the ancestors it leaves and the arrival actions of the ancestors it enters run; the active
set itself does not change. Removing a context runs no actions.

Enabled evidence sources are refreshed concurrently. Disabled shell-script and host rules are not
run or pinged.

### Rule types

| Rule type | Source | Parameters | Matches when |
|---|---|---|---|
| `wifiSSID` | Wi-Fi | `ssid` | connected to the network with this exact name (needs Location) |
| `wifiBSSID` | Wi-Fi | `bssid` (`aa:bb:cc:dd:ee:ff`) | connected to this access point (needs Location) |
| `ipAddress` | IP Address | `network` (CIDR or single address, IPv4/IPv6) | any interface has an address in the network |
| `timeOfDay` | Time of Day | `day` (`any`, `weekday`, `weekend`, `monday` … `sunday`), `start`, `end` (`HH:mm`) | the time is in [start, end); `start > end` wraps past midnight |
| `runningApplication` | Running Application | `bundleID` | an app with this bundle ID is running |
| `activeApplication` | Active Application | `bundleID` | this app is frontmost |
| `power` | Power | `source` (`ac` or `battery`) | the Mac runs on this power source |
| `monitor` | Monitor | `name` and/or `id` (`vendor:model:serial`) | a connected display matches every given parameter |
| `mountedVolume` | Mounted Volume | `name` | a volume with this name is mounted (startup volume excluded) |
| `usbDevice` | USB | `vendorID`, optional `productID` (hex `0x05ac` or decimal) | a matching USB device is connected |
| `audioOutput` | Audio Output | `name` | this is the default output device |
| `hostAvailability` | Host Availability | `host` | the host answers a single ping |
| `shellScript` | Shell Script | `command` | `/bin/sh -c command` exits 0; killed after 5 s = no match |
| `contextActive` | Active Context | `context` (context UUID) | that context is active |
| `microphoneInUse` | Microphone | `bundleIDs` (comma-separated; spaces and newlines also separate) | any listed app is capturing microphone input, itself or through a helper process `<id>.*` |

Notes on `microphoneInUse`:

- Helper matching is a plain prefix: `com.google.Chrome` also matches `com.google.Chrome.helper` and
  Chrome Canary (`com.google.Chrome.canary…`). The rule editor's suggestions credit a capturing process
  to the running app with the longest matching bundle ID.
- Safari and other WebKit pages capture through `com.apple.WebKit.GPU`, which cannot be attributed to
  Safari. A Safari meeting does not match `com.apple.Safari`.
- New evidence sources are turned on only on first launch. Existing installs must enable "Microphone"
  in Evidence Sources.

Names, bundle IDs and other text compare case-insensitively, except the SSID.

### Action types

| Action type | Parameters | Effect |
|---|---|---|
| `openApplication` | `bundleID` | launches or activates the app |
| `quitApplication` | `bundleID` | asks the running app to quit |
| `openURL` | `url` (with scheme) | opens it with the default handler |
| `shellScript` | `command`, optional `timeout` (s, default 5, at most 3600) | runs `/bin/sh -c command`; killed on timeout; a nonzero exit is an error |
| `appleScript` | `script`, optional `timeout` (s, default 5, at most 3600) | runs the script with `/usr/bin/osascript`, outside the app's main thread; killed on timeout; a script error is an error, reported with the message `osascript` printed |
| `speak` | `text` | speaks with the system voice; stopped if it has not finished after 0.5 s per character (at least 30 s) |
| `mute` | `state` (`on` = muted, `off`, `toggle`) | changes the default output device's mute state |
| `notification` | `title`, optional `body` | posts a user notification; fails without waiting when the permission is missing |
| `desktopBackground` | `path` (absolute or `~` image file) | sets the desktop picture on every screen |
| `wifiPower` | `state` (`on` or `off`) | turns the Wi-Fi radio on or off |
| `pauseMusic` | none | pauses Apple Music and Spotify, each only if it is running; never launches them. Needs Automation permission for each app; a failure of one player does not stop the other and is reported as one error |

Every action also has `when` (arrival, departure, both), `delay` (0–3600 s in the editor; a hand-edited
file may go up to 86400 s), `enabled` and a description.
The Actions pane can run an action straight away with "Test action".

## Not implemented yet

- privileged-helper actions: firewall, sharing services, Time Machine, display and system sleep
- app-specific AppleScript actions for Messages and Mail, and for Music beyond pausing (the generic
  AppleScript action covers them)
- Bluetooth, map-based location, ambient light, laptop lid, Bonjour, DNS/search-domain and remote
  desktop sources
- in-app updates
- waiting for the screen saver to exit or the screen to unlock before running actions
