import SwiftUI
import ControlPlaneKit

/// The actions table; add, edit, enable/disable, test and remove actions.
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

/// The pane's toolbar, banners and actions table without header or scrolling; rendered on its own by the
/// snapshot tool.
public struct ActionsPaneContent: View {
    @Bindable private var model: ActionEditorModel
    @State private var editorRequest: ActionEditorRequest?
    @State private var pendingRemoval: ActionRow?

    public init(model: ActionEditorModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CZSpacing.m.value) {
            toolbar
            if let result = model.testResult {
                ActionTestBanner(result: result) { model.testResult = nil }
            }
            if let error = model.errorMessage {
                CZAlertBanner(title: "Could not change the action", message: error,
                              actionTitle: "Dismiss") { model.errorMessage = nil }
            }
            tableCard
        }
        .sheet(item: $editorRequest) { request in
            ActionEditor(model: model, draft: request.draft) { editorRequest = nil }
        }
        .confirmationDialog(
            "Remove “\(pendingRemoval?.description ?? "")”?",
            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
            presenting: pendingRemoval
        ) { row in
            Button("Remove", role: .destructive) { model.remove(row.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This cannot be undone.")
        }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: CZSpacing.xs.value) {
            Button {
                editorRequest = ActionEditorRequest(draft: model.newDraft(contextID: nil))
            } label: {
                Label("Add action", systemImage: "plus")
            }
            .buttonStyle(.cz(.primary, size: .small))
            .disabled(model.contextOptions.isEmpty)
            Button("Edit") { edit(model.selectedID) }
                .buttonStyle(.cz(.inverted, size: .small))
                .disabled(model.selectedID == nil)
            Button("Remove") { confirmRemoval(model.selectedID) }
                .buttonStyle(.cz(.inverted, size: .small))
                .disabled(model.selectedID == nil)
            Spacer(minLength: CZSpacing.s.value)
            Button {
                test(model.selectedID)
            } label: {
                Label(model.isTesting ? "Testing…" : "Test action", systemImage: "play.fill")
            }
            .buttonStyle(.cz(.secondary, size: .small))
            .disabled(model.selectedID == nil || model.isTesting)
            .help("Run the selected action now")
        }
    }

    // MARK: Table

    private var tableCard: some View {
        let rows = model.rows
        return CZCard {
            VStack(alignment: .leading, spacing: 0) {
                ActionTableHeader()
                if rows.isEmpty {
                    emptyState
                }
                ForEach(rows) { row in
                    Rectangle()
                        .fill(Color.czBorder)
                        .frame(height: 1)
                    ActionRowView(
                        row: row,
                        isSelected: model.selectedID == row.id,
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

    private var emptyState: some View {
        VStack(spacing: CZSpacing.s.value) {
            Image(systemName: MainPane.actions.systemImage)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Color(CZColorToken.mediumBlue))
            Text(model.contextOptions.isEmpty
                 ? "Add a context first, then add actions that run when you arrive or leave."
                 : "No actions yet. Add one to open apps, run scripts or change settings when a context changes.")
                .foregroundStyle(Color.czSecondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CZSpacing.xl.value)
    }

    private func edit(_ actionID: UUID?) {
        guard let actionID, let draft = model.draft(for: actionID) else { return }
        editorRequest = ActionEditorRequest(draft: draft)
    }

    private func test(_ actionID: UUID?) {
        guard let actionID else { return }
        Task { await model.test(actionID: actionID) }
    }

    private func confirmRemoval(_ actionID: UUID?) {
        guard let actionID else { return }
        pendingRemoval = model.rows.first { $0.id == actionID }
    }
}

/// Success or failure of "Test action".
struct ActionTestBanner: View {
    let result: ActionTestResult
    var onDismiss: (() -> Void)?

    var body: some View {
        if let onDismiss {
            CZAlertBanner(result.isSuccess ? .success : .error, title: title, message: result.message,
                          actionTitle: "Dismiss", action: onDismiss)
        } else {
            CZAlertBanner(result.isSuccess ? .success : .error, title: title, message: result.message)
        }
    }

    private var title: String {
        result.isSuccess ? "Test succeeded" : "Test failed"
    }
}

/// Column widths shared by the header and the rows.
private enum ActionColumn {
    static let icon: Double = 28
    static let context: Double = 120
    static let when: Double = 104
    static let delay: Double = 76
    static let enabled: Double = 48
}

private struct ActionTableHeader: View {
    var body: some View {
        HStack(spacing: CZSpacing.s.value) {
            Color.clear.frame(width: ActionColumn.icon, height: 1)
            Text("ACTION").frame(maxWidth: .infinity, alignment: .leading)
            Text("CONTEXT").frame(width: ActionColumn.context, alignment: .leading)
            Text("WHEN").frame(width: ActionColumn.when, alignment: .leading)
            Text("DELAY").frame(width: ActionColumn.delay, alignment: .trailing)
            Text("ON").frame(width: ActionColumn.enabled, alignment: .center)
        }
        .font(.system(size: 10, weight: .semibold))
        .tracking(0.6)
        .foregroundStyle(Color.czSecondaryText)
        .padding(.horizontal, CZSpacing.xs.value)
        .padding(.vertical, CZSpacing.xs.value)
    }
}

/// One action: type icon, description with type, context, when badge, delay and enable switch.
private struct ActionRowView: View {
    let row: ActionRow
    let isSelected: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onTest: () -> Void
    let onRemove: () -> Void
    @Binding var enabled: Bool

    var body: some View {
        HStack(spacing: CZSpacing.s.value) {
            Image(systemName: row.systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(row.enabled ? CZColorToken.blue : .lightGray))
                .frame(width: ActionColumn.icon, height: ActionColumn.icon)
                .background(
                    RoundedRectangle(cornerRadius: CZRadius.xs.value, style: .continuous)
                        .fill(Color(CZColorToken.blue).opacity(0.12))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(row.description)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(row.enabled ? Color.czText : Color.czSecondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(row.typeTitle)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.czSecondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: CZSpacing.xs.value) {
                Circle()
                    .fill(row.contextColor.map { Color($0) } ?? Color.czCaption)
                    .frame(width: 10, height: 10)
                Text(row.contextName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.czText)
                    .lineLimit(1)
            }
            .frame(width: ActionColumn.context, alignment: .leading)
            WhenBadge(when: row.when, text: row.whenText)
                .frame(width: ActionColumn.when, alignment: .leading)
            Text(row.delayText)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(row.delay > 0 ? Color.czText : Color.czCaption)
                .frame(width: ActionColumn.delay, alignment: .trailing)
            Toggle("Enabled", isOn: $enabled)
                .toggleStyle(.czSwitch)
                .labelsHidden()
                .frame(width: ActionColumn.enabled)
        }
        .padding(.horizontal, CZSpacing.xs.value)
        .frame(minHeight: 52)
        .background(
            RoundedRectangle(cornerRadius: CZRadius.xs.value, style: .continuous)
                .fill(isSelected ? Color.czSelection.opacity(0.7) : .clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { onEdit() }
        .simultaneousGesture(TapGesture().onEnded { onSelect() })
        .contextMenu {
            Button("Edit…", action: onEdit)
            Button("Test action", action: onTest)
            Button(row.enabled ? "Disable" : "Enable") { enabled.toggle() }
            Divider()
            Button("Remove…", role: .destructive, action: onRemove)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(row.description), \(row.contextName), \(row.whenText), delay \(row.delayText)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Phase pill: arrival blue, departure purple, both pink.
private struct WhenBadge: View {
    let when: ActionWhen
    let text: String

    private var tint: CZColorToken {
        switch when {
        case .arrival: .blue
        case .departure: .purple
        case .both: .pink
        }
    }

    private var symbol: String {
        switch when {
        case .arrival: "arrow.down.right"
        case .departure: "arrow.up.right"
        case .both: "arrow.up.arrow.down"
        }
    }

    var body: some View {
        Label(text, systemImage: symbol)
            .labelStyle(.titleAndIcon)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color(tint))
            .padding(.horizontal, CZSpacing.xs.value)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color(tint).opacity(0.14)))
            .lineLimit(1)
            .fixedSize()
    }
}
