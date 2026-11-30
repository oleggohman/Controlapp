import Foundation
import ControlAppKit

/// Sample coordinator for snapshots and previews: fake sources and system services, a throwaway
/// config directory and seeded Home / Work / Office contexts with rules and actions.
/// Nothing here touches the real system; actions only reach no-op actuators.
@MainActor
public enum PreviewFixtures {
    /// Fixed sidebar version label so main-window snapshots don't depend on the build.
    public static let versionText = "Version 9.8.7 (65)"

    /// Stable IDs so panes can refer to the sample contexts.
    public static let homeID = UUID(uuidString: "00000000-0000-0000-0000-00000000A001")!
    public static let workID = UUID(uuidString: "00000000-0000-0000-0000-00000000A002")!
    public static let officeID = UUID(uuidString: "00000000-0000-0000-0000-00000000A003")!

    public static var contexts: [ContextItem] {
        [
            ContextItem(id: homeID, name: "Home", iconColor: .blue),
            ContextItem(id: workID, name: "Work", iconColor: .purple),
            ContextItem(id: officeID, parentID: workID, name: "Office", iconColor: .pink),
        ]
    }

    public static var rules: [Rule] {
        [
            // No description: the table shows the generated summary ("Wi-Fi: HomeNet, HomeNet-5G").
            Rule(type: .wifiSSID, objects: [["ssid": "HomeNet"], ["ssid": "HomeNet-5G"]], contextID: homeID,
                 confidence: 0.9),
            Rule(type: .ipAddress, objects: [["network": "10.20.0.0/16"]], contextID: workID, confidence: 0.7,
                 description: "IP address in 10.20.0.0/16"),
            Rule(type: .monitor, objects: [["name": "DELL U2723QE"]], contextID: officeID, confidence: 0.8,
                 description: "Monitor DELL U2723QE connected"),
            Rule(type: .timeOfDay, objects: [["day": "weekday", "start": "09:00", "end": "18:00"]],
                 contextID: workID, confidence: 0.5, description: "Weekdays 09:00–18:00"),
            Rule(type: .power, objects: [["source": "battery"]], contextID: homeID, confidence: 0.4,
                 description: "Running on battery", negate: true),
            Rule(type: .timeOfDay, objects: [["day": "weekend", "start": "00:00", "end": "00:00"]],
                 contextID: homeID, confidence: 0.6, description: "Weekend, all day", enabled: false),
            Rule(type: .microphoneInUse,
                 objects: [["bundleID": "us.zoom.xos", "name": "Zoom"],
                           ["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"],
                           ["bundleID": "com.apple.FaceTime", "name": "FaceTime"]],
                 contextID: workID, confidence: 0.6),
        ]
    }

    public static var actions: [ActionItem] {
        [
            // Several apps without a description: the table shows the generated summary ("Open Slack, Safari +1").
            ActionItem(type: .openApplication,
                       objects: [["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"],
                                 ["bundleID": "com.apple.Safari", "name": "Safari"],
                                 ["bundleID": "us.zoom.xos", "name": "zoom.us"]],
                       contextID: workID, when: .arrival),
            ActionItem(type: .quitApplication, objects: [["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"]],
                       contextID: workID, when: .departure, description: "Quit Slack"),
            ActionItem(type: .mute, objects: [["state": "on"]], contextID: officeID, when: .arrival,
                       delay: 2, description: "Mute sound"),
            ActionItem(type: .desktopBackground, objects: [["path": "/Library/Desktop Pictures/Home.heic"]],
                       contextID: homeID, when: .arrival, description: "Home wallpaper"),
            ActionItem(type: .shellScript, objects: [["command": "~/bin/backup.sh --quiet"]], contextID: homeID,
                       when: .both, delay: 90, description: ""),
            ActionItem(type: .wifiPower, objects: [["state": "off"]], contextID: officeID, when: .departure,
                       enabled: false),
            ActionItem(type: .pauseMusic, contextID: workID, when: .arrival, description: "Pause music"),
        ]
    }

    /// Rule types the sample sources report as matching (so Work › Office has the highest confidence).
    private static let matchingRuleTypes: Set<RuleType> = [.ipAddress, .monitor, .timeOfDay]

    /// Sources turned off in the sample settings, so the Evidence Sources pane shows that state.
    private static let disabledSourceIDs: Set<SourceID> = [.usb, .shellScript]

    /// Stand-ins for the built-in sources (same IDs, names and rule types) with canned status,
    /// matches and suggestions. Wi-Fi lacks Location permission; Host Availability has no data yet.
    private static func makeSources() -> [any EvidenceSource] {
        func source(
            _ id: SourceID, _ name: String, _ ruleTypes: [RuleType], status: SourceStatus = .ok,
            suggestions: [RuleSuggestion] = [], applications: [RunningApp] = []
        ) -> PreviewEvidenceSource {
            PreviewEvidenceSource(id: id, name: name, ruleTypes: ruleTypes, status: status,
                                  matchingTypes: matchingRuleTypes, suggestions: suggestions,
                                  applications: applications)
        }
        return [
            source(.wifi, "Wi-Fi", [.wifiSSID, .wifiBSSID], status: .unauthorized(WiFiSource.unauthorizedReason)),
            source(.ipAddress, "IP Address", [.ipAddress], suggestions: [
                RuleSuggestion(type: .ipAddress, object: ["network": "10.20.0.0/16"],
                               description: "IP address in 10.20.0.0/16"),
                RuleSuggestion(type: .ipAddress, object: ["network": "192.168.1.0/24"],
                               description: "IP address in 192.168.1.0/24"),
            ]),
            source(.timeOfDay, "Time of Day", [.timeOfDay]),
            source(.runningApplication, "Running Application", [.runningApplication], suggestions: [
                RuleSuggestion(type: .runningApplication,
                               object: ["bundleID": "com.apple.Safari", "name": "Safari"],
                               description: "Safari is running"),
                RuleSuggestion(type: .runningApplication,
                               object: ["bundleID": "com.tinyspeck.slackmacgap", "name": "Slack"],
                               description: "Slack is running"),
                RuleSuggestion(type: .runningApplication,
                               object: ["bundleID": "us.zoom.xos", "name": "zoom.us"],
                               description: "zoom.us is running"),
            ], applications: [
                RunningApp(bundleID: "com.apple.Safari", name: "Safari"),
                RunningApp(bundleID: "com.tinyspeck.slackmacgap", name: "Slack"),
                RunningApp(bundleID: "us.zoom.xos", name: "zoom.us"),
            ]),
            source(.activeApplication, "Active Application", [.activeApplication]),
            source(.power, "Power", [.power], suggestions: [
                RuleSuggestion(type: .power, object: ["source": "ac"], description: "Running on AC power"),
            ]),
            source(.monitor, "Monitor", [.monitor], suggestions: [
                RuleSuggestion(type: .monitor, object: ["name": "DELL U2723QE"],
                               description: "DELL U2723QE is connected"),
            ]),
            source(.mountedVolume, "Mounted Volume", [.mountedVolume]),
            source(.usb, "USB", [.usbDevice]),
            source(.audioOutput, "Audio Output", [.audioOutput]),
            source(.microphone, "Microphone", [.microphoneInUse], suggestions: [
                RuleSuggestion(type: .microphoneInUse, object: ["bundleID": "us.zoom.xos", "name": "zoom.us"],
                               description: "Microphone in use by zoom.us"),
            ]),
            source(.hostAvailability, "Host Availability", [.hostAvailability], status: .noData),
            source(.shellScript, "Shell Script", [.shellScript]),
            ContextEvidenceSource(),
        ]
    }

    /// Parent of every preview configuration directory of this process.
    private static let temporaryRoot = FileManager.default.temporaryDirectory
        .appendingPathComponent("ControlAppPreview-\(UUID().uuidString)", isDirectory: true)

    /// Deletes the configuration directories created by `makeCoordinator`. Call when the preview
    /// coordinators are no longer used (the snapshot tool does on exit).
    public static func removeTemporaryFiles() {
        try? FileManager.default.removeItem(at: temporaryRoot)
    }

    /// A coordinator loaded from a fresh temp directory seeded with the sample configuration.
    /// `settings` overrides the defaults (sample sources enabled except USB and Shell Script,
    /// Office forced active, a few sample log entries).
    public static func makeCoordinator(settings: Settings? = nil) -> ControlAppCoordinator {
        let directory = temporaryRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let store = ConfigStore(directory: directory)
        let sources = makeSources()

        var seeded = settings ?? Settings()
        if settings == nil {
            seeded.enabledSources = Set(sources.map(\.id)).subtracting(disabledSourceIDs)
        }
        try? store.save(Configuration(contexts: contexts, rules: rules, actions: actions, settings: seeded))

        let coordinator = ControlAppCoordinator(
            store: store,
            registry: SourceRegistry(sources: sources),
            performer: .standard(actuator: PreviewActuator(), runner: PreviewCommandRunner(),
                                 systemActuator: PreviewActuator()),
            scheduler: PreviewScheduler(),
            timer: PreviewTimer(),
            triggers: PreviewTriggers(),
            applications: applications
        )
        // Show a sample context as active; the transition's actions go to the no-op scheduler.
        if settings == nil {
            coordinator.forceContext(homeID)
            coordinator.log("Arrival action \"Home wallpaper\" performed")
            coordinator.log("Host nas.local did not answer within 2 s", level: .warning)
            coordinator.log("Arrival action \"Open Slack\" failed: the application could not be found", level: .error)
            coordinator.forceContext(officeID)
        }
        return coordinator
    }

    /// Sample installed apps, found by bundle ID (the index stays empty until a picker refreshes it).
    /// Paths of apps missing on this Mac fall back to the generic application icon.
    private static var applications: ApplicationCatalog {
        ApplicationCatalog(enumerator: FixedApplicationEnumerator(installedApplications),
                           lookup: FixedApplicationLookup(installedApplications))
    }

    /// The sample apps already indexed, so a picker shows results without waiting for a scan (snapshots).
    public static func makeIndexedApplicationCatalog() -> ApplicationCatalog {
        ApplicationCatalog(enumerator: FixedApplicationEnumerator(installedApplications),
                           lookup: FixedApplicationLookup(installedApplications),
                           index: ApplicationIndex(apps: installedApplications))
    }

    private static let installedApplications = [
        ("us.zoom.xos", "zoom.us", "/Applications/zoom.us.app"),
        ("com.tinyspeck.slackmacgap", "Slack", "/Applications/Slack.app"),
        ("com.apple.Safari", "Safari", "/Applications/Safari.app"),
        ("com.apple.FaceTime", "FaceTime", "/System/Applications/FaceTime.app"),
        ("com.apple.systempreferences", "System Settings", "/System/Applications/System Settings.app"),
        ("com.apple.screenshot.launcher", "Screenshot", "/System/Applications/Utilities/Screenshot.app"),
    ].map { InstalledApplication(bundleID: $0.0, name: $0.1, url: URL(fileURLWithPath: $0.2)) }

    /// Login item service that only remembers the flag.
    public static func makeLoginItemService(enabled: Bool = false) -> any LoginItemService {
        PreviewLoginItemService(isEnabled: enabled)
    }

    /// Updates settings for snapshots. By default over a `NoUpdateController` (never checks, so "Check Now"
    /// stays disabled); `canCheck: true` mirrors the shipped app, whose updater can check while idle.
    /// The sample last check is 2027-01-15 08:00 UTC, shown in UTC so snapshots are stable.
    public static func makeUpdatesModel(lastCheck: Date? = Date(timeIntervalSince1970: 1_800_000_000),
                                        canCheck: Bool = false) -> UpdatesSettingsModel {
        let controller: any UpdateController = canCheck
            ? PreviewUpdateController(lastCheck: lastCheck)
            : NoUpdateController(lastCheck: lastCheck)
        return UpdatesSettingsModel(controller: controller, timeZone: TimeZone(identifier: "UTC")!)
    }
}

/// Evidence source with a fixed status that matches the rules whose type is in `matchingTypes`
/// (nothing while its status is not `.ok`).
@MainActor
private final class PreviewEvidenceSource: EvidenceSource, ApplicationSuggesting {
    let id: SourceID
    let name: String
    let ruleTypes: [RuleType]
    let status: SourceStatus
    private let matchingTypes: Set<RuleType>
    private let fixedSuggestions: [RuleSuggestion]
    private let fixedApplications: [RunningApp]

    init(id: SourceID, name: String, ruleTypes: [RuleType], status: SourceStatus,
         matchingTypes: Set<RuleType>, suggestions: [RuleSuggestion], applications: [RunningApp]) {
        self.id = id
        self.name = name
        self.ruleTypes = ruleTypes
        self.status = status
        self.matchingTypes = matchingTypes
        self.fixedSuggestions = suggestions
        self.fixedApplications = applications
    }

    func matches(object: [String: String], type: RuleType) -> Bool? {
        guard status == .ok else { return nil }
        return matchingTypes.contains(type)
    }

    /// Fixed suggestions so the rule editor has something to offer.
    func suggestions() -> [RuleSuggestion] {
        fixedSuggestions
    }

    /// Fixed applications so the action editor has bundle IDs to offer.
    func suggestedApplications() -> [RunningApp] {
        fixedApplications
    }
}

/// Action dependencies that do nothing, so "Test action" in previews never touches the system.
private struct PreviewActuator: SystemActuator, SystemControlActuator {
    func openApplication(bundleID: String) async throws {}
    func openURL(_ url: URL) async throws {}
    func quitApplication(bundleID: String) async throws {}
    func runAppleScript(_ source: String, timeout: TimeInterval) async throws {}
    func isApplicationRunning(bundleID: String) async -> Bool { false }
    func speak(_ text: String) async throws {}
    func isOutputMuted() async throws -> Bool { false }
    func setOutputMuted(_ muted: Bool) async throws {}
    func postNotification(title: String, body: String) async throws {}
    func setDesktopImage(_ url: URL) async throws {}
    func setWiFiPower(_ on: Bool) async throws {}
}

private struct PreviewCommandRunner: CommandRunner {
    func run(executable: String, arguments: [String], timeout: TimeInterval) async -> CommandResult { .exited(0) }
}

/// Drops scheduled work.
@MainActor
private final class PreviewScheduler: ActionScheduler {
    func schedule(after delay: TimeInterval, _ work: @escaping @MainActor @Sendable () async -> Void) {}
}

@MainActor
private final class PreviewTimer: RepeatingTimer {
    func start(interval: TimeInterval, _ handler: @escaping @MainActor () async -> Void) {}
    func stop() {}
}

@MainActor
private final class PreviewTriggers: TriggerSource {
    func start(_ handler: @escaping @MainActor (TriggerEvent) async -> Void) {}
    func stop() {}
}

@MainActor
private final class PreviewLoginItemService: LoginItemService {
    var isEnabled: Bool

    init(isEnabled: Bool) {
        self.isEnabled = isEnabled
    }

    func setEnabled(_ enabled: Bool) throws {
        isEnabled = enabled
    }
}

/// Update controller that can always check (like an idle Sparkle updater) but never does anything.
@MainActor
private final class PreviewUpdateController: UpdateController {
    var automaticallyChecksForUpdates = true
    var automaticallyDownloadsUpdates = false
    let canCheckForUpdates = true
    let lastUpdateCheckDate: Date?
    let pendingUpdateVersion: String? = nil
    var onChange: (@MainActor () -> Void)?

    init(lastCheck: Date?) {
        lastUpdateCheckDate = lastCheck
    }

    func checkForUpdates() {}
}
