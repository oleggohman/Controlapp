import Foundation
import Observation

/// One option of a choice parameter (e.g. day "weekday" → "Weekdays").
public struct RuleFieldChoice: Hashable, Sendable {
    public var value: String
    public var title: String

    public init(_ value: String, _ title: String) {
        self.value = value
        self.title = title
    }
}

/// How the editor presents a rule parameter.
public enum RuleFieldKind: Hashable, Sendable {
    case text(placeholder: String)
    case choice([RuleFieldChoice])
    /// A context picker; the value is the context's UUID string.
    case context
}

/// One editable parameter of a rule type.
public struct RuleField: Identifiable, Hashable, Sendable {
    public var key: String
    public var label: String
    public var kind: RuleFieldKind
    /// Optional fields may stay empty (they are dropped on save).
    public var isRequired: Bool

    public var id: String { key }

    public init(_ key: String, _ label: String, _ kind: RuleFieldKind, isRequired: Bool = true) {
        self.key = key
        self.label = label
        self.kind = kind
        self.isRequired = isRequired
    }
}

/// Display name and parameter fields of a built-in rule type. Parameter keys match the evidence sources.
public struct RuleTypeInfo: Identifiable, Hashable, Sendable {
    public var type: RuleType
    public var title: String
    public var fields: [RuleField]
    /// Parameters a new rule of this type starts with.
    public var defaultParameter: [String: String]

    public var id: String { type.rawValue }

    /// Values of `TimeOfDaySource.dayValues`, week starting on Monday.
    public static let dayChoices: [RuleFieldChoice] = [
        RuleFieldChoice("any", "Every day"), RuleFieldChoice("weekday", "Weekdays"),
        RuleFieldChoice("weekend", "Weekends"),
    ] + ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        .map { RuleFieldChoice($0, $0.capitalized) }

    public static let powerChoices: [RuleFieldChoice] = [
        RuleFieldChoice(PowerSourceState.ac.rawValue, "AC power"),
        RuleFieldChoice(PowerSourceState.battery.rawValue, "Battery"),
    ]

    /// Built-in types in the order the editor lists them.
    public static let catalog: [RuleTypeInfo] = [
        RuleTypeInfo(type: .wifiSSID, title: "Wi-Fi network",
                     fields: [RuleField("ssid", "Network name (SSID)", .text(placeholder: "HomeNet"))]),
        RuleTypeInfo(type: .wifiBSSID, title: "Wi-Fi access point",
                     fields: [RuleField("bssid", "Access point (BSSID)", .text(placeholder: "aa:bb:cc:dd:ee:ff"))]),
        RuleTypeInfo(type: .ipAddress, title: "IP address",
                     fields: [RuleField("network", "Network (CIDR) or address",
                                        .text(placeholder: "192.168.1.0/24"))]),
        RuleTypeInfo(type: .timeOfDay, title: "Time of day",
                     fields: [
                         RuleField("day", "Day", .choice(dayChoices)),
                         RuleField("start", "From (HH:mm)", .text(placeholder: "09:00")),
                         RuleField("end", "Until (HH:mm)", .text(placeholder: "18:00")),
                     ],
                     defaultParameter: ["day": "any", "start": "09:00", "end": "18:00"]),
        RuleTypeInfo(type: .runningApplication, title: "Running application",
                     fields: [RuleField("bundleID", "Bundle identifier", .text(placeholder: "com.apple.Safari"))]),
        RuleTypeInfo(type: .activeApplication, title: "Active application",
                     fields: [RuleField("bundleID", "Bundle identifier", .text(placeholder: "com.apple.Safari"))]),
        RuleTypeInfo(type: .power, title: "Power source",
                     fields: [RuleField("source", "Power source", .choice(powerChoices))],
                     defaultParameter: ["source": PowerSourceState.ac.rawValue]),
        RuleTypeInfo(type: .monitor, title: "Monitor",
                     fields: [
                         RuleField("name", "Display name", .text(placeholder: "DELL U2723QE"), isRequired: false),
                         RuleField("id", "Display ID (vendor:model:serial)", .text(placeholder: "4268:16620:0"),
                                   isRequired: false),
                     ]),
        RuleTypeInfo(type: .mountedVolume, title: "Mounted volume",
                     fields: [RuleField("name", "Volume name", .text(placeholder: "Backup"))]),
        RuleTypeInfo(type: .usbDevice, title: "USB device",
                     fields: [
                         RuleField("vendorID", "Vendor ID", .text(placeholder: "0x05ac")),
                         RuleField("productID", "Product ID (optional)", .text(placeholder: "0x024f"),
                                   isRequired: false),
                     ]),
        RuleTypeInfo(type: .audioOutput, title: "Audio output",
                     fields: [RuleField("name", "Output device", .text(placeholder: "MacBook Pro Speakers"))]),
        RuleTypeInfo(type: .hostAvailability, title: "Host availability",
                     fields: [RuleField("host", "Host name or address", .text(placeholder: "nas.local"))]),
        RuleTypeInfo(type: .shellScript, title: "Shell script",
                     fields: [RuleField("command", "Command (exit 0 = match)",
                                        .text(placeholder: "test -e /Volumes/Work"))]),
        RuleTypeInfo(type: .contextActive, title: "Context is active",
                     fields: [RuleField("context", "Context", .context)]),
        RuleTypeInfo(type: .microphoneInUse, title: "Microphone in use",
                     fields: [RuleField("bundleIDs", "Applications (bundle IDs, comma-separated)",
                                        .text(placeholder: "us.zoom.xos, com.tinyspeck.slackmacgap, com.microsoft.teams2"))]),
    ]

    public init(type: RuleType, title: String, fields: [RuleField], defaultParameter: [String: String] = [:]) {
        self.type = type
        self.title = title
        self.fields = fields
        self.defaultParameter = defaultParameter
    }

    public static func info(for type: RuleType) -> RuleTypeInfo? {
        catalog.first { $0.type == type }
    }
}

/// A problem with one field of a draft; `field` is a parameter key or `contextField`.
public struct RuleValidationIssue: Hashable, Sendable {
    /// Field name used for problems with the rule's target context.
    public static let contextField = "__context"

    public var field: String
    public var message: String

    public init(field: String, message: String) {
        self.field = field
        self.message = message
    }
}

/// Live state of a rule shown as a status dot (after `negate`).
public enum RuleMatchState: Hashable, Sendable {
    case matching
    case notMatching
    /// The source has no data, is disabled or unauthorized, or the parameters cannot be evaluated.
    case unknown
    /// The rule itself is disabled.
    case disabled
}

/// Why the rules of a type are currently ignored.
public enum RuleSourceAlert: Hashable, Sendable {
    case unauthorized(source: String, reason: String)
    case disabled(source: String)
    /// No registered source evaluates the type.
    case unavailable

    public var title: String {
        switch self {
        case .unauthorized(let source, _): "\(source) needs permission"
        case .disabled(let source): "\(source) is turned off"
        case .unavailable: "No evidence source for this rule type"
        }
    }

    public var message: String {
        switch self {
        case .unauthorized(_, let reason): reason
        case .disabled: "Rules of this kind are ignored until the source is enabled in Evidence Sources."
        case .unavailable: "Rules of this kind are ignored on this Mac."
        }
    }
}

/// One line of the rules table.
public struct RuleRow: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var typeTitle: String
    /// The rule's description, or a summary of its parameters when empty.
    public var description: String
    public var contextName: String
    public var contextColor: CAColorToken?
    public var confidence: Double
    public var confidenceText: String
    public var negate: Bool
    public var enabled: Bool
    public var matchState: RuleMatchState
    public var alert: RuleSourceAlert?
}

/// Editable copy of a rule for the add/edit sheet. `id == nil` means a new rule.
public struct RuleDraft: Hashable, Sendable {
    public var id: UUID?
    public var type: RuleType
    public var parameter: [String: String]
    public var contextID: UUID?
    public var confidence: Double
    public var description: String
    public var negate: Bool
    public var enabled: Bool

    public init(
        id: UUID? = nil,
        type: RuleType,
        parameter: [String: String]? = nil,
        contextID: UUID?,
        confidence: Double = Rule.defaultConfidence,
        description: String = "",
        negate: Bool = false,
        enabled: Bool = true
    ) {
        self.id = id
        self.type = type
        self.parameter = parameter ?? RuleTypeInfo.info(for: type)?.defaultParameter ?? [:]
        self.contextID = contextID
        self.confidence = confidence
        self.description = description
        self.negate = negate
        self.enabled = enabled
    }

    public var isNew: Bool { id == nil }

    /// Switches to `type` and resets the parameters to its defaults (keys differ between types).
    public mutating func changeType(to type: RuleType) {
        guard type != self.type else { return }
        self.type = type
        parameter = RuleTypeInfo.info(for: type)?.defaultParameter ?? [:]
    }
}

/// Backs the Rules pane: table rows with live match state, per-type validation, suggestions from the
/// evidence sources, source alerts and saving drafts through the coordinator.
@MainActor
@Observable
public final class RuleEditorModel {
    /// The selected rule; nil once that rule no longer exists (e.g. it was removed with its context).
    public var selectedID: UUID? {
        get { storedSelectedID.flatMap { id in coordinator.rules.contains { $0.id == id } ? id : nil } }
        set { storedSelectedID = newValue }
    }
    private var storedSelectedID: UUID?
    /// Why the last save failed; nil after a success.
    public var errorMessage: String?

    @ObservationIgnored public let coordinator: ControlAppCoordinator

    public init(coordinator: ControlAppCoordinator) {
        self.coordinator = coordinator
    }

    private var tree: ContextTree { coordinator.tree }
    private var registry: SourceRegistry { coordinator.registry }

    // MARK: Table

    public var rows: [RuleRow] {
        // Read observed state so the table refreshes after each tick.
        _ = coordinator.confidences
        let enabledSources = coordinator.settings.enabledSources
        return coordinator.rules.map { rule in
            let context = tree.context(rule.contextID)
            return RuleRow(
                id: rule.id,
                typeTitle: RuleTypeInfo.info(for: rule.type)?.title ?? rule.type.rawValue,
                description: rule.description.isEmpty
                    ? summary(type: rule.type, parameter: Self.editorParameter(for: rule)) : rule.description,
                contextName: context?.name ?? "Unknown context",
                contextColor: context?.iconColor,
                confidence: rule.confidence,
                confidenceText: ContextOutlineModel.percentText(rule.confidence),
                negate: rule.negate,
                enabled: rule.enabled,
                matchState: matchState(rule, enabledSources: enabledSources),
                alert: sourceAlert(for: rule.type)
            )
        }
    }

    /// Distinct source alerts of the configured rules, in rule order.
    public var alerts: [RuleSourceAlert] {
        var result: [RuleSourceAlert] = []
        for rule in coordinator.rules {
            if let alert = sourceAlert(for: rule.type), !result.contains(alert) {
                result.append(alert)
            }
        }
        return result
    }

    private func matchState(_ rule: Rule, enabledSources: Set<SourceID>) -> RuleMatchState {
        guard rule.enabled else { return .disabled }
        guard let matched = registry.match(rule, enabledSources: enabledSources) else { return .unknown }
        return matched != rule.negate ? .matching : .notMatching
    }

    /// Alert when rules of `type` are ignored because their source is unauthorized, disabled or missing.
    public func sourceAlert(for type: RuleType) -> RuleSourceAlert? {
        guard let source = registry.source(for: type) else { return .unavailable }
        if case .unauthorized(let reason) = source.status {
            return .unauthorized(source: source.name, reason: reason)
        }
        if !coordinator.settings.enabledSources.contains(source.id) {
            return .disabled(source: source.name)
        }
        return nil
    }

    // MARK: Editor

    public var contextOptions: [ContextOption] {
        ContextOption.options(for: tree)
    }

    /// Draft for a new rule on `contextID`, or on the first context when that is nil or unknown.
    public func newDraft(contextID: UUID?, type: RuleType = .wifiSSID) -> RuleDraft {
        let target = contextID.flatMap { tree.contains($0) ? $0 : nil } ?? contextOptions.first?.id
        return RuleDraft(type: type, contextID: target)
    }

    public func draft(for ruleID: UUID) -> RuleDraft? {
        guard let rule = coordinator.rules.first(where: { $0.id == ruleID }) else { return nil }
        return RuleDraft(id: rule.id, type: rule.type, parameter: Self.editorParameter(for: rule),
                         contextID: rule.contextID, confidence: rule.confidence, description: rule.description,
                         negate: rule.negate, enabled: rule.enabled)
    }

    /// Suggestions of the source evaluating `type`, limited to that type.
    public func suggestions(for type: RuleType) -> [RuleSuggestion] {
        registry.source(for: type)?.suggestions().filter { $0.type == type } ?? []
    }

    /// Copies the suggestion's type, parameters and description into `draft`.
    ///
    /// A `microphoneInUse` suggestion applied to a `microphoneInUse` draft instead merges its bundle IDs into the
    /// draft's list (deduplicated, order kept) and sets the description only when it is empty. Known trade-off: a
    /// description taken from an earlier suggestion may no longer name every app of the merged list.
    public func apply(_ suggestion: RuleSuggestion, to draft: inout RuleDraft) {
        if suggestion.type == .microphoneInUse, draft.type == .microphoneInUse {
            let combined = [draft.parameter["bundleIDs"], suggestion.parameter["bundleIDs"]].compactMap { $0 }
            draft.parameter["bundleIDs"] = MicrophoneRule.bundleIDs(from: combined.joined(separator: ","))
                .joined(separator: ", ")
            if Self.trimmed(draft.description).isEmpty {
                draft.description = suggestion.description
            }
            return
        }
        draft.type = suggestion.type
        draft.parameter = suggestion.parameter
        draft.description = suggestion.description
    }

    /// Whether the suggestion is already reflected in `draft`: for `microphoneInUse` every suggested bundle ID is
    /// in the draft's list (case-insensitive); for other types the parameters are equal.
    public func isSelected(_ suggestion: RuleSuggestion, in draft: RuleDraft) -> Bool {
        guard suggestion.type == draft.type else { return false }
        guard suggestion.type == .microphoneInUse else { return suggestion.parameter == draft.parameter }
        let suggested = MicrophoneRule.bundleIDs(from: suggestion.parameter["bundleIDs"]).map { $0.lowercased() }
        let present = Set(MicrophoneRule.bundleIDs(from: draft.parameter["bundleIDs"]).map { $0.lowercased() })
        return !suggested.isEmpty && suggested.allSatisfy(present.contains)
    }

    /// Scans for nearby Wi-Fi networks so `suggestions(for:)` can offer them.
    public func scanNearbyNetworks() async {
        await coordinator.scanNearbyNetworks()
    }

    // MARK: Validation

    public func validationIssues(for draft: RuleDraft) -> [RuleValidationIssue] {
        var issues: [RuleValidationIssue] = []
        if let contextID = draft.contextID {
            if !tree.contains(contextID) {
                issues.append(RuleValidationIssue(field: RuleValidationIssue.contextField,
                                                  message: "The context no longer exists."))
            }
        } else {
            issues.append(RuleValidationIssue(field: RuleValidationIssue.contextField,
                                              message: "Choose the context this rule points to."))
        }
        issues += parameterIssues(for: draft)
        return issues
    }

    /// Message of the first issue for `field`, if any.
    public func issue(for field: String, in draft: RuleDraft) -> String? {
        validationIssues(for: draft).first { $0.field == field }?.message
    }

    public func isValid(_ draft: RuleDraft) -> Bool {
        validationIssues(for: draft).isEmpty
    }

    private func parameterIssues(for draft: RuleDraft) -> [RuleValidationIssue] {
        let value = { (key: String) in Self.trimmed(draft.parameter[key]) }
        var issues: [RuleValidationIssue] = []
        func fail(_ key: String, _ message: String) {
            issues.append(RuleValidationIssue(field: key, message: message))
        }
        func requireText(_ key: String, _ message: String) {
            if value(key).isEmpty { fail(key, message) }
        }

        switch draft.type {
        case .timeOfDay:
            if !TimeOfDaySource.dayValues.contains(value("day").lowercased()) { fail("day", "Choose a day.") }
            for key in ["start", "end"] where TimeOfDaySource.minutes(value(key)) == nil {
                fail(key, "Enter a time as HH:mm, e.g. 09:00.")
            }
        case .wifiSSID:
            requireText("ssid", "Enter the network name.")
        case .wifiBSSID:
            if WiFiSource.normalizedBSSID(value("bssid")) == nil {
                fail("bssid", "Enter six hex octets, e.g. aa:bb:cc:dd:ee:ff.")
            }
        case .ipAddress:
            if IPNetwork(value("network")) == nil {
                fail("network", "Enter a network such as 192.168.1.0/24 or a single address.")
            }
        case .runningApplication, .activeApplication:
            requireText("bundleID", "Enter a bundle identifier, e.g. com.apple.Safari.")
        case .power:
            if PowerSourceState(rawValue: value("source").lowercased()) == nil { fail("source", "Choose a power source.") }
        case .monitor:
            if value("name").isEmpty, value("id").isEmpty { fail("name", "Enter a display name or ID.") }
        case .mountedVolume:
            requireText("name", "Enter the volume name.")
        case .usbDevice:
            if USBSource.parseID(value("vendorID")) == nil {
                fail("vendorID", "Enter a vendor ID as hex (0x05ac) or decimal.")
            }
            if !value("productID").isEmpty, USBSource.parseID(value("productID")) == nil {
                fail("productID", "Enter a product ID as hex (0x024f) or decimal, or leave it empty.")
            }
        case .audioOutput:
            requireText("name", "Enter the output device name.")
        case .shellScript:
            requireText("command", "Enter a command.")
        case .hostAvailability:
            requireText("host", "Enter a host name or address.")
        case .microphoneInUse:
            if MicrophoneRule.bundleIDs(from: draft.parameter["bundleIDs"]).isEmpty {
                fail("bundleIDs", "Enter at least one bundle identifier, e.g. us.zoom.xos.")
            }
        case .contextActive:
            let referenced = UUID(uuidString: value("context"))
            if let referenced, referenced == draft.contextID {
                fail("context", "A context cannot depend on itself.")
            } else if referenced.map(tree.contains) != true {
                fail("context", "Choose another context.")
            }
        default:
            break // Unknown types keep their parameters as they are.
        }
        return issues
    }

    // MARK: Draft conversion

    // TODO(task 7a): the editor edits one row per object. Until then a draft holds a single parameter set —
    // the rule's first object, or for `microphoneInUse` every bundle ID as one `bundleIDs` field — and is
    // converted at this boundary; further objects of other types are not shown and are dropped on save.

    /// The rule's objects as the editor's single parameter set.
    static func editorParameter(for rule: Rule) -> [String: String] {
        guard rule.type == .microphoneInUse else { return rule.objects.first ?? [:] }
        return [MicrophoneRule.legacyBundleIDsKey: MicrophoneRule.bundleIDs(of: rule).joined(separator: ", ")]
    }

    /// The editor's parameter set as rule objects: one per bundle ID for `microphoneInUse`, otherwise one.
    static func objects(fromEditor parameter: [String: String], type: RuleType) -> [[String: String]] {
        guard type == .microphoneInUse else { return [parameter] }
        return MicrophoneRule.bundleIDs(from: parameter[MicrophoneRule.legacyBundleIDsKey])
            .map { [MicrophoneRule.bundleIDKey: $0] }
    }

    // MARK: Save / remove

    /// Adds or updates the rule (trimmed parameters, empty optional ones dropped, empty description
    /// replaced by a summary). A new rule becomes the selection. Returns false when the draft is invalid
    /// or the coordinator rejects it (`errorMessage` explains why).
    @discardableResult
    public func save(_ draft: RuleDraft) -> Bool {
        guard isValid(draft), let contextID = draft.contextID else { return false }
        var parameter: [String: String] = [:]
        for (key, text) in draft.parameter {
            let trimmed = Self.trimmed(text)
            if !trimmed.isEmpty { parameter[key] = trimmed }
        }
        var description = Self.trimmed(draft.description)
        if description.isEmpty {
            description = summary(type: draft.type, parameter: parameter)
        }
        let rule = Rule(id: draft.id ?? UUID(), type: draft.type,
                        objects: Self.objects(fromEditor: parameter, type: draft.type), contextID: contextID,
                        confidence: draft.confidence, description: description, negate: draft.negate,
                        enabled: draft.enabled)
        do {
            if draft.isNew {
                try coordinator.addRule(rule)
                selectedID = rule.id
            } else {
                try coordinator.updateRule(rule)
            }
            errorMessage = nil
            return true
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
    }

    public func remove(_ ruleID: UUID) {
        coordinator.removeRule(ruleID)
        if selectedID == ruleID {
            selectedID = nil
        }
    }

    public func setEnabled(_ enabled: Bool, for ruleID: UUID) {
        modify(ruleID) { $0.enabled = enabled }
    }

    public func setNegate(_ negate: Bool, for ruleID: UUID) {
        modify(ruleID) { $0.negate = negate }
    }

    private func modify(_ ruleID: UUID, _ change: (inout Rule) -> Void) {
        guard var rule = coordinator.rules.first(where: { $0.id == ruleID }) else { return }
        change(&rule)
        do {
            try coordinator.updateRule(rule)
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    // MARK: Text

    /// Human-readable rule text built from the parameters, e.g. "Wi-Fi network is HomeNet".
    public func summary(type: RuleType, parameter: [String: String]) -> String {
        let value = { (key: String) in Self.trimmed(parameter[key]) }
        switch type {
        case .timeOfDay:
            let day = RuleTypeInfo.dayChoices.first { $0.value == value("day").lowercased() }?.title ?? value("day")
            return "\(day), \(value("start"))–\(value("end"))"
        case .wifiSSID: return "Wi-Fi network is \(value("ssid"))"
        case .wifiBSSID: return "Wi-Fi access point is \(value("bssid"))"
        case .ipAddress: return "IP address in \(value("network"))"
        case .runningApplication: return "\(value("bundleID")) is running"
        case .activeApplication: return "\(value("bundleID")) is the active application"
        case .power:
            return value("source").lowercased() == PowerSourceState.battery.rawValue
                ? "Running on battery" : "Running on AC power"
        case .monitor: return "Monitor \(value("name").isEmpty ? value("id") : value("name")) is connected"
        case .mountedVolume: return "Volume \(value("name")) is mounted"
        case .usbDevice:
            let product = value("productID").isEmpty ? "" : ":\(value("productID"))"
            return "USB device \(value("vendorID"))\(product) is connected"
        case .audioOutput: return "Audio output is \(value("name"))"
        case .shellScript: return "Script succeeds: \(value("command"))"
        case .hostAvailability: return "Host \(value("host")) is reachable"
        case .microphoneInUse:
            return "Microphone in use by " + MicrophoneRule.bundleIDs(from: parameter["bundleIDs"]).joined(separator: ", ")
        case .contextActive:
            let name = UUID(uuidString: value("context")).flatMap { tree.context($0)?.name } ?? "?"
            return "Context \(name) is active"
        default:
            let pairs = parameter.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
            return ([type.rawValue] + pairs).joined(separator: " ")
        }
    }

    private static func trimmed(_ text: String?) -> String {
        text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func message(for error: any Error) -> String {
        switch error as? CoordinatorError {
        case .unknownContext: "The context no longer exists."
        case .unknownRule: "The rule no longer exists."
        case .unknownAction, nil: error.localizedDescription
        }
    }
}
