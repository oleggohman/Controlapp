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
    /// An application picker; the row stores `bundleID` plus the display `name`. Never shown as a bundle ID.
    case application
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

/// Display name and per-row fields of a built-in rule type. A rule holds one row (object) per network, app,
/// time range, …; field keys match the evidence sources.
public struct RuleTypeInfo: Identifiable, Hashable, Sendable {
    public var type: RuleType
    public var title: String
    /// Fields of one row.
    public var fields: [RuleField]
    /// The object a new row of this type starts with.
    public var defaultObject: [String: String]

    public var id: String { type.rawValue }

    /// Whether a rule of this type may hold several rows. Power has one: AC or battery would always match.
    public var allowsMultipleRows: Bool { type != .power }

    /// Whether rows of this type are applications (`bundleID` + `name`).
    public var isApplication: Bool { fields.contains { $0.kind == .application } }

    /// Title of the editor's button that appends a row, e.g. "Add network", "Add time range".
    public var addRowTitle: String {
        if isApplication { return "Add application" }
        switch type {
        case .wifiSSID: return "Add network"
        case .wifiBSSID: return "Add access point"
        case .ipAddress: return "Add network"
        case .timeOfDay: return "Add time range"
        case .power: return "Add power source"
        case .monitor: return "Add monitor"
        case .mountedVolume: return "Add volume"
        case .usbDevice: return "Add device"
        case .audioOutput: return "Add output"
        case .hostAvailability: return "Add host"
        case .shellScript: return "Add command"
        case .contextActive: return "Add context"
        default: return "Add entry"
        }
    }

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
                     defaultObject: ["day": "any", "start": "09:00", "end": "18:00"]),
        RuleTypeInfo(type: .runningApplication, title: "Running application",
                     fields: [RuleField("bundleID", "Application", .application)]),
        RuleTypeInfo(type: .activeApplication, title: "Active application",
                     fields: [RuleField("bundleID", "Application", .application)]),
        RuleTypeInfo(type: .power, title: "Power source",
                     fields: [RuleField("source", "Power source", .choice(powerChoices))],
                     defaultObject: ["source": PowerSourceState.ac.rawValue]),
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
                     fields: [RuleField("bundleID", "Application", .application)]),
    ]

    public init(type: RuleType, title: String, fields: [RuleField], defaultObject: [String: String] = [:]) {
        self.type = type
        self.title = title
        self.fields = fields
        self.defaultObject = defaultObject
    }

    public static func info(for type: RuleType) -> RuleTypeInfo? {
        catalog.first { $0.type == type }
    }

    /// SF Symbol shown on the rule card's icon tile.
    public var systemImage: String {
        switch type {
        case .wifiSSID: "wifi"
        case .wifiBSSID: "wifi.router"
        case .ipAddress: "network"
        case .timeOfDay: "clock"
        case .runningApplication: "app.badge"
        case .activeApplication: "macwindow"
        case .power: "powerplug"
        case .monitor: "display"
        case .mountedVolume: "externaldrive"
        case .usbDevice: "cable.connector"
        case .audioOutput: "speaker.wave.2"
        case .hostAvailability: "server.rack"
        case .shellScript: "terminal"
        case .contextActive: "square.stack.3d.up"
        case .microphoneInUse: "mic"
        default: Self.fallbackSystemImage
        }
    }

    /// SF Symbol for rule types the app does not know (e.g. from a newer config).
    public static let fallbackSystemImage = "questionmark.square.dashed"
}

/// A problem with a draft: a field of one row (`field` = row key, `row` = index), or the whole draft
/// (`contextField`, `rowsField`; `row` = nil).
public struct RuleValidationIssue: Hashable, Sendable {
    /// Field name used for problems with the rule's target context.
    public static let contextField = "__context"
    /// Field name used for problems with the list of rows (none, or too many for the type).
    public static let rowsField = "__rows"

    public var field: String
    public var row: Int?
    public var message: String

    public init(field: String, row: Int? = nil, message: String) {
        self.field = field
        self.row = row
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
    /// The rule's description, or a summary of its objects when empty (e.g. "Wi-Fi: Home, Home-5G").
    public var description: String
    /// The description the user wrote; nil when there is none or it is only the generated summary.
    public var userDescription: String?
    public var contextName: String
    public var contextColor: CAColorToken?
    public var confidence: Double
    public var confidenceText: String
    public var negate: Bool
    public var enabled: Bool
    public var matchState: RuleMatchState
    public var alert: RuleSourceAlert?
    /// One display label per non-blank object, in order ("HomeNet", "Weekdays 09:00–12:00"; apps by name).
    public var chips: [String]
    /// SF Symbol of the rule type (`RuleTypeInfo.fallbackSystemImage` for unknown types).
    public var systemImage: String

    /// VoiceOver label of the card's enable switch, e.g. "Desk monitor enabled".
    public var enabledSwitchLabel: String {
        "\(title) enabled"
    }

    /// Type title, marked when negated ("Power source · negated").
    public var secondaryText: String {
        negate ? "\(typeTitle) · negated" : typeTitle
    }

    /// Target context and confidence, e.g. "→ Home · 90%".
    public var targetText: String {
        "→ \(contextName) · \(confidenceText)"
    }

    /// Card title: the description the user wrote, else the type title (`secondaryText`).
    public var title: String {
        userDescription ?? secondaryText
    }

    /// Line under the card title: the target, preceded by the type title when the title is the user's
    /// description ("Wi-Fi network → Home · 90%").
    public var subtitleText: String {
        userDescription == nil ? targetText : "\(secondaryText) \(targetText)"
    }

    /// One VoiceOver label for the whole card, e.g. "Wi-Fi network, HomeNet, points to Home, confidence 90%, Matching";
    /// the user's description comes first when there is one.
    public var accessibilityLabel: String {
        ([userDescription, secondaryText].compactMap { $0 } + chips
            + ["points to \(contextName)", "confidence \(confidenceText)", statusBadge])
            .joined(separator: ", ")
    }

    /// Text of the card's status pill.
    public var statusBadge: String {
        switch matchState {
        case .matching: "Matching"
        case .notMatching: "Idle"
        case .unknown: "Unknown"
        case .disabled: "Off"
        }
    }
}

/// Editable copy of a rule for the add/edit sheet: one row per rule object. `id == nil` means a new rule.
public struct RuleDraft: Hashable, Sendable {
    public var id: UUID?
    /// Changing the type gives every row a new ID (the rows are replaced, see `changeType(to:)`).
    public var type: RuleType {
        didSet {
            guard type != oldValue else { return }
            rowIDs = rows.map { _ in UUID() }
        }
    }
    /// One dictionary per rule object, in row order. Any change clears a description taken from a suggestion.
    public var rows: [[String: String]] {
        didSet {
            rowIDs = Self.rowIDs(rowIDs, matching: rows.count)
            guard rows != oldValue, descriptionFromSuggestion else { return }
            description = ""
        }
    }
    /// A stable identity per row (draft-only), so the editor keeps each row's views (and keyboard focus) with
    /// that row when another one is removed. Always one ID per row: edits keep the IDs, removing a row removes
    /// its ID, new rows get new IDs.
    public private(set) var rowIDs: [UUID]
    public var contextID: UUID?
    public var confidence: Double
    /// Typing a description makes it the user's own (`descriptionFromSuggestion` becomes false).
    public var description: String {
        didSet {
            guard description != oldValue else { return }
            descriptionFromSuggestion = false
        }
    }
    public var negate: Bool
    public var enabled: Bool
    /// Whether `description` was filled in by a suggestion (draft-only). Only such a description is cleared when
    /// the rows change; one the user typed is never touched.
    public internal(set) var descriptionFromSuggestion = false

    public init(
        id: UUID? = nil,
        type: RuleType,
        rows: [[String: String]]? = nil,
        contextID: UUID?,
        confidence: Double = Rule.defaultConfidence,
        description: String = "",
        negate: Bool = false,
        enabled: Bool = true
    ) {
        self.id = id
        self.type = type
        self.rows = rows ?? [Self.defaultObject(for: type)]
        rowIDs = self.rows.map { _ in UUID() }
        self.contextID = contextID
        self.confidence = confidence
        self.description = description
        self.negate = negate
        self.enabled = enabled
    }

    public var isNew: Bool { id == nil }

    /// VoiceOver label of the editor's confidence ring, e.g. "Confidence 90 percent".
    public var confidenceAccessibilityLabel: String {
        "Confidence \(CARingSpec.percentText(confidence)) percent"
    }

    /// Whether another row may be added (power rules have exactly one).
    public var canAddRow: Bool {
        RuleTypeInfo.info(for: type)?.allowsMultipleRows ?? true
    }

    /// Whether a row may be removed: the last row stays (an empty list is only reachable from a saved rule).
    public var canRemoveRow: Bool { rows.count > 1 }

    /// Switches to `type` with one default row (keys differ between types).
    public mutating func changeType(to type: RuleType) {
        guard type != self.type else { return }
        self.type = type
        rows = [Self.defaultObject(for: type)]
    }

    /// Appends a row with the type's default object, unless the type allows only one row.
    public mutating func addRow() {
        guard canAddRow else { return }
        rows.append(Self.defaultObject(for: type))
    }

    /// Removes the row at `index`; out-of-range indices are ignored.
    public mutating func removeRow(at index: Int) {
        guard rows.indices.contains(index) else { return }
        rowIDs.remove(at: index)
        rows.remove(at: index)
    }

    /// Index of the row with ID `id`; nil once that row is gone.
    public func index(ofRow id: UUID) -> Int? {
        rowIDs.firstIndex(of: id)
    }

    /// Sets `key` of the row with ID `id` and returns that row's index. A row that is gone is left alone (nil), so
    /// a late edit from a removed row's field never lands in the row that took its index.
    @discardableResult
    public mutating func setValue(_ value: String, forKey key: String, row id: UUID) -> Int? {
        guard let index = index(ofRow: id) else { return nil }
        rows[index][key] = value
        return index
    }

    /// `ids` resized to `count`: new IDs appended for added rows; all new when rows were dropped other than through
    /// `removeRow(at:)` (which removes the matching ID itself), since it is unknown which rows remain.
    static func rowIDs(_ ids: [UUID], matching count: Int) -> [UUID] {
        if ids.count == count { return ids }
        if ids.count < count { return ids + (ids.count..<count).map { _ in UUID() } }
        return (0..<count).map { _ in UUID() }
    }

    /// Sets a description taken from a suggestion (cleared again when the rows change).
    mutating func setSuggestedDescription(_ text: String) {
        description = text
        descriptionFromSuggestion = true
    }

    static func defaultObject(for type: RuleType) -> [String: String] {
        RuleTypeInfo.info(for: type)?.defaultObject ?? [:]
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
            let summary = summary(type: rule.type, objects: rule.objects)
            let stored = storedDescription(of: rule)
            return RuleRow(
                id: rule.id,
                typeTitle: RuleTypeInfo.info(for: rule.type)?.title ?? rule.type.rawValue,
                description: stored ?? summary,
                userDescription: stored == summary ? nil : stored,
                contextName: context?.name ?? "Unknown context",
                contextColor: context?.iconColor,
                confidence: rule.confidence,
                confidenceText: ContextOutlineModel.percentText(rule.confidence),
                negate: rule.negate,
                enabled: rule.enabled,
                matchState: matchState(rule, enabledSources: enabledSources),
                alert: sourceAlert(for: rule.type),
                chips: rule.objects.filter { !Self.isBlank($0) }.map { chipText(type: rule.type, object: $0) },
                systemImage: RuleTypeInfo.info(for: rule.type)?.systemImage ?? RuleTypeInfo.fallbackSystemImage
            )
        }
    }

    /// Rows whose description, type title, context name or chips contain `query` (ignoring case and diacritics);
    /// every row when the query is blank.
    public func filteredRows(query: String) -> [RuleRow] {
        let query = Self.trimmed(query)
        guard !query.isEmpty else { return rows }
        return rows.filter { row in
            DisplayText.matches(query, in: [row.description, row.typeTitle, row.contextName] + row.chips)
        }
    }

    /// Rule count and matching count, e.g. "6 rules · 4 matching".
    public var headerText: String {
        let rows = rows
        let matching = rows.filter { $0.matchState == .matching }.count
        return "\(DisplayText.count(rows.count, "rule")) · \(matching) matching"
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
        return RuleDraft(id: rule.id, type: rule.type, rows: rule.objects, contextID: rule.contextID,
                         confidence: rule.confidence, description: storedDescription(of: rule) ?? "",
                         negate: rule.negate, enabled: rule.enabled)
    }

    /// Suggestions of the source evaluating `type`, limited to that type.
    public func suggestions(for type: RuleType) -> [RuleSuggestion] {
        registry.source(for: type)?.suggestions().filter { $0.type == type } ?? []
    }

    /// Adds the suggestion's object as a row of `draft`.
    ///
    /// A suggestion of another type switches the draft to that type with just the suggested row. Otherwise the
    /// object fills `focusedRow` when that row is empty, else the first empty row, else it is appended; a row with
    /// the same key fields (see `isSelected`) is never added twice. Power rules have one row, which is replaced.
    /// When the rows changed, the suggestion's description is used if the draft then has one row and no
    /// description of its own. Applying an already selected suggestion changes nothing.
    public func apply(_ suggestion: RuleSuggestion, to draft: inout RuleDraft, focusedRow: Int? = nil) {
        let before = draft.rows
        if suggestion.type != draft.type {
            draft.type = suggestion.type
            draft.rows = [suggestion.object]
        } else if !isSelected(suggestion, in: draft) {
            if draft.canAddRow {
                insert(suggestion.object, into: &draft, focusedRow: focusedRow)
            } else {
                draft.rows = [suggestion.object]
            }
        }
        if draft.rows != before, draft.rows.count == 1, Self.trimmed(draft.description).isEmpty {
            draft.setSuggestedDescription(suggestion.description)
        }
    }

    /// Whether a row of `draft` already holds the suggested object, compared by key fields: app rows by
    /// `bundleID` (case-insensitive, `name` ignored), other types by their row fields (trimmed).
    public func isSelected(_ suggestion: RuleSuggestion, in draft: RuleDraft) -> Bool {
        guard suggestion.type == draft.type else { return false }
        return draft.rows.contains { Self.sameObject($0, suggestion.object, type: draft.type) }
    }

    /// Appends every video-call app of the microphone preset that `draft` lacks (switching it to a microphone
    /// rule first); the first one may fill an empty row.
    public func addAllVideoCallApps(to draft: inout RuleDraft) {
        draft.changeType(to: .microphoneInUse)
        for object in MicrophoneSource.videoCallPresetObjects
        where !draft.rows.contains(where: { Self.sameObject($0, object, type: .microphoneInUse) }) {
            insert(object, into: &draft, focusedRow: nil)
        }
    }

    /// Whether `draft` is a microphone rule that already lists every video-call app of the preset.
    public func hasAllVideoCallApps(in draft: RuleDraft) -> Bool {
        draft.type == .microphoneInUse && MicrophoneSource.videoCallPresetObjects.allSatisfy { object in
            draft.rows.contains { Self.sameObject($0, object, type: .microphoneInUse) }
        }
    }

    /// Adds an application picked in the application picker: it fills `focusedRow` when that row is empty, else
    /// the first empty row, else it is appended. An app already in a row (case-insensitive bundle ID) is not
    /// added again. Unlike `apply(_:to:focusedRow:)` the description is left alone.
    public func addApplication(_ object: [String: String], to draft: inout RuleDraft, focusedRow: Int?) {
        guard !draft.rows.contains(where: { Self.sameObject($0, object, type: draft.type) }) else { return }
        insert(object, into: &draft, focusedRow: focusedRow)
    }

    /// Puts `object` into the focused empty row, the first empty row, or a new row. The single row of a NEW
    /// draft still holding the type's default object (e.g. a new time-of-day rule) counts as empty; a saved
    /// rule's row is never overwritten.
    private func insert(_ object: [String: String], into draft: inout RuleDraft, focusedRow: Int?) {
        let rows = draft.rows
        let replacesDefault = draft.isNew && rows.count == 1 && rows[0] == RuleDraft.defaultObject(for: draft.type)
        let isFillable = { (index: Int) -> Bool in Self.isBlank(rows[index]) || replacesDefault }
        if let focusedRow, rows.indices.contains(focusedRow), isFillable(focusedRow) {
            draft.rows[focusedRow] = object
        } else if let index = rows.indices.first(where: isFillable) {
            draft.rows[index] = object
        } else {
            draft.rows.append(object)
        }
    }

    /// Key fields of a row: app rows → `bundleID`; known types → their row fields; unknown types → every key.
    private static func keyFields(for type: RuleType, _ a: [String: String], _ b: [String: String]) -> [String] {
        guard let info = RuleTypeInfo.info(for: type) else { return Array(Set(a.keys).union(b.keys)) }
        return info.isApplication ? [MicrophoneRule.bundleIDKey] : info.fields.map(\.key)
    }

    /// Whether two rows of `type` are the same object by key fields (missing values count as empty; access points
    /// compared in normalized form, see `normalized(_:type:)`).
    static func sameObject(_ a: [String: String], _ b: [String: String], type: RuleType) -> Bool {
        let isApplication = RuleTypeInfo.info(for: type)?.isApplication == true
        let a = normalized(a, type: type), b = normalized(b, type: type)
        return keyFields(for: type, a, b).allSatisfy { key in
            let lhs = trimmed(a[key]), rhs = trimmed(b[key])
            return isApplication ? lhs.lowercased() == rhs.lowercased() : lhs == rhs
        }
    }

    /// The row with a valid access point (`wifiBSSID`) in the form the Wi-Fi source compares and suggests
    /// ("AA:B:…" → "aa:0b:…"); other rows unchanged.
    static func normalized(_ row: [String: String], type: RuleType) -> [String: String] {
        guard type == .wifiBSSID, let bssid = WiFiSource.normalizedBSSID(row["bssid"]) else { return row }
        var row = row
        row["bssid"] = bssid
        return row
    }

    /// Whether every value of the row is blank.
    static func isBlank(_ row: [String: String]) -> Bool {
        row.values.allSatisfy { trimmed($0).isEmpty }
    }

    /// Scans for nearby Wi-Fi networks so `suggestions(for:)` can offer them.
    public func scanNearbyNetworks() async {
        await coordinator.scanNearbyNetworks()
    }

    // MARK: Validation

    /// Issues of the draft: its context, the row list (≥ 1 valid row; power: one row) and each non-blank row.
    /// Blank rows are ignored (dropped on save) unless every row is blank, then the first one reports what is
    /// missing. Rule types the editor does not know are not validated.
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
        guard let info = RuleTypeInfo.info(for: draft.type) else { return issues }
        if draft.rows.isEmpty {
            issues.append(RuleValidationIssue(
                field: RuleValidationIssue.rowsField,
                message: info.isApplication ? "Add at least one application." : "Add at least one entry."))
            return issues
        }
        if !info.allowsMultipleRows, draft.rows.count > 1 {
            issues.append(RuleValidationIssue(field: RuleValidationIssue.rowsField,
                                              message: "A \(info.title.lowercased()) rule has only one entry."))
        }
        let filled = draft.rows.indices.filter { !Self.isBlank(draft.rows[$0]) }
        for row in filled.isEmpty ? [0] : filled {
            issues += rowIssues(for: draft.rows[row], type: draft.type, contextID: draft.contextID)
                .map { RuleValidationIssue(field: $0.field, row: row, message: $0.message) }
        }
        return issues
    }

    /// Message of the first draft-level issue for `field` (`contextField`, `rowsField`), if any.
    public func issue(for field: String, in draft: RuleDraft) -> String? {
        validationIssues(for: draft).first { $0.field == field && $0.row == nil }?.message
    }

    /// Message of the first issue for `field` of the row at `row`, if any.
    public func issue(for field: String, row: Int, in draft: RuleDraft) -> String? {
        validationIssues(for: draft).first { $0.field == field && $0.row == row }?.message
    }

    /// The message the editor shows for `field` of `row` (nil = a draft-level field). Row-list problems
    /// (`rowsField`) show at once; other issues once their field has a value, or all after a failed save
    /// (`showingAll`), so a fresh draft is not covered in errors.
    public func visibleIssue(for field: String, row: Int?, in draft: RuleDraft, showingAll: Bool) -> String? {
        guard let row else {
            guard let message = issue(for: field, in: draft) else { return nil }
            if showingAll || field == RuleValidationIssue.rowsField { return message }
            return field == RuleValidationIssue.contextField && draft.contextID == nil ? nil : message
        }
        guard let message = issue(for: field, row: row, in: draft) else { return nil }
        if showingAll { return message }
        let value = draft.rows.indices.contains(row) ? Self.trimmed(draft.rows[row][field]) : ""
        return value.isEmpty ? nil : message
    }

    /// The visible messages of the row at `row` in field order, each once (e.g. a time range with a bad start
    /// and end shows "Enter a time as HH:mm" once).
    public func visibleIssues(row: Int, in draft: RuleDraft, showingAll: Bool) -> [String] {
        var messages: [String] = []
        for field in RuleTypeInfo.info(for: draft.type)?.fields ?? [] {
            if let message = visibleIssue(for: field.key, row: row, in: draft, showingAll: showingAll),
               !messages.contains(message) {
                messages.append(message)
            }
        }
        return messages
    }

    public func isValid(_ draft: RuleDraft) -> Bool {
        validationIssues(for: draft).isEmpty
    }

    private func rowIssues(for object: [String: String], type: RuleType, contextID: UUID?) -> [RuleValidationIssue] {
        let value = { (key: String) in Self.trimmed(object[key]) }
        var issues: [RuleValidationIssue] = []
        func fail(_ key: String, _ message: String) {
            issues.append(RuleValidationIssue(field: key, message: message))
        }
        func requireText(_ key: String, _ message: String) {
            if value(key).isEmpty { fail(key, message) }
        }

        switch type {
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
        case .runningApplication, .activeApplication, .microphoneInUse:
            requireText(MicrophoneRule.bundleIDKey, "Choose an application.")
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
        case .contextActive:
            let referenced = UUID(uuidString: value("context"))
            if let referenced, referenced == contextID {
                fail("context", "A context cannot depend on itself.")
            } else if referenced.map(tree.contains) != true {
                fail("context", "Choose another context.")
            }
        default:
            break // Unknown types keep their objects as they are.
        }
        return issues
    }

    /// The rows as rule objects: for known types blank rows are dropped, values trimmed, empty values removed,
    /// access points normalized and rows with the same key fields as an earlier row dropped. Unknown types keep
    /// their rows unchanged.
    func objects(from draft: RuleDraft) -> [[String: String]] {
        guard RuleTypeInfo.info(for: draft.type) != nil else { return draft.rows }
        var result: [[String: String]] = []
        for row in draft.rows where !Self.isBlank(row) {
            let object = Self.normalized(row.compactMapValues { text -> String? in
                let value = Self.trimmed(text)
                return value.isEmpty ? nil : value
            }, type: draft.type)
            if !result.contains(where: { Self.sameObject($0, object, type: draft.type) }) {
                result.append(object)
            }
        }
        return result
    }

    // MARK: Save / remove

    /// Adds or updates the rule (one object per non-blank row, see `objects(from:)`; the description trimmed and
    /// left empty when blank so the table keeps showing the current summary). A new rule becomes the selection.
    /// Returns false when the draft is invalid or the coordinator rejects it (`errorMessage` explains why).
    @discardableResult
    public func save(_ draft: RuleDraft) -> Bool {
        guard isValid(draft), let contextID = draft.contextID else { return false }
        let rule = Rule(id: draft.id ?? UUID(), type: draft.type, objects: objects(from: draft),
                        contextID: contextID, confidence: draft.confidence,
                        description: Self.trimmed(draft.description), negate: draft.negate, enabled: draft.enabled)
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

    /// The display name of an app row: installed app, workspace lookup, stored `name`, else "Unknown application".
    public func displayName(of object: [String: String]) -> String {
        coordinator.applications.displayName(bundleID: Self.trimmed(object[MicrophoneRule.bundleIDKey]),
                                             storedName: object[MicrophoneRule.nameKey])
    }

    /// Location of an app row's application (for its icon), nil when the app is not installed or the row is blank.
    public func applicationURL(of object: [String: String]) -> URL? {
        let bundleID = Self.trimmed(object[MicrophoneRule.bundleIDKey])
        guard !bundleID.isEmpty else { return nil }
        return coordinator.applications.application(bundleID: bundleID)?.url
    }

    /// One tile per draft row for application types (running/active app, microphone): the app's display name
    /// and icon location, or the "Add application" placeholder for a row without an app. Empty for other types.
    public func applicationTiles(in draft: RuleDraft) -> [ApplicationTile] {
        guard let info = RuleTypeInfo.info(for: draft.type), info.isApplication else { return [] }
        let key = info.fields.first { $0.kind == .application }?.key ?? MicrophoneRule.bundleIDKey
        return zip(draft.rowIDs, draft.rows).map { id, object in
            guard !Self.trimmed(object[key]).isEmpty else { return ApplicationTile(id: id, title: nil, url: nil) }
            return ApplicationTile(id: id, title: rowSummary(type: draft.type, object: object),
                                   url: applicationURL(of: object))
        }
    }

    /// The messages shown under the app tiles: every row's visible issues, then the row-list issue, each once
    /// (several blank rows would otherwise repeat "Choose an application.").
    public func applicationIssues(in draft: RuleDraft, showingAll: Bool) -> [String] {
        var issues: [String] = []
        for index in draft.rows.indices {
            for message in visibleIssues(row: index, in: draft, showingAll: showingAll) where !issues.contains(message) {
                issues.append(message)
            }
        }
        if let listIssue = visibleIssue(for: RuleValidationIssue.rowsField, row: nil, in: draft, showingAll: showingAll),
           !issues.contains(listIssue) {
            issues.append(listIssue)
        }
        return issues
    }

    /// Line under an empty description field: "Shown as “…”" with the summary the card falls back to.
    public func descriptionPlaceholder(type: RuleType, objects: [[String: String]]) -> String {
        DisplayText.descriptionPlaceholder(summary: summary(type: type, objects: objects))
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
            let day = RuleTypeInfo.dayChoices.first { $0.value == value("day").lowercased() }?.title ?? value("day")
            return "\(day), \(value("start"))–\(value("end"))"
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

    /// Label of one object on a rule card: the row summary cut to one short line (`CardChip.shortened`); time
    /// ranges without the comma ("Weekdays 09:00–12:00"), and "Weekends · all day" when start equals end (the
    /// whole day, see `TimeOfDaySource`).
    private func chipText(type: RuleType, object: [String: String]) -> String {
        guard type == .timeOfDay else { return CardChip.shortened(rowSummary(type: type, object: object)) }
        let value = { (key: String) in Self.trimmed(object[key]) }
        let day = RuleTypeInfo.dayChoices.first { $0.value == value("day").lowercased() }?.title ?? value("day")
        let start = value("start"), end = value("end")
        if !start.isEmpty, start == end { return "\(day) · all day" }
        return "\(day) \(start)–\(end)"
    }

    /// One row as a sentence, e.g. "Wi-Fi network is HomeNet".
    private func sentence(type: RuleType, object: [String: String]) -> String {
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
    /// summary as the description and named apps by bundle ID) — those are replaced by the current summary. App
    /// rules also drop a 1.0.0 summary that went stale (see `LegacyApplicationSummary`).
    func storedDescription(of rule: Rule) -> String? {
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
