import Foundation
import ControlPlaneKit

/// Sample coordinator for snapshots and previews: fake sources and system services, a throwaway
/// config directory and seeded Home / Work / Office contexts with rules and actions.
/// Nothing here touches the real system; actions only reach no-op actuators.
@MainActor
public enum PreviewFixtures {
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
            Rule(type: .wifiSSID, parameter: ["ssid": "HomeNet"], contextID: homeID, confidence: 0.9,
                 description: "Wi-Fi network is HomeNet"),
            Rule(type: .ipAddress, parameter: ["network": "10.20.0.0/16"], contextID: workID, confidence: 0.7,
                 description: "IP address in 10.20.0.0/16"),
            Rule(type: .monitor, parameter: ["name": "DELL U2723QE"], contextID: officeID, confidence: 0.8,
                 description: "Monitor DELL U2723QE connected"),
            Rule(type: .timeOfDay, parameter: ["day": "weekday", "start": "09:00", "end": "18:00"],
                 contextID: workID, confidence: 0.5, description: "Weekdays 09:00–18:00"),
            Rule(type: .power, parameter: ["source": "battery"], contextID: homeID, confidence: 0.4,
                 description: "Running on battery", negate: true),
            Rule(type: .timeOfDay, parameter: ["day": "weekend", "start": "00:00", "end": "00:00"],
                 contextID: homeID, confidence: 0.6, description: "Weekend, all day", enabled: false),
        ]
    }

    public static var actions: [ActionItem] {
        [
            ActionItem(type: .openApplication, parameter: ["bundleID": "com.tinyspeck.slackmacgap"],
                       contextID: workID, when: .arrival, description: "Open Slack"),
            ActionItem(type: .quitApplication, parameter: ["bundleID": "com.tinyspeck.slackmacgap"],
                       contextID: workID, when: .departure, description: "Quit Slack"),
            ActionItem(type: .mute, parameter: ["state": "on"], contextID: officeID, when: .arrival,
                       delay: 2, description: "Mute sound"),
            ActionItem(type: .desktopBackground, parameter: ["path": "/Library/Desktop Pictures/Home.heic"],
                       contextID: homeID, when: .arrival, description: "Home wallpaper"),
            ActionItem(type: .shellScript, parameter: ["command": "~/bin/backup.sh --quiet"], contextID: homeID,
                       when: .both, delay: 90, description: ""),
            ActionItem(type: .wifiPower, parameter: ["state": "off"], contextID: officeID, when: .departure,
                       enabled: false),
        ]
    }

    /// Rule types the sample source pretends to observe, and the sample rules it reports as matching
    /// (so Work › Office has the highest confidence).
    private static let matchingRuleTypes: Set<RuleType> = [.ipAddress, .monitor, .timeOfDay]

    /// A coordinator loaded from a fresh temp directory seeded with the sample configuration.
    /// `settings` overrides the defaults (all sample sources enabled, Office forced active).
    public static func makeCoordinator(settings: Settings? = nil) -> ControlPlaneCoordinator {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ControlPlanePreview-\(UUID().uuidString)", isDirectory: true)
        let store = ConfigStore(directory: directory)
        let source = PreviewEvidenceSource(
            ruleTypes: [.ipAddress, .monitor, .timeOfDay, .power, .runningApplication],
            matchingTypes: matchingRuleTypes
        )
        let wifiSource = PreviewUnauthorizedWiFiSource()
        let contextSource = ContextEvidenceSource()

        var seeded = settings ?? Settings()
        if settings == nil {
            seeded.enabledSources = [source.id, wifiSource.id, contextSource.id]
        }
        try? store.save(Configuration(contexts: contexts, rules: rules, actions: actions, settings: seeded))

        let coordinator = ControlPlaneCoordinator(
            store: store,
            registry: SourceRegistry(sources: [source, wifiSource, contextSource]),
            performer: .standard(actuator: PreviewActuator(), runner: PreviewCommandRunner(),
                                 systemActuator: PreviewActuator()),
            scheduler: PreviewScheduler(),
            timer: PreviewTimer(),
            triggers: PreviewTriggers()
        )
        // Show a sample context as active; the transition's actions go to the no-op scheduler.
        if settings == nil {
            coordinator.forceContext(officeID)
        }
        return coordinator
    }

    /// Login item service that only remembers the flag.
    public static func makeLoginItemService(enabled: Bool = false) -> any LoginItemService {
        PreviewLoginItemService(isEnabled: enabled)
    }
}

/// Evidence source that claims the given rule types and matches the rules whose type is in `matchingTypes`.
@MainActor
private final class PreviewEvidenceSource: EvidenceSource {
    let id: SourceID = "preview"
    let name = "Preview"
    let ruleTypes: [RuleType]
    let status: SourceStatus = .ok
    private let matchingTypes: Set<RuleType>

    init(ruleTypes: [RuleType], matchingTypes: Set<RuleType>) {
        self.ruleTypes = ruleTypes
        self.matchingTypes = matchingTypes
    }

    func matches(_ rule: Rule) -> Bool? {
        matchingTypes.contains(rule.type)
    }

    /// Fixed suggestions so the rule editor has something to offer.
    func suggestions() -> [RuleSuggestion] {
        [
            RuleSuggestion(type: .ipAddress, parameter: ["network": "10.20.0.0/16"],
                           description: "IP address in 10.20.0.0/16"),
            RuleSuggestion(type: .ipAddress, parameter: ["network": "192.168.1.0/24"],
                           description: "IP address in 192.168.1.0/24"),
            RuleSuggestion(type: .monitor, parameter: ["name": "DELL U2723QE"],
                           description: "DELL U2723QE is connected"),
            RuleSuggestion(type: .power, parameter: ["source": "ac"], description: "Running on AC power"),
            RuleSuggestion(type: .runningApplication, parameter: ["bundleID": "com.apple.Safari"],
                           description: "Safari is running"),
            RuleSuggestion(type: .runningApplication, parameter: ["bundleID": "com.tinyspeck.slackmacgap"],
                           description: "Slack is running"),
            RuleSuggestion(type: .runningApplication, parameter: ["bundleID": "us.zoom.xos"],
                           description: "zoom.us is running"),
        ]
    }
}

/// Wi-Fi source without Location permission, so the Rules pane shows its alert.
@MainActor
private final class PreviewUnauthorizedWiFiSource: EvidenceSource {
    let id: SourceID = .wifi
    let name = "Wi-Fi"
    let ruleTypes: [RuleType] = [.wifiSSID, .wifiBSSID]
    let status: SourceStatus = .unauthorized(WiFiSource.unauthorizedReason)

    func matches(_ rule: Rule) -> Bool? { nil }
}

/// Action dependencies that do nothing, so "Test action" in previews never touches the system.
private struct PreviewActuator: SystemActuator, SystemControlActuator {
    func openApplication(bundleID: String) async throws {}
    func openURL(_ url: URL) async throws {}
    func quitApplication(bundleID: String) async throws {}
    func runAppleScript(_ source: String) async throws {}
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
