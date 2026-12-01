import Foundation
import Observation

/// How the editor presents an action parameter.
public enum ActionFieldKind: Hashable, Sendable {
    case text(placeholder: String)
    /// Multi-line source text (scripts).
    case multiline(placeholder: String)
    case choice([RuleFieldChoice])
    /// An installed application (stored as `bundleID` plus `name`), one row per app, picked by name.
    case application
}

/// One editable parameter of an action type.
public struct ActionField: Identifiable, Hashable, Sendable {
    public var key: String
    public var label: String
    public var kind: ActionFieldKind
    /// Shown when the handler rejects the value.
    public var invalidMessage: String

    public var id: String { key }

    public init(_ key: String, _ label: String, _ kind: ActionFieldKind, invalidMessage: String) {
        self.key = key
        self.label = label
        self.kind = kind
        self.invalidMessage = invalidMessage
    }
}

/// Display name, symbol and parameter fields of a built-in action type. Parameter keys match the
/// action handlers, which remain the single source of validation rules.
public struct ActionTypeInfo: Identifiable, Hashable, Sendable {
    public var type: ActionType
    public var title: String
    /// SF Symbol name.
    public var systemImage: String
    public var fields: [ActionField]
    /// Parameters a new action of this type starts with.
    public var defaultParameter: [String: String]

    public var id: String { type.rawValue }

    /// Whether the action takes a list of apps (one row each) instead of a single parameter set.
    public var isApplication: Bool { fields.contains { $0.kind == .application } }

    /// Title of the button that adds a row.
    public var addRowTitle: String { isApplication ? "Add application" : "Add" }

    /// SF Symbol of action types without a catalog entry.
    public static let fallbackSystemImage = "bolt"

    public static let muteChoices: [RuleFieldChoice] = [
        RuleFieldChoice("on", "Mute"), RuleFieldChoice("off", "Unmute"), RuleFieldChoice("toggle", "Toggle"),
    ]

    public static let powerChoices: [RuleFieldChoice] = [
        RuleFieldChoice("on", "Turn on"), RuleFieldChoice("off", "Turn off"),
    ]

    private static let applicationMessage = "Choose at least one application."

    /// Built-in types in the order the performer registers them.
    public static let catalog: [ActionTypeInfo] = [
        ActionTypeInfo(type: .openApplication, title: "Open application", systemImage: "arrow.up.forward.app",
                       fields: [ActionField("bundleID", "Applications (opened in order)", .application,
                                            invalidMessage: applicationMessage)]),
        ActionTypeInfo(type: .quitApplication, title: "Quit application", systemImage: "xmark.app",
                       fields: [ActionField("bundleID", "Applications (quit in order)", .application,
                                            invalidMessage: applicationMessage)]),
        ActionTypeInfo(type: .openURL, title: "Open URL", systemImage: "link",
                       fields: [ActionField("url", "URL", .text(placeholder: "https://example.com"),
                                            invalidMessage: "Enter a full URL with a scheme, e.g. https://example.com.")]),
        ActionTypeInfo(type: .shellScript, title: "Shell script", systemImage: "terminal",
                       fields: [
                           ActionField("command", "Command (run with /bin/sh -c)",
                                       .multiline(placeholder: "open -a Music"), invalidMessage: "Enter a command."),
                           ActionField("timeout", "Timeout in seconds (optional, default 5)", .text(placeholder: "5"),
                                       invalidMessage: "Enter a number of seconds greater than 0 and at most 3600, or leave it empty."),
                       ]),
        ActionTypeInfo(type: .appleScript, title: "AppleScript", systemImage: "applescript",
                       fields: [
                           ActionField("script", "Script", .multiline(placeholder: "tell application \"Music\" to play"),
                                       invalidMessage: "Enter the AppleScript source."),
                           ActionField("timeout", "Timeout in seconds (optional, default 5)", .text(placeholder: "5"),
                                       invalidMessage: "Enter a number of seconds greater than 0 and at most 3600, or leave it empty."),
                       ]),
        ActionTypeInfo(type: .pauseMusic, title: "Pause music", systemImage: "pause.circle", fields: []),
        ActionTypeInfo(type: .speak, title: "Speak text", systemImage: "waveform",
                       fields: [ActionField("text", "Text to speak", .text(placeholder: "Welcome home"),
                                            invalidMessage: "Enter the text to speak.")]),
        ActionTypeInfo(type: .mute, title: "Mute", systemImage: "speaker.slash",
                       fields: [ActionField("state", "Sound output", .choice(muteChoices),
                                            invalidMessage: "Choose mute, unmute or toggle.")],
                       defaultParameter: ["state": "on"]),
        ActionTypeInfo(type: .notification, title: "Notification", systemImage: "bell",
                       fields: [
                           ActionField("title", "Title", .text(placeholder: "Arrived at work"),
                                       invalidMessage: "Enter a title."),
                           ActionField("body", "Message (optional)", .text(placeholder: "Slack is open"),
                                       invalidMessage: "Enter a message or leave it empty."),
                       ]),
        ActionTypeInfo(type: .desktopBackground, title: "Desktop picture", systemImage: "photo",
                       fields: [ActionField("path", "Image file", .text(placeholder: "~/Pictures/Home.jpg"),
                                            invalidMessage: "Enter an absolute or ~ path to an image file.")]),
        ActionTypeInfo(type: .wifiPower, title: "Wi-Fi power", systemImage: "wifi",
                       fields: [ActionField("state", "Wi-Fi", .choice(powerChoices),
                                            invalidMessage: "Choose on or off.")],
                       defaultParameter: ["state": "on"]),
    ]

    public init(type: ActionType, title: String, systemImage: String, fields: [ActionField],
                defaultParameter: [String: String] = [:]) {
        self.type = type
        self.title = title
        self.systemImage = systemImage
        self.fields = fields
        self.defaultParameter = defaultParameter
    }

    public static func info(for type: ActionType) -> ActionTypeInfo? {
        catalog.first { $0.type == type }
    }
}

/// A problem with one field of a draft; `field` is a parameter key or one of the static field names.
public struct ActionValidationIssue: Hashable, Sendable {
    /// Problems with the action's context.
    public static let contextField = "__context"
    /// Problems with the delay.
    public static let delayField = "__delay"
    /// The type has no registered handler.
    public static let typeField = "__type"
    /// Problems with the list of rows (open/quit without any application).
    public static let rowsField = "__rows"

    public var field: String
    public var message: String

    public init(field: String, message: String) {
        self.field = field
        self.message = message
    }
}

/// One line of the actions table.
public struct ActionRow: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var typeTitle: String
    public var systemImage: String
    /// The action's description, or a summary of its parameters when empty.
    public var description: String
    public var contextID: UUID
    public var contextName: String
    public var contextColor: CAColorToken?
    public var when: ActionWhen
    public var delay: TimeInterval
    public var delayText: String
    public var enabled: Bool
    /// Card title: the description the user wrote, else the type title.
    public var title: String
    /// One short label per object ("Slack", "intranet.example.com", "Output muted"); apps by name, never by bundle ID.
    public var chips: [String]

    /// Text of the card's trigger pill: `when.title`, or "Off" when disabled.
    public var badgeText: String {
        enabled ? when.title : "Off"
    }

    /// VoiceOver label of the card's enable switch, e.g. "Speak text enabled".
    public var enabledSwitchLabel: String {
        "\(title) enabled"
    }

    /// Context plus delay, e.g. "Home · after 5 s".
    public var subtitleText: String {
        contextName + delaySuffixText
    }

    /// The part of `subtitleText` after the context name: "", " · after 5 s" or " · invalid delay".
    public var delaySuffixText: String {
        delayPhrase.map { " · \($0)" } ?? ""
    }

    /// "after 5 s", "invalid delay", or nil without a delay.
    private var delayPhrase: String? {
        guard ActionEditorModel.isValidDelay(delay) else { return "invalid delay" }
        return delay > 0 ? "after \(delayText)" : nil
    }

    /// One VoiceOver label for the whole card, e.g. "Speak text, “Hi”, Home, after 5 s, On arrival, enabled"; the
    /// trigger reads as on the badge.
    public var accessibilityLabel: String {
        var parts = [title] + chips + [contextName]
        if let delayPhrase { parts.append(delayPhrase) }
        parts += [when.title, enabled ? "enabled" : "off"]
        return parts.joined(separator: ", ")
    }
}

public extension ActionWhen {
    /// Trigger wording of the card badge, VoiceOver and the trigger filter.
    var title: String {
        switch self {
        case .arrival: "On arrival"
        case .departure: "On leaving"
        case .both: "Arrival and leaving"
        }
    }

    /// Short segment label of the editor's "When" picker, where `title` does not fit.
    var pickerTitle: String {
        switch self {
        case .arrival: "On arrival"
        case .departure: "On departure"
        case .both: "Both"
        }
    }
}

/// Which trigger the actions list shows.
public enum ActionTriggerFilter: Hashable, Sendable, CaseIterable {
    case any, arrival, leaving

    public var title: String {
        switch self {
        case .any: "Any time"
        case .arrival: ActionWhen.arrival.title
        case .leaving: ActionWhen.departure.title
        }
    }

    /// Whether an action with trigger `when` passes; "both" passes arrival and leaving.
    public func includes(_ when: ActionWhen) -> Bool {
        switch self {
        case .any: true
        case .arrival: when != .departure
        case .leaving: when != .arrival
        }
    }
}

/// A running application offered as a suggestion for open/quit rows.
public struct ActionAppSuggestion: Hashable, Sendable, Identifiable {
    public var bundleID: String
    public var name: String

    public var id: String { bundleID }

    public init(bundleID: String, name: String) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// Outcome of "Test action".
public enum ActionTestResult: Hashable, Sendable {
    case success(String)
    case failure(String)

    public var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }

    public var message: String {
        switch self {
        case .success(let text), .failure(let text): text
        }
    }
}

/// Editable copy of an action for the add/edit sheet. `id == nil` means a new action.
///
/// Open/Quit Application edit one row per app (`bundleID` + `name`); every other type edits a single parameter
/// set (`parameter`, the first row).
public struct ActionDraft: Hashable, Sendable {
    public var id: UUID?
    /// Changing the type gives every row a new ID (the rows are replaced, see `changeType(to:)`).
    public var type: ActionType {
        didSet {
            guard type != oldValue else { return }
            rowIDs = rows.map { _ in UUID() }
        }
    }
    /// One dictionary per action object, in row order.
    public var rows: [[String: String]] {
        didSet { rowIDs = RuleDraft.rowIDs(rowIDs, matching: rows.count) }
    }
    /// A stable identity per row (draft-only), kept like `RuleDraft.rowIDs`.
    public private(set) var rowIDs: [UUID]
    public var contextID: UUID?
    public var when: ActionWhen
    public var delay: TimeInterval
    public var enabled: Bool
    public var description: String

    public init(
        id: UUID? = nil,
        type: ActionType,
        parameter: [String: String]? = nil,
        rows: [[String: String]]? = nil,
        contextID: UUID?,
        when: ActionWhen = .arrival,
        delay: TimeInterval = 0,
        enabled: Bool = true,
        description: String = ""
    ) {
        self.id = id
        self.type = type
        self.rows = rows ?? [parameter ?? Self.defaultObject(for: type)]
        rowIDs = self.rows.map { _ in UUID() }
        self.contextID = contextID
        self.when = when
        self.delay = delay
        self.enabled = enabled
        self.description = description
    }

    public var isNew: Bool { id == nil }

    /// The first row: the parameters of a single-object type. Setting it replaces the first row.
    public var parameter: [String: String] {
        get { rows.first ?? [:] }
        set {
            if rows.isEmpty { rows = [newValue] } else { rows[0] = newValue }
        }
    }

    /// Whether rows may be added (only app types take several objects).
    public var canAddRow: Bool { ActionTypeInfo.info(for: type)?.isApplication == true }

    /// Whether a row may be removed: the last row stays.
    public var canRemoveRow: Bool { rows.count > 1 }

    /// Appends a blank row, unless the type takes a single object.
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

    /// Switches to `type` with one default row (keys differ between types).
    public mutating func changeType(to type: ActionType) {
        guard type != self.type else { return }
        self.type = type
        rows = [Self.defaultObject(for: type)]
    }

    static func defaultObject(for type: ActionType) -> [String: String] {
        ActionTypeInfo.info(for: type)?.defaultParameter ?? [:]
    }
}

/// Backs the Actions pane: table rows, validation through the action handlers, running-app suggestions,
/// "Test action" through the coordinator's performer and saving drafts.
@MainActor
@Observable
public final class ActionEditorModel {
    /// Longest allowed delay in seconds.
    public static let maximumDelay: TimeInterval = 3600

    /// The selected action; nil once that action no longer exists (e.g. it was removed with its context).
    public var selectedID: UUID? {
        get { storedSelectedID.flatMap { id in coordinator.actions.contains { $0.id == id } ? id : nil } }
        set { storedSelectedID = newValue }
    }
    private var storedSelectedID: UUID?
    /// Why the last save failed; nil after a success.
    public var errorMessage: String?
    /// Result of the last "Test action".
    public var testResult: ActionTestResult?
    public private(set) var isTesting = false

    @ObservationIgnored public let coordinator: ControlAppCoordinator

    public init(coordinator: ControlAppCoordinator) {
        self.coordinator = coordinator
    }

    private var tree: ContextTree { coordinator.tree }
    private var performer: ActionPerformer { coordinator.performer }

    // MARK: Table

    public var rows: [ActionRow] {
        coordinator.actions.map { action in
            let context = tree.context(action.contextID)
            let info = ActionTypeInfo.info(for: action.type)
            let typeTitle = info?.title ?? action.type.rawValue
            return ActionRow(
                id: action.id,
                typeTitle: typeTitle,
                systemImage: info?.systemImage ?? ActionTypeInfo.fallbackSystemImage,
                description: label(action),
                contextID: action.contextID,
                contextName: context?.name ?? "Unknown context",
                contextColor: context?.iconColor,
                when: action.when,
                delay: action.delay,
                delayText: Self.delayText(action.delay),
                enabled: action.enabled,
                title: cardTitle(action, typeTitle: typeTitle),
                chips: chips(for: action)
            )
        }
    }

    /// Rows passing the context filter (nil = all), the trigger filter and the search `query` (case- and
    /// diacritic-insensitive over title, type, description, context and chips; blank = everything).
    public func filteredRows(contextID: UUID? = nil, trigger: ActionTriggerFilter = .any, query: String = "") -> [ActionRow] {
        let query = Self.trimmed(query)
        return rows.filter { row in
            guard contextID == nil || row.contextID == contextID, trigger.includes(row.when) else { return false }
            guard !query.isEmpty else { return true }
            return DisplayText.matches(query, in: [row.title, row.typeTitle, row.description, row.contextName] + row.chips)
        }
    }

    /// Action count and enabled count, e.g. "8 actions · 7 enabled".
    public var headerText: String {
        let actions = coordinator.actions
        return "\(DisplayText.count(actions.count, "action")) · \(actions.filter(\.enabled).count) enabled"
    }

    /// The description the user wrote, or the type title when there is none or it is only the generated summary.
    private func cardTitle(_ action: ActionItem, typeTitle: String) -> String {
        guard let stored = storedDescription(of: action),
              stored != summary(type: action.type, objects: action.objects) else { return typeTitle }
        return stored
    }

    /// Labels of the action's objects for the card; types of unknown shape get none (their values could be
    /// anything, bundle IDs included).
    private func chips(for action: ActionItem) -> [String] {
        let objects = action.objects.filter { !Self.isBlank($0) }
        func value(_ object: [String: String], _ key: String) -> String { Self.trimmed(object[key]) }
        func firstLine(_ text: String) -> String { CardChip.shortened(text) }
        let texts: [String]
        switch action.type {
        case .openApplication, .quitApplication:
            texts = objects.map(displayName(of:))
        case .openURL:
            texts = objects.map { URL(string: value($0, "url"))?.host ?? value($0, "url") }
        case .shellScript:
            texts = objects.map { firstLine(value($0, "command")) }
        case .appleScript:
            texts = objects.map { firstLine(value($0, "script")) }
        case .speak:
            texts = objects.map { "“\(value($0, "text"))”" }
        case .notification:
            texts = objects.map { "“\(value($0, "title"))”" }
        case .desktopBackground:
            texts = objects.map { (value($0, "path") as NSString).lastPathComponent }
        case .mute:
            texts = objects.map {
                switch value($0, "state").lowercased() {
                case "off": "Output unmuted"
                case "toggle": "Mute toggled"
                default: "Output muted"
                }
            }
        case .wifiPower:
            texts = objects.map { value($0, "state").lowercased() == "off" ? "Wi-Fi off" : "Wi-Fi on" }
        default:
            texts = []
        }
        return texts.filter { !$0.isEmpty && $0 != "“”" }
    }

    /// "None", "2.5 s", "1 min", "1 min 30 s"; "Invalid" for a delay no action can have (negative, not finite
    /// or longer than `ActionItem.maximumDelay`, possible only in a hand-edited file).
    public static func delayText(_ delay: TimeInterval) -> String {
        guard isValidDelay(delay) else { return "Invalid" }
        guard delay > 0 else { return "None" }
        if delay < 60 { return "\(number(delay)) s" }
        let minutes = Int(delay / 60)
        let seconds = delay - Double(minutes * 60)
        return seconds > 0 ? "\(minutes) min \(number(seconds)) s" : "\(minutes) min"
    }

    /// False for a delay no action can have: negative, not finite or longer than `ActionItem.maximumDelay`.
    nonisolated public static func isValidDelay(_ delay: TimeInterval) -> Bool {
        delay.isFinite && delay >= 0 && delay <= ActionItem.maximumDelay
    }

    private static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    // MARK: Editor

    public var contextOptions: [ContextOption] {
        ContextOption.options(for: tree)
    }

    /// Catalog types the performer has a handler for, in catalog order.
    public var availableTypes: [ActionTypeInfo] {
        ActionTypeInfo.catalog.filter { performer.handler(for: $0.type) != nil }
    }

    /// Draft for a new action on `contextID`, or on the first context when that is nil or unknown.
    public func newDraft(contextID: UUID?, type: ActionType = .openApplication) -> ActionDraft {
        let target = contextID.flatMap { tree.contains($0) ? $0 : nil } ?? contextOptions.first?.id
        return ActionDraft(type: type, contextID: target)
    }

    public func draft(for actionID: UUID) -> ActionDraft? {
        guard let action = coordinator.actions.first(where: { $0.id == actionID }) else { return nil }
        return ActionDraft(id: action.id, type: action.type, rows: action.objects.isEmpty ? [[:]] : action.objects,
                           contextID: action.contextID, when: action.when, delay: action.delay,
                           enabled: action.enabled, description: storedDescription(of: action) ?? "")
    }

    /// Adds an application picked in the application picker: it fills `focusedRow` when that row is empty, else
    /// the first empty row, else it is appended. An app already in a row (case-insensitive bundle ID) is not
    /// added again.
    public func addApplication(_ object: [String: String], to draft: inout ActionDraft, focusedRow: Int?) {
        guard !contains(object, in: draft) else { return }
        let rows = draft.rows
        if let focusedRow, rows.indices.contains(focusedRow), Self.isBlank(rows[focusedRow]) {
            draft.rows[focusedRow] = object
        } else if let index = rows.indices.first(where: { Self.isBlank(rows[$0]) }) {
            draft.rows[index] = object
        } else {
            draft.rows.append(object)
        }
    }

    /// Whether a row of `draft` holds the app of `object` (bundle ID compared case-insensitively).
    public func contains(_ object: [String: String], in draft: ActionDraft) -> Bool {
        let bundleID = Self.bundleID(of: object).lowercased()
        return !bundleID.isEmpty && draft.rows.contains { Self.bundleID(of: $0).lowercased() == bundleID }
    }

    /// Regular apps seen by the running application source, sorted by name.
    public var applicationSuggestions: [ActionAppSuggestion] {
        let source = coordinator.registry.source(for: .runningApplication) as? any ApplicationSuggesting
        return (source?.suggestedApplications() ?? []).map {
            ActionAppSuggestion(bundleID: $0.bundleID, name: $0.name)
        }
    }

    // MARK: Validation

    public func validationIssues(for draft: ActionDraft) -> [ActionValidationIssue] {
        var issues: [ActionValidationIssue] = []
        if let contextID = draft.contextID {
            if !tree.contains(contextID) {
                issues.append(ActionValidationIssue(field: ActionValidationIssue.contextField,
                                                    message: "The context no longer exists."))
            }
        } else {
            issues.append(ActionValidationIssue(field: ActionValidationIssue.contextField,
                                                message: "Choose the context this action belongs to."))
        }
        if !draft.delay.isFinite || draft.delay < 0 || draft.delay > Self.maximumDelay {
            issues.append(ActionValidationIssue(field: ActionValidationIssue.delayField,
                                                message: "Enter a delay between 0 and 3600 seconds."))
        }
        if let issue = parameterIssue(for: draft) {
            issues.append(issue)
        }
        return issues
    }

    /// Message of the first issue for `field`, if any.
    public func issue(for field: String, in draft: ActionDraft) -> String? {
        validationIssues(for: draft).first { $0.field == field }?.message
    }

    public func isValid(_ draft: ActionDraft) -> Bool {
        validationIssues(for: draft).isEmpty
    }

    /// Delegates to the type's handler so the editor and the performer agree on what is valid.
    private func parameterIssue(for draft: ActionDraft) -> ActionValidationIssue? {
        do {
            try performer.validate(item(from: draft, contextID: draft.contextID ?? UUID()))
            return nil
        } catch ActionError.invalidParameter(let key) {
            let info = ActionTypeInfo.info(for: draft.type)
            let field = info?.fields.first { $0.key == key }
            // App rows are only ever blank or picked, so the only problem is a list without any app.
            return ActionValidationIssue(field: info?.isApplication == true ? ActionValidationIssue.rowsField : key,
                                         message: field?.invalidMessage ?? "Check this value.")
        } catch ActionError.unknownType {
            return ActionValidationIssue(field: ActionValidationIssue.typeField,
                                         message: "This action type is not available on this Mac.")
        } catch {
            return ActionValidationIssue(field: ActionValidationIssue.typeField, message: Self.message(for: error))
        }
    }

    // MARK: Test

    /// Performs `draft` now (ignoring delay and `enabled`) and records the outcome in `testResult`.
    /// Invalid drafts are not performed.
    @discardableResult
    public func test(_ draft: ActionDraft) async -> ActionTestResult {
        let result: ActionTestResult
        if let issue = validationIssues(for: draft).first(where: { $0.field != ActionValidationIssue.contextField }) {
            result = .failure(issue.message)
        } else {
            isTesting = true
            let action = item(from: draft, contextID: draft.contextID ?? UUID())
            let performer = performer
            do {
                try await performer.perform(action)
                result = .success("“\(label(action))” ran successfully.")
            } catch {
                result = .failure(Self.message(for: error))
            }
            isTesting = false
        }
        testResult = result
        return result
    }

    /// Performs the saved action `actionID`; nil when it does not exist.
    @discardableResult
    public func test(actionID: UUID) async -> ActionTestResult? {
        guard let draft = draft(for: actionID) else { return nil }
        return await test(draft)
    }

    // MARK: Save / remove

    /// Adds or updates the action (see `objects(from:)`; an empty description is replaced by a summary, except
    /// for open/quit, whose summary is generated at display time so it follows later row changes). A new action
    /// becomes the selection. Returns false when the draft is invalid or the coordinator rejects it
    /// (`errorMessage` explains why).
    @discardableResult
    public func save(_ draft: ActionDraft) -> Bool {
        guard isValid(draft), let contextID = draft.contextID else { return false }
        var action = item(from: draft, contextID: contextID)
        if action.description.isEmpty, ActionTypeInfo.info(for: action.type)?.isApplication != true {
            action.description = summary(type: action.type, objects: action.objects)
        }
        do {
            if draft.isNew {
                try coordinator.addAction(action)
                selectedID = action.id
            } else {
                try coordinator.updateAction(action)
            }
            errorMessage = nil
            return true
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
    }

    public func remove(_ actionID: UUID) {
        coordinator.removeAction(actionID)
        if selectedID == actionID {
            selectedID = nil
        }
    }

    public func setEnabled(_ enabled: Bool, for actionID: UUID) {
        guard var action = coordinator.actions.first(where: { $0.id == actionID }) else { return }
        action.enabled = enabled
        do {
            try coordinator.updateAction(action)
            errorMessage = nil
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    /// The draft as an action with the objects of `objects(from:)` and a trimmed description.
    private func item(from draft: ActionDraft, contextID: UUID) -> ActionItem {
        ActionItem(id: draft.id ?? UUID(), type: draft.type, objects: objects(from: draft), contextID: contextID,
                   when: draft.when, delay: draft.delay, enabled: draft.enabled,
                   description: Self.trimmed(draft.description))
    }

    /// The draft's rows as action objects with trimmed, non-empty values. Open/quit: blank rows dropped and an app
    /// listed once (case-insensitive bundle ID), in row order. Other known types: the first row only. Unknown
    /// types keep their rows unchanged.
    func objects(from draft: ActionDraft) -> [[String: String]] {
        guard let info = ActionTypeInfo.info(for: draft.type) else { return draft.rows }
        let cleaned = draft.rows.map { row in
            row.compactMapValues { text -> String? in
                let value = Self.trimmed(text)
                return value.isEmpty ? nil : value
            }
        }
        guard info.isApplication else { return [cleaned.first ?? [:]] }
        var result: [[String: String]] = []
        var seen: Set<String> = []
        for object in cleaned where !Self.isBlank(object) {
            let key = Self.bundleID(of: object).lowercased()
            if key.isEmpty || seen.insert(key).inserted { result.append(object) }
        }
        return result
    }

    /// Shared action text (summaries, app names), the same the event log uses.
    private var displayText: ActionDisplayText {
        ActionDisplayText(applications: coordinator.applications)
    }

    /// The description to show and edit: nil when empty or a summary generated by 1.0.0 (see `ActionDisplayText`).
    func storedDescription(of action: ActionItem) -> String? {
        displayText.storedDescription(of: action)
    }

    /// The action's description, or its generated summary.
    private func label(_ action: ActionItem) -> String {
        displayText.label(for: action)
    }

    // MARK: Text

    /// Human-readable action text built from the objects (see `ActionDisplayText.summary(type:objects:)`).
    public func summary(type: ActionType, objects: [[String: String]]) -> String {
        displayText.summary(type: type, objects: objects)
    }

    /// Line under an empty description field: "Shown as “…”" with the summary the card falls back to.
    public func descriptionPlaceholder(type: ActionType, objects: [[String: String]]) -> String {
        DisplayText.descriptionPlaceholder(summary: summary(type: type, objects: objects))
    }

    /// Human-readable text of one parameter set, e.g. "Open https://example.com" (open/quit: one app).
    public func summary(type: ActionType, parameter: [String: String]) -> String {
        displayText.summary(type: type, parameter: parameter)
    }

    /// The display name of an app row: installed app, workspace lookup, stored `name`, else "Unknown application".
    public func displayName(of object: [String: String]) -> String {
        displayText.displayName(of: object)
    }

    /// One tile per draft row for open/quit application: the app's display name and icon location, or the
    /// "Add application" placeholder for a blank row. Empty for other types.
    public func applicationTiles(in draft: ActionDraft) -> [ApplicationTile] {
        guard ActionTypeInfo.info(for: draft.type)?.isApplication == true else { return [] }
        return zip(draft.rowIDs, draft.rows).map { id, object in
            Self.isBlank(object)
                ? ApplicationTile(id: id, title: nil, url: nil)
                : ApplicationTile(id: id, title: displayName(of: object), url: applicationURL(of: object))
        }
    }

    /// Location of an app row's application (for its icon), nil when the app is not installed or the row is blank.
    public func applicationURL(of object: [String: String]) -> URL? {
        let bundleID = Self.bundleID(of: object)
        guard !bundleID.isEmpty else { return nil }
        return coordinator.applications.application(bundleID: bundleID)?.url
    }

    private static func bundleID(of object: [String: String]) -> String {
        trimmed(object["bundleID"])
    }

    /// Whether every value of the row is blank.
    public static func isBlank(_ row: [String: String]) -> Bool {
        row.values.allSatisfy { trimmed($0).isEmpty }
    }

    private static func trimmed(_ text: String?) -> String {
        text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// User-facing text for coordinator and action errors.
    public static func message(for error: any Error) -> String {
        ActionDisplayText.message(for: error)
    }
}
