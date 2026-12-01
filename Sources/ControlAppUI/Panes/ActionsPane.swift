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
        .sheet(item: $editorRequest) { request in
            ActionEditor(model: model, draft: request.draft) { editorRequest = nil }
        }
        .confirmationDialog(
            "Remove “\(pendingRemoval?.title ?? "")”?",
            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
            presenting: pendingRemoval
        ) { row in
            Button("Remove", role: .destructive) { model.remove(row.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This cannot be undone.")
        }
    }

    // MARK: Toolbar and filters

    private var toolbar: some View {
        HStack(spacing: CASpacing.s.value) {
            Text(model.headerText)
                .font(.system(size: 12))
                .foregroundStyle(Color.ca(.secondaryText))
            Spacer(minLength: CASpacing.s.value)
            HStack(spacing: CASpacing.xs.value) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.ca(.secondaryText))
                    .accessibilityHidden(true)
                TextField("Search actions", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.ca(.text))
                    .accessibilityLabel("Search actions")
            }
            .padding(.horizontal, CASpacing.s.value)
            .frame(width: 220, height: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.ca(.panel)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.ca(.border), lineWidth: 1))
            Button {
                editorRequest = ActionEditorRequest(draft: model.newDraft(contextID: contextFilter))
            } label: {
                Label("New action", systemImage: "plus")
            }
            .buttonStyle(.ca(.primary, size: .small))
            .disabled(model.contextOptions.isEmpty)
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
            .fixedSize(horizontal: true, vertical: false)
            SegmentedFilter(
                label: "Filter by trigger",
                selection: $triggerFilter,
                options: ActionTriggerFilter.allCases.map { SegmentOption($0, $0.title, tint: nil) }
            )
            Spacer(minLength: 0)
        }
    }

    // MARK: Cards

    private var cards: some View {
        let rows = model.filteredRows(contextID: contextFilter, trigger: triggerFilter, query: query)
        return Group {
            if model.rows.isEmpty {
                emptyState(model.contextOptions.isEmpty
                           ? "Add a context first, then add actions that run when you arrive or leave."
                           : "No actions yet. Add one to open apps, run scripts or change settings when a context changes.")
            } else if rows.isEmpty {
                emptyState("No actions match the filters.")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: CASpacing.s.value, alignment: .top)],
                          alignment: .leading, spacing: CASpacing.s.value) {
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
                .onChange(of: focusedCard) { _, id in
                    if let id { model.selectedID = id }
                }
            }
        }
    }

    private func emptyState(_ text: String) -> some View {
        VStack(spacing: CASpacing.s.value) {
            Image(systemName: MainPane.actions.systemImage)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Color.ca(.accent))
            Text(text)
                .foregroundStyle(Color.ca(.secondaryText))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CASpacing.xl.value)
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
        if let onDismiss {
            CAAlertBanner(result.isSuccess ? .success : .error, title: title, message: result.message,
                          actionTitle: "Dismiss", action: onDismiss)
        } else {
            CAAlertBanner(result.isSuccess ? .success : .error, title: title, message: result.message)
        }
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
            header
            HStack(alignment: .center, spacing: CASpacing.s.value) {
                ChipFlow(spacing: 6) {
                    ForEach(Array(row.chips.enumerated()), id: \.offset) { Chip($0.element) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("Enabled", isOn: $enabled)
                    .toggleStyle(.caSwitch)
                    .labelsHidden()
                    .accessibilityLabel("\(row.title) enabled")
            }
        }
        .cardChrome(enabled: row.enabled, isSelected: isSelected, isFocused: isFocused)
        .onTapGesture(count: 2) { onEdit() }
        .simultaneousGesture(TapGesture().onEnded { onSelect() })
        .focusable()
        .focused(focus, equals: row.id)
        .focusEffectDisabled()  // the 2 pt accent outline of the card is the visible focus indication
        .onKeyPress(.return) { onEdit(); return .handled }
        .onKeyPress(.delete) { onRemove(); return .handled }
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

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: row.systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(row.enabled ? tint : Color.ca(.secondaryText))
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(row.enabled ? tint.opacity(0.18) : Color.ca(.separator)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.ca(row.enabled ? .text : .secondaryText))
                    .lineLimit(1)
                (Text(row.contextName)
                    .fontWeight(.semibold)
                    .foregroundColor(row.enabled ? tint : Color.ca(.secondaryText))
                 + Text(String(row.subtitleText.dropFirst(row.contextName.count)))
                    .foregroundColor(Color.ca(.secondaryText)))
                    .font(.system(size: 12))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            TriggerBadge(when: row.when, enabled: row.enabled, text: row.badgeText)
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
        let highlighted = enabled && when == .arrival
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .heavy))
            Text(text)
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(Color.ca(highlighted ? .accentText : .secondaryText))
        .padding(.horizontal, CASpacing.xs.value)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.ca(highlighted ? .accentSoft : .panelSunken)))
        .overlay(Capsule().strokeBorder(Color.ca(highlighted ? .accentSoftBorder : .border), lineWidth: 1))
        .lineLimit(1)
        .fixedSize()
    }
}

/// One option of a `SegmentedFilter`; `tint` draws a colour dot before the title.
private struct SegmentOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    let tint: Color?
    var id: Value { value }

    init(_ value: Value, _ title: String, tint: Color?) {
        self.value = value
        self.title = title
        self.tint = tint
    }
}

/// Pill-shaped segmented control on the panel colour; the selected segment is raised (border colour) and bold.
/// Each segment is a button with the selected trait, so keyboard and VoiceOver work like any button.
private struct SegmentedFilter<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [SegmentOption<Value>]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let selected = option.value == selection
                Button { selection = option.value } label: {
                    HStack(spacing: 6) {
                        if let tint = option.tint {
                            Circle().fill(tint).frame(width: 8, height: 8)
                        }
                        Text(option.title)
                            .font(.system(size: 12, weight: selected ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.ca(selected ? .text : .secondaryText))
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? Color.ca(.border) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.ca(.panel)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.ca(.border), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
