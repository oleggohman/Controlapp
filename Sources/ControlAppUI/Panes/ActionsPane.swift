import SwiftUI
import ControlAppKit

/// The actions as cards; add, edit, enable/disable, test and remove actions.
public struct ActionsPane: View {
    @Bindable private var model: ActionEditorModel

    public init(model: ActionEditorModel) {
        self.model = model
    }

    public var body: some View {
        PaneContainer(.actions) {
            ActionsPaneContent(model: model)
        }
    }
}

/// Sheet request for the action editor.
private struct ActionEditorRequest: Identifiable {
    let id = UUID()
    let draft: ActionDraft
}

/// The pane's toolbar, filters, banners and action cards without header or scrolling; rendered on its own by the
/// snapshot tool.
public struct ActionsPaneContent: View {
    @Bindable private var model: ActionEditorModel
    @State private var editorRequest: ActionEditorRequest?
    @State private var pendingRemoval: ActionRow?
    @State private var query = ""
    @State private var contextFilter: UUID?
    @State private var triggerFilter = ActionTriggerFilter.any
    @FocusState private var focusedCard: UUID?

    public init(model: ActionEditorModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            toolbar
            filters
            if let result = model.testResult {
                ActionTestBanner(result: result) { model.testResult = nil }
            }
            if let error = model.errorMessage {
                CAAlertBanner(title: "Could not change the action", message: error,
                              actionTitle: "Dismiss") { model.errorMessage = nil }
            }
            cards
        }
        // A deleted context leaves no stale filter behind (an empty list with no segment selected).
        .onChange(of: model.contextOptions.map(\.id)) { _, ids in
            if let filter = contextFilter, !ids.contains(filter) { contextFilter = nil }
        }
        .sheet(item: $editorRequest) { request in
            ActionEditor(model: model, draft: request.draft) { editorRequest = nil }
        }
        .removalConfirmation("Remove “\(pendingRemoval?.title ?? "")”?", item: $pendingRemoval,
                             message: { _ in "This cannot be undone." }) { model.remove($0.id) }
    }

    // MARK: Toolbar and filters

    private var toolbar: some View {
        PaneSearchToolbar(headerText: model.headerText, searchPrompt: "Search actions", query: $query,
                          newTitle: "New action", canAdd: !model.contextOptions.isEmpty) {
            editorRequest = ActionEditorRequest(draft: model.newDraft(contextID: contextFilter))
        }
    }

    private var filters: some View {
        HStack(spacing: CASpacing.s.value) {
            ScrollView(.horizontal, showsIndicators: false) {
                SegmentedFilter(
                    label: "Filter by context",
                    selection: $contextFilter,
                    options: [SegmentOption(nil, "All", tint: nil)]
                        + model.contextOptions.map { option in
                            SegmentOption(Optional(option.id), option.name,
                                          tint: model.coordinator.tree.context(option.id).map { Color.caTint($0.iconColor) }
                                              ?? Color.ca(.accent))
                        }
                )
                .padding(1)
            }
            // Takes the width the trigger filter leaves and scrolls when there are many contexts.
            .fixedSize(horizontal: false, vertical: true)
            SegmentedFilter(
                label: "Filter by trigger",
                selection: $triggerFilter,
                options: ActionTriggerFilter.allCases.map { SegmentOption($0, $0.title, tint: nil) }
            )
            .fixedSize()
        }
    }

    // MARK: Cards

    private var cards: some View {
        let rows = model.filteredRows(contextID: contextFilter, trigger: triggerFilter, query: query)
        return Group {
            if model.rows.isEmpty {
                PaneEmptyState(pane: .actions, text: model.contextOptions.isEmpty
                               ? "Add a context first, then add actions that run when you arrive or leave."
                               : "No actions yet. Add one to open apps, run scripts or change settings when a context changes.")
            } else if rows.isEmpty {
                PaneEmptyState(pane: .actions, text: "No actions match the filters.")
            } else {
                CardGrid(focused: focusedCard, onFocus: { model.selectedID = $0 }) {
                    ForEach(rows) { row in
                        ActionCard(
                            row: row,
                            isSelected: model.selectedID == row.id,
                            focus: $focusedCard,
                            onSelect: { model.selectedID = row.id },
                            onEdit: { edit(row.id) },
                            onTest: { test(row.id) },
                            onRemove: { pendingRemoval = row },
                            enabled: Binding(get: { row.enabled }, set: { model.setEnabled($0, for: row.id) })
                        )
                    }
                }
            }
        }
    }

    private func edit(_ actionID: UUID?) {
        guard let actionID, let draft = model.draft(for: actionID) else { return }
        editorRequest = ActionEditorRequest(draft: draft)
    }

    private func test(_ actionID: UUID?) {
        guard let actionID, !model.isTesting else { return }
        Task { await model.test(actionID: actionID) }
    }
}

/// Success or failure of "Test action".
struct ActionTestBanner: View {
    let result: ActionTestResult
    var onDismiss: (() -> Void)?

    var body: some View {
        CAAlertBanner(result.isSuccess ? .success : .error, title: title, message: result.message,
                      actionTitle: onDismiss == nil ? nil : "Dismiss", action: onDismiss)
    }

    private var title: String {
        result.isSuccess ? "Test succeeded" : "Test failed"
    }
}

/// One action as a card: context-tinted type tile, title, context and delay, trigger badge, object chips and
/// enable switch. Click selects, double-click or Return edits, Delete removes.
private struct ActionCard: View {
    let row: ActionRow
    let isSelected: Bool
    var focus: FocusState<UUID?>.Binding
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onTest: () -> Void
    let onRemove: () -> Void
    @Binding var enabled: Bool

    private var isFocused: Bool { focus.wrappedValue == row.id }

    private var tint: Color {
        row.contextColor.map { Color.caTint($0) } ?? Color.ca(.accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.s.value) {
            // Without chips the switch sits in the header row instead of on an otherwise empty row.
            if row.chips.isEmpty {
                header { enabledSwitch }
            } else {
                header { EmptyView() }
                HStack(alignment: .center, spacing: CASpacing.s.value) {
                    ChipFlow(spacing: 6) {
                        ForEach(Array(row.chips.enumerated()), id: \.offset) { Chip($0.element) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    enabledSwitch
                }
            }
        }
        .cardChrome(enabled: row.enabled, isSelected: isSelected, isFocused: isFocused)
        .cardInteractions(id: row.id, focus: focus, onSelect: onSelect, onEdit: onEdit, onRemove: onRemove)
        .contextMenu {
            Button("Edit…", action: onEdit)
            Button("Test action", action: onTest)
            Button(row.enabled ? "Disable" : "Enable") { enabled.toggle() }
            Divider()
            Button("Remove…", role: .destructive, action: onRemove)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var enabledSwitch: some View {
        Toggle("Enabled", isOn: $enabled)
            .toggleStyle(.caSwitch)
            .labelsHidden()
            .accessibilityLabel("\(row.title) enabled")
    }

    private func header(@ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 10) {
            CardIconTile(systemImage: row.systemImage, tint: row.enabled ? tint : nil)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.ca(row.enabled ? .text : .secondaryText))
                    .lineLimit(1)
                (Text(row.contextName)
                    .fontWeight(.semibold)
                    .foregroundColor(row.enabled ? tint : Color.ca(.secondaryText))
                 + Text(row.delaySuffixText)
                    .foregroundColor(Color.ca(.secondaryText)))
                    .font(.system(size: 12))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            TriggerBadge(when: row.when, enabled: row.enabled, text: row.badgeText)
            trailing()
        }
    }
}

/// Trigger pill: arrow glyph plus text (never colour alone); arrival uses accent colours, the rest is neutral.
private struct TriggerBadge: View {
    let when: ActionWhen
    let enabled: Bool
    let text: String

    private var symbol: String {
        guard enabled else { return "minus" }
        switch when {
        case .arrival: return "arrow.right"
        case .departure: return "arrow.left"
        case .both: return "arrow.left.arrow.right"
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .heavy))
            Text(text)
                .font(.system(size: 11, weight: .semibold))
        }
        .caPill(enabled && when == .arrival ? .accent : .neutral)
        .lineLimit(1)
        .fixedSize()
    }
}
