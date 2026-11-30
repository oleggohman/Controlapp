import Foundation
import Observation

/// How the editor presents an action parameter.
public enum ActionFieldKind: Hashable, Sendable {
    case text(placeholder: String)
    /// Multi-line source text (scripts).
    case multiline(placeholder: String)
    case choice([RuleFieldChoice])
}

/// One editable parameter of an action type.
public struct ActionField: Identifiable, Hashable, Sendable {
    public var key: String
    public var label: String
    public var kind: ActionFieldKind
    /// Shown when the handler rejects the value.
    public var invalidMessage: String
    /// Offer running applications as suggestions for this field.
    public var suggestsApplications: Bool

    public var id: String { key }

    public init(_ key: String, _ label: String, _ kind: ActionFieldKind, invalidMessage: String,
                suggestsApplications: Bool = false) {
        self.key = key
        self.label = label
        self.kind = kind
        self.invalidMessage = invalidMessage
        self.suggestsApplications = suggestsApplications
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

    public static let muteChoices: [RuleFieldChoice] = [
        RuleFieldChoice("on", "Mute"), RuleFieldChoice("off", "Unmute"), RuleFieldChoice("toggle", "Toggle"),
    ]

    public static let powerChoices: [RuleFieldChoice] = [
        RuleFieldChoice("on", "Turn on"), RuleFieldChoice("off", "Turn off"),
    ]

    private static let bundleIDMessage = "Enter a bundle identifier, e.g. com.apple.Safari."

    /// Built-in types in the order the performer registers them.
    public static let catalog: [ActionTypeInfo] = [
        ActionTypeInfo(type: .openApplication, title: "Open application", systemImage: "arrow.up.forward.app",
                       fields: [ActionField("bundleID", "Bundle identifier", .text(placeholder: "com.apple.Safari"),
                                            invalidMessage: bundleIDMessage, suggestsApplications: true)]),
        ActionTypeInfo(type: .quitApplication, title: "Quit application", systemImage: "xmark.app",
                       fields: [ActionField("bundleID", "Bundle identifier", .text(placeholder: "com.apple.Safari"),
                                            invalidMessage: bundleIDMessage, suggestsApplications: true)]),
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
    public var contextName: String
    public var contextColor: CAColorToken?
    public var when: ActionWhen
    public var whenText: String
    public var delay: TimeInterval
    public var delayText: String
    public var enabled: Bool
}

/// A running application offered as a bundle ID suggestion.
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
public struct ActionDraft: Hashable, Sendable {
    public var id: UUID?
    public var type: ActionType
    public var parameter: [String: String]
    public var contextID: UUID?
    public var when: ActionWhen
    public var delay: TimeInterval
    public var enabled: Bool
    public var description: String

    public init(
        id: UUID? = nil,
        type: ActionType,
        parameter: [String: String]? = nil,
        contextID: UUID?,
        when: ActionWhen = .arrival,
        delay: TimeInterval = 0,
        enabled: Bool = true,
        description: String = ""
    ) {
        self.id = id
        self.type = type
        self.parameter = parameter ?? ActionTypeInfo.info(for: type)?.defaultParameter ?? [:]
        self.contextID = contextID
        self.when = when
        self.delay = delay
        self.enabled = enabled
        self.description = description
    }

    public var isNew: Bool { id == nil }

    /// Switches to `type` and resets the parameters to its defaults (keys differ between types).
    public mutating func changeType(to type: ActionType) {
        guard type != self.type else { return }
        self.type = type
        parameter = ActionTypeInfo.info(for: type)?.defaultParameter ?? [:]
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
            return ActionRow(
                id: action.id,
                typeTitle: info?.title ?? action.type.rawValue,
                systemImage: info?.systemImage ?? "bolt",
                description: action.description.isEmpty
                    ? summary(type: action.type, parameter: Self.editorParameter(for: action)) : action.description,
                contextName: context?.name ?? "Unknown context",
                contextColor: context?.iconColor,
                when: action.when,
                whenText: Self.whenText(action.when),
                delay: action.delay,
                delayText: Self.delayText(action.delay),
                enabled: action.enabled
            )
        }
    }

    public static func whenText(_ when: ActionWhen) -> String {
        switch when {
        case .arrival: "On arrival"
        case .departure: "On departure"
        case .both: "Both"
        }
    }

    /// "None", "2.5 s", "1 min", "1 min 30 s"; "Invalid" for a delay no action can have (negative, not finite
    /// or longer than `ActionItem.maximumDelay`, possible only in a hand-edited file).
    public static func delayText(_ delay: TimeInterval) -> String {
        guard delay.isFinite, delay >= 0, delay <= ActionItem.maximumDelay else { return "Invalid" }
        guard delay > 0 else { return "None" }
        if delay < 60 { return "\(number(delay)) s" }
        let minutes = Int(delay / 60)
        let seconds = delay - Double(minutes * 60)
        return seconds > 0 ? "\(minutes) min \(number(seconds)) s" : "\(minutes) min"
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
        return ActionDraft(id: action.id, type: action.type, parameter: Self.editorParameter(for: action),
                           contextID: action.contextID, when: action.when, delay: action.delay,
                           enabled: action.enabled, description: action.description)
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
            let field = ActionTypeInfo.info(for: draft.type)?.fields.first { $0.key == key }
            return ActionValidationIssue(field: key, message: field?.invalidMessage ?? "Check this value.")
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

    /// Adds or updates the action (trimmed parameters, empty ones dropped, empty description replaced by a
    /// summary). A new action becomes the selection. Returns false when the draft is invalid or the
    /// coordinator rejects it (`errorMessage` explains why).
    @discardableResult
    public func save(_ draft: ActionDraft) -> Bool {
        guard isValid(draft), let contextID = draft.contextID else { return false }
        var action = item(from: draft, contextID: contextID)
        if action.description.isEmpty {
            action.description = summary(type: action.type, parameter: Self.editorParameter(for: action))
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

    // TODO(task 8b): the editor edits one row per app for Open/Quit Application. Until then a draft holds a
    // single parameter set (the action's first object); further objects are not shown and are dropped on save.

    /// The action's objects as the editor's single parameter set.
    static func editorParameter(for action: ActionItem) -> [String: String] {
        action.objects.first ?? [:]
    }

    /// The draft as an action with trimmed, non-empty parameters and a trimmed description.
    private func item(from draft: ActionDraft, contextID: UUID) -> ActionItem {
        var parameter: [String: String] = [:]
        for (key, text) in draft.parameter {
            let trimmed = Self.trimmed(text)
            if !trimmed.isEmpty { parameter[key] = trimmed }
        }
        return ActionItem(id: draft.id ?? UUID(), type: draft.type, objects: [parameter], contextID: contextID,
                          when: draft.when, delay: draft.delay, enabled: draft.enabled,
                          description: Self.trimmed(draft.description))
    }

    private func label(_ action: ActionItem) -> String {
        action.description.isEmpty
            ? summary(type: action.type, parameter: Self.editorParameter(for: action)) : action.description
    }

    // MARK: Text

    /// Human-readable action text built from the parameters, e.g. "Open https://example.com".
    public func summary(type: ActionType, parameter: [String: String]) -> String {
        let value = { (key: String) in Self.trimmed(parameter[key]) }
        switch type {
        case .openApplication: return "Open \(value("bundleID"))"
        case .quitApplication: return "Quit \(value("bundleID"))"
        case .openURL: return "Open \(value("url"))"
        case .shellScript: return "Run \(value("command"))"
        case .appleScript: return "Run AppleScript"
        case .pauseMusic: return "Pause music"
        case .speak: return "Say “\(value("text"))”"
        case .mute:
            switch value("state").lowercased() {
            case "off": return "Unmute sound"
            case "toggle": return "Toggle mute"
            default: return "Mute sound"
            }
        case .notification: return "Notify “\(value("title"))”"
        case .desktopBackground:
            return "Desktop picture \((value("path") as NSString).lastPathComponent)"
        case .wifiPower: return value("state").lowercased() == "off" ? "Turn Wi-Fi off" : "Turn Wi-Fi on"
        default:
            let pairs = parameter.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
            return ([type.rawValue] + pairs).joined(separator: " ")
        }
    }

    private static func trimmed(_ text: String?) -> String {
        text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// User-facing text for coordinator and action errors.
    public static func message(for error: any Error) -> String {
        if let error = error as? CoordinatorError {
            switch error {
            case .unknownContext: return "The context no longer exists."
            case .unknownAction: return "The action no longer exists."
            case .unknownRule: return "The rule no longer exists."
            }
        }
        if let error = error as? ActionError {
            switch error {
            case .unknownType(let type): return "No handler for the action type “\(type.rawValue)”."
            case .invalidParameter(let key): return "The parameter “\(key)” is missing or invalid."
            case .failed(let reason): return reason
            case .timedOut: return "The script ran too long and was stopped."
            case .exitStatus(let status): return "The script exited with status \(status)."
            }
        }
        return error.localizedDescription
    }
}
