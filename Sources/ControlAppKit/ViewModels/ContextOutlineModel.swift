import Foundation
import Observation

/// One line of the contexts outline: a context with its tree position and live state.
public struct ContextOutlineRow: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var iconColor: CAColorToken
    public var parentID: UUID?
    /// 0 for roots.
    public var depth: Int
    /// Leading indent in points (`depth × indentStep`).
    public var indent: Double
    public var hasChildren: Bool
    /// Latest confidence, 0...1.
    public var confidence: Double
    /// Rounded confidence, e.g. "85%".
    public var confidenceText: String
    public var isActive: Bool
    /// Forced manually by the user.
    public var isForced: Bool
}

/// Live state of a context ring, in precedence order: a context matches the first case that applies.
public enum ContextRingState: Hashable, Sendable {
    /// Forced manually by the user.
    case forced
    /// Active through evaluation.
    case active
    /// Not active itself, but an ancestor of an active context.
    case activeParent
    /// Confidence at or above the switching threshold.
    case aboveThreshold
    case belowThreshold
}

/// One confidence ring (main-window strip, menu-bar panel): a context with its live state and texts.
public struct ContextRingEntry: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    /// Ancestor path, e.g. "Work › Office".
    public var title: String
    /// 0 for roots.
    public var depth: Int
    public var iconColor: CAColorToken
    /// Latest confidence clamped to 0...1; missing reads as 0.
    public var confidence: Double
    /// Integer percent drawn inside the ring, e.g. "97".
    public var percentText: String
    public var isActive: Bool
    public var isForced: Bool
    public var state: ContextRingState
    /// Every rule targeting this context, enabled or not.
    public var ruleCount: Int
    /// E.g. "Active now · auto" or "2 rules · below threshold".
    public var statusText: String
    /// E.g. "Office, confidence 97 percent, active".
    public var accessibilityLabel: String

    /// Tooltip: the ancestor path and the status, e.g. "Work › Office · Active now · forced" (tells apart
    /// contexts with the same name under different parents).
    public var helpText: String {
        "\(title) · \(statusText)"
    }

    /// Indent per tree level in `indentedName`.
    public static let indentUnit = "    "

    /// Name indented by depth, for menus (SwiftUI menus offer no indentation level).
    public var indentedName: String {
        String(repeating: Self.indentUnit, count: depth) + name
    }
}

/// Ring entries split at a display limit; both parts keep pre-order.
public struct ContextRingEntries: Hashable, Sendable {
    public var visible: [ContextRingEntry]
    /// The entries past the limit (the "+N" of the strip).
    public var overflow: [ContextRingEntry]

    /// Button under the strip that opens the Contexts pane, e.g. "+2 more contexts".
    public var overflowButtonTitle: String {
        "+\(overflow.count) more contexts"
    }
}

/// What removing a context takes with it; shown in the confirmation before removal.
public struct ContextRemovalSummary: Hashable, Sendable {
    public var contextID: UUID
    public var name: String
    /// All descendants in pre-order (children before grandchildren of the same branch).
    public var descendantNames: [String]
    /// Rules on the removed contexts plus "context is active" rules left without objects by the removal.
    public var ruleCount: Int
    /// "Context is active" rules that are kept but lose the objects referring to the removed contexts.
    public var trimmedRuleCount: Int = 0
    public var actionCount: Int

    public var title: String { "Remove “\(name)”?" }

    public var message: String {
        var text = "“\(name)”"
        if !descendantNames.isEmpty {
            let count = descendantNames.count
            text += " and its \(DisplayText.count(count, "child context"))"
                + " (\(descendantNames.joined(separator: ", ")))"
        }
        text += " will be removed"
        if ruleCount == 0, actionCount == 0 {
            text += trimmedRuleCount == 0 ? ". No rules or actions are affected." : ". No rules or actions are removed."
        } else {
            text += ", together with \(DisplayText.count(ruleCount, "rule")) and \(DisplayText.count(actionCount, "action"))."
        }
        if trimmedRuleCount > 0 {
            let contexts = descendantNames.isEmpty ? "this context" : "these contexts"
            text += " \(DisplayText.count(trimmedRuleCount, "rule")) will lose entries that refer to \(contexts)."
        }
        return text + " This cannot be undone."
    }

}

/// Editable copy of a context for the add/edit sheet. `id == nil` means a new context.
public struct ContextDraft: Hashable, Sendable {
    public var id: UUID?
    public var name: String
    public var parentID: UUID?
    public var iconColor: CAColorToken

    public init(id: UUID? = nil, name: String = "", parentID: UUID? = nil, iconColor: CAColorToken = .blue) {
        self.id = id
        self.name = name
        self.parentID = parentID
        self.iconColor = iconColor
    }

    public var isNew: Bool { id == nil }
    public var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var isValid: Bool { !trimmedName.isEmpty }
}

/// Backs the Contexts pane: flattens the tree into outline rows with live confidence, validates
/// drag-and-drop reparenting, summarizes removals and saves editor drafts through the coordinator.
@MainActor
@Observable
public final class ContextOutlineModel {
    /// Indent per tree level in points.
    public static let indentStep: Double = 20
    /// Rings shown in the Rules pane strip and the menu-bar panel before the overflow.
    public static let ringLimit = 6
    /// Icon colours offered by the editor: palette tokens that stay visible on the light and dark panels
    /// (so no white, light grays, dark-blue or muted-blue).
    public static let iconColorOptions: [CAColorToken] = [
        .blue, .purple, .pink, .red, .orange, .mediumBlue, .lightBlue, .mediumGray, .darkMutedGray,
    ]

    public var selectedID: UUID?
    /// Why the last save or move failed; nil after a success.
    public var errorMessage: String?

    @ObservationIgnored public let coordinator: ControlAppCoordinator

    public init(coordinator: ControlAppCoordinator) {
        self.coordinator = coordinator
    }

    private var tree: ContextTree { coordinator.tree }

    // MARK: Outline

    /// Every context in pre-order (parents before children, siblings in stored order).
    public var rows: [ContextOutlineRow] {
        let active = coordinator.activeContextIDs
        let forced = coordinator.forcedContextIDs
        let confidences = coordinator.confidences
        return ContextOption.options(for: tree).compactMap { option in
            guard let item = tree.context(option.id) else { return nil }
            let confidence = confidences[item.id] ?? 0
            return ContextOutlineRow(
                id: item.id,
                name: item.name,
                iconColor: item.iconColor,
                parentID: item.parentID,
                depth: option.depth,
                indent: Double(option.depth) * Self.indentStep,
                hasChildren: !tree.children(of: item.id).isEmpty,
                confidence: confidence,
                confidenceText: Self.percentText(confidence),
                isActive: active.contains(item.id),
                isForced: forced.contains(item.id)
            )
        }
    }

    /// Status chip text in every pane header: the active contexts' names in pre-order, then
    /// " · forced" when one of them is forced, " · auto" otherwise; "No context" when none is active
    /// (the same wording as `MenuBarModel.title`).
    public var activeSummary: String {
        let active = rows.filter(\.isActive)
        guard !active.isEmpty else { return "No context" }
        let mode = active.contains(where: \.isForced) ? "forced" : "auto"
        return active.map(\.name).joined(separator: ", ") + " · " + mode
    }

    /// VoiceOver label of the active-context chip in the pane headers.
    public var activeChipAccessibilityLabel: String {
        "Active context: \(activeSummary)"
    }

    /// Whether automatic switching is on (the pane headers warn when it is off).
    public var isSwitchingEnabled: Bool {
        coordinator.settings.enableSwitching
    }

    /// Footer of the outline: the switching threshold and how to nest contexts.
    public var thresholdFooterText: String {
        "A context switches on at \(CARingSpec.percentText(coordinator.settings.minimumConfidence))% confidence. "
            + "Drag a context onto another to nest it, or onto the column header to move it to the top level."
    }

    /// Whole percent with a percent sign, clamped like the rings (`CARingSpec.percentText`): NaN reads as 0 %.
    public static func percentText(_ value: Double) -> String {
        CARingSpec.percentText(value) + "%"
    }

    // MARK: Rings

    /// Every context as a ring entry in pre-order, one per `rows` element.
    public var allRingEntries: [ContextRingEntry] {
        ringEntries(limit: .max).visible
    }

    /// Every context as a ring entry in pre-order; the first `limit` are `visible`, the rest `overflow`.
    public func ringEntries(limit: Int) -> ContextRingEntries {
        let titles = Dictionary(uniqueKeysWithValues: ContextOption.options(for: tree).map { ($0.id, $0.title) })
        let ruleCounts = coordinator.rules.reduce(into: [UUID: Int]()) { $0[$1.contextID, default: 0] += 1 }
        let activeParents = tree.closure(coordinator.activeContextIDs).subtracting(coordinator.activeContextIDs)
        let threshold = coordinator.settings.minimumConfidence
        let entries = rows.map { row in
            let confidence = CARingSpec.clamped(row.confidence)
            let state: ContextRingState =
                if row.isForced { .forced }
                else if row.isActive { .active }
                else if activeParents.contains(row.id) { .activeParent }
                else if confidence >= threshold { .aboveThreshold }
                else { .belowThreshold }
            let ruleCount = ruleCounts[row.id] ?? 0
            let percent = CARingSpec.percentText(confidence)
            return ContextRingEntry(
                id: row.id,
                name: row.name,
                title: titles[row.id] ?? row.name,
                depth: row.depth,
                iconColor: row.iconColor,
                confidence: confidence,
                percentText: percent,
                isActive: row.isActive,
                isForced: row.isForced,
                state: state,
                ruleCount: ruleCount,
                statusText: Self.ringStatusText(state, ruleCount: ruleCount),
                accessibilityLabel: "\(row.name), confidence \(percent) percent, \(Self.ringStateName(state))"
            )
        }
        let split = min(max(limit, 0), entries.count)
        return ContextRingEntries(visible: Array(entries[..<split]), overflow: Array(entries[split...]))
    }

    private static func ringStatusText(_ state: ContextRingState, ruleCount: Int) -> String {
        let rules = DisplayText.count(ruleCount, "rule")
        return switch state {
        case .forced: "Active now · forced"
        case .active: "Active now · auto"
        case .activeParent: "\(rules) · active (parent)"
        case .aboveThreshold: "\(rules) · above threshold"
        case .belowThreshold: "\(rules) · below threshold"
        }
    }

    private static func ringStateName(_ state: ContextRingState) -> String {
        switch state {
        case .forced: "forced"
        case .active: "active"
        case .activeParent: "active parent"
        case .aboveThreshold: "above threshold"
        case .belowThreshold: "below threshold"
        }
    }

    // MARK: Reparent

    /// A valid drop: both contexts exist, the parent changes and `parentID` (nil = top level)
    /// is not `contextID` itself or one of its descendants.
    public func canMove(_ contextID: UUID, to parentID: UUID?) -> Bool {
        guard let item = tree.context(contextID), item.parentID != parentID else { return false }
        guard let parentID else { return true }
        return tree.contains(parentID) && !tree.subtree(of: contextID).contains(parentID)
    }

    @discardableResult
    public func move(_ contextID: UUID, to parentID: UUID?) -> Bool {
        guard canMove(contextID, to: parentID) else { return false }
        do {
            try coordinator.reparentContext(contextID, to: parentID)
            errorMessage = nil
            return true
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
    }

    // MARK: Remove

    public func removalSummary(for contextID: UUID) -> ContextRemovalSummary? {
        guard let item = tree.context(contextID) else { return nil }
        let removed = tree.subtree(of: contextID)
        let removedSet = Set(removed)
        // Same rule as ControlAppCoordinator.removeContext.
        let rules = ControlAppCoordinator.rulesAfterRemoving(contexts: removedSet, from: coordinator.rules)
        return ContextRemovalSummary(
            contextID: contextID,
            name: item.name,
            descendantNames: removed.dropFirst().compactMap { tree.context($0)?.name },
            ruleCount: rules.removedCount,
            trimmedRuleCount: rules.trimmedCount,
            actionCount: coordinator.actions.filter { removedSet.contains($0.contextID) }.count
        )
    }

    /// Removes the context after the user confirmed `removalSummary(for:)`.
    public func remove(_ contextID: UUID) {
        coordinator.removeContext(contextID)
        if let selectedID, !tree.contains(selectedID) {
            self.selectedID = nil
        }
    }

    // MARK: Editor

    /// Draft for a new context under `parentID` (ignored when unknown).
    public func newDraft(parentID: UUID?) -> ContextDraft {
        ContextDraft(parentID: parentID.flatMap { tree.contains($0) ? $0 : nil })
    }

    public func draft(for contextID: UUID) -> ContextDraft? {
        guard let item = tree.context(contextID) else { return nil }
        return ContextDraft(id: item.id, name: item.name, parentID: item.parentID, iconColor: item.iconColor)
    }

    /// Possible parents: every context except the edited one and its descendants.
    public func parentOptions(for draft: ContextDraft) -> [ContextOption] {
        let excluded = draft.id.map { Set(tree.subtree(of: $0)) } ?? []
        return ContextOption.options(for: tree).filter { !excluded.contains($0.id) }
    }

    /// `iconColorOptions`, plus the draft's colour when it is another token.
    public func colorOptions(for draft: ContextDraft) -> [CAColorToken] {
        Self.iconColorOptions.contains(draft.iconColor)
            ? Self.iconColorOptions
            : Self.iconColorOptions + [draft.iconColor]
    }

    /// Adds or updates the context; a new context becomes the selection. Returns false when the
    /// draft is invalid or the coordinator rejects it (`errorMessage` explains why).
    @discardableResult
    public func save(_ draft: ContextDraft) -> Bool {
        guard draft.isValid else { return false }
        do {
            if let id = draft.id {
                try coordinator.updateContext(
                    ContextItem(id: id, parentID: draft.parentID, name: draft.trimmedName, iconColor: draft.iconColor))
            } else {
                let item = ContextItem(parentID: draft.parentID, name: draft.trimmedName, iconColor: draft.iconColor)
                try coordinator.addContext(item)
                selectedID = item.id
            }
            errorMessage = nil
            return true
        } catch {
            errorMessage = Self.message(for: error)
            return false
        }
    }

    private static func message(for error: any Error) -> String {
        switch error as? ContextTreeError {
        case .cycle: "A context cannot be moved inside itself."
        case .notFound: "The context or its parent no longer exists."
        case .duplicateID: "A context with this identifier already exists."
        case nil: error.localizedDescription
        }
    }
}
