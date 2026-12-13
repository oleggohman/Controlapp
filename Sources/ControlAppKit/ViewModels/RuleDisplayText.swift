import Foundation

/// User-facing text of rules, shared by the rules table, the rule editor and the coordinator's event log so
/// every surface names a rule the same way. Apps are named through the catalog (installed app, workspace
/// lookup, stored `name`, else "Unknown application"), never by bundle ID.
@MainActor
public struct RuleDisplayText {
    public let applications: ApplicationCatalog
    public let tree: ContextTree

    public init(applications: ApplicationCatalog, tree: ContextTree) {
        self.applications = applications
        self.tree = tree
    }

    /// The display name of an app row: installed app, workspace lookup, stored `name`, else
    /// "Unknown application".
    public func displayName(of object: [String: String]) -> String {
        applications.displayName(bundleID: Self.trimmed(object[MicrophoneRule.bundleIDKey]),
                                  storedName: object[MicrophoneRule.nameKey])
    }

    /// Human-readable rule text from its objects. One object reads as a sentence ("Wi-Fi network is Home",
    /// "Slack is running"); several as a list ("Wi-Fi: Home, Home-5G"; apps without a prefix, the first two by
    /// name and the rest counted: "Zoom, Slack +1" — the table shows the type title underneath).
    /// Blank rows are skipped; apps always appear by name.
    public func summary(type: RuleType, objects: [[String: String]]) -> String {
        let objects = objects.filter { !Self.isBlank($0) }
        if objects.count == 1 { return sentence(type: type, object: objects[0]) }
        let items = objects.map { rowSummary(type: type, object: $0) }
        let isApplication = RuleTypeInfo.info(for: type)?.isApplication == true
        if isApplication {
            let listed = items.prefix(Self.listedApplications).joined(separator: ", ")
            return items.count > Self.listedApplications ? listed + " +\(items.count - Self.listedApplications)" : listed
        }
        return "\(Self.listTitle(for: type)): " + items.joined(separator: type == .timeOfDay ? "; " : ", ")
    }

    /// Apps named in a list summary before the rest is counted ("Zoom, Slack +1").
    private static let listedApplications = 2

    /// Short text of one row, e.g. "Home", "Weekdays, 09:00–18:00", or an app's display name.
    public func rowSummary(type: RuleType, object: [String: String]) -> String {
        let value = { (key: String) in Self.trimmed(object[key]) }
        switch type {
        case .timeOfDay:
            return "\(Self.dayTitle(value("day"))), \(value("start"))–\(value("end"))"
        case .wifiSSID: return value("ssid")
        case .wifiBSSID: return value("bssid")
        case .ipAddress: return value("network")
        case .runningApplication, .activeApplication, .microphoneInUse: return displayName(of: object)
        case .power:
            return value("source").lowercased() == PowerSourceState.battery.rawValue ? "Battery" : "AC power"
        case .monitor: return value("name").isEmpty ? value("id") : value("name")
        case .mountedVolume, .audioOutput: return value("name")
        case .usbDevice:
            return value("productID").isEmpty ? value("vendorID") : "\(value("vendorID")):\(value("productID"))"
        case .shellScript: return value("command")
        case .hostAvailability: return value("host")
        case .contextActive:
            return UUID(uuidString: value("context")).flatMap { tree.context($0)?.name } ?? "?"
        default:
            return object.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
        }
    }

    /// One row as a sentence, e.g. "Wi-Fi network is HomeNet".
    public func sentence(type: RuleType, object: [String: String]) -> String {
        let row = rowSummary(type: type, object: object)
        switch type {
        case .timeOfDay: return row
        case .wifiSSID: return "Wi-Fi network is \(row)"
        case .wifiBSSID: return "Wi-Fi access point is \(row)"
        case .ipAddress: return "IP address in \(row)"
        case .runningApplication: return "\(row) is running"
        case .activeApplication: return "\(row) is the active application"
        case .power:
            return object["source"]?.lowercased() == PowerSourceState.battery.rawValue
                ? "Running on battery" : "Running on AC power"
        case .monitor: return "Monitor \(row) is connected"
        case .mountedVolume: return "Volume \(row) is mounted"
        case .usbDevice: return "USB device \(row) is connected"
        case .audioOutput: return "Audio output is \(row)"
        case .shellScript: return "Script succeeds: \(row)"
        case .hostAvailability: return "Host \(row) is reachable"
        case .microphoneInUse: return "Microphone in use by \(row)"
        case .contextActive: return "Context \(row) is active"
        default: return [type.rawValue, row].filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    /// Prefix of a list summary of several rows (app types have none).
    private static func listTitle(for type: RuleType) -> String {
        switch type {
        case .timeOfDay: "Time"
        case .wifiSSID: "Wi-Fi"
        case .wifiBSSID: "Wi-Fi access points"
        case .ipAddress: "IP address"
        case .power: "Power"
        case .monitor: "Monitors"
        case .mountedVolume: "Volumes"
        case .usbDevice: "USB devices"
        case .audioOutput: "Audio output"
        case .shellScript: "Scripts"
        case .hostAvailability: "Hosts"
        case .contextActive: "Active contexts"
        default: type.rawValue
        }
    }

    /// The rule's own description, or nil when it is empty or a summary generated by 1.0.0 (which saved the
    /// summary as the description and named apps by bundle ID) — those are replaced by the current summary.
    /// App rules also drop a 1.0.0 summary that went stale (see `LegacyApplicationSummary`).
    public func storedDescription(of rule: Rule) -> String? {
        let text = Self.trimmed(rule.description)
        guard !text.isEmpty, text != legacySummary(of: rule) else { return nil }
        if RuleTypeInfo.info(for: rule.type)?.isApplication == true, LegacyApplicationSummary.isRuleSummary(text) {
            return nil
        }
        return text
    }

    /// The summary 1.0.0 generated for the rule: its first object as a sentence, apps by bundle ID (all IDs for
    /// `microphoneInUse`).
    private func legacySummary(of rule: Rule) -> String {
        let first = rule.objects.first ?? [:]
        let bundleID = Self.trimmed(first[MicrophoneRule.bundleIDKey])
        switch rule.type {
        case .runningApplication: return "\(bundleID) is running"
        case .activeApplication: return "\(bundleID) is the active application"
        case .microphoneInUse:
            return "Microphone in use by " + MicrophoneRule.bundleIDs(of: rule).joined(separator: ", ")
        default: return sentence(type: rule.type, object: first)
        }
    }

    /// The title of a time-of-day `day` value ("weekdays" → "Weekdays"); unknown values as they are.
    nonisolated static func dayTitle(_ day: String) -> String {
        RuleTypeInfo.dayChoices.first { $0.value == day.lowercased() }?.title ?? day
    }

    /// Whether every value of the row is blank.
    nonisolated static func isBlank(_ row: [String: String]) -> Bool {
        row.values.allSatisfy { trimmed($0).isEmpty }
    }

    /// The text without leading and trailing whitespace; "" for nil.
    nonisolated static func trimmed(_ text: String?) -> String {
        text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
