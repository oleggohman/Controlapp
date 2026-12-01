import SwiftUI
import ControlAppKit

/// The context tree with live confidence bars; add, edit, nest (drag and drop) and remove contexts.
public struct ContextsPane: View {
    @Bindable private var model: ContextOutlineModel

    public init(model: ContextOutlineModel) {
        self.model = model
    }

    public var body: some View {
        PaneContainer(.contexts) {
            ContextsPaneContent(model: model)
        }
    }
}

/// Sheet request for the context editor.
private struct EditorRequest: Identifiable {
    let id = UUID()
    let draft: ContextDraft
}

/// The pane's toolbar and outline card without header or scrolling; rendered on its own by the snapshot tool.
public struct ContextsPaneContent: View {
    @Bindable private var model: ContextOutlineModel
    @State private var editorRequest: EditorRequest?
    @FocusState private var focusedRow: UUID?
    @State private var pendingRemoval: ContextRemovalSummary?

    public init(model: ContextOutlineModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            toolbar
            if let error = model.errorMessage {
                CAAlertBanner(title: "Could not change the context", message: error,
                              actionTitle: "Dismiss") { model.errorMessage = nil }
            }
            outlineCard
        }
        .sheet(item: $editorRequest) { request in
            ContextEditor(model: model, draft: request.draft) { editorRequest = nil }
        }
        .confirmationDialog(
            pendingRemoval?.title ?? "",
            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
            presenting: pendingRemoval
        ) { summary in
            Button("Remove", role: .destructive) { model.remove(summary.contextID) }
            Button("Cancel", role: .cancel) {}
        } message: { summary in
            Text(summary.message)
        }
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: CASpacing.xs.value) {
            Button {
                editorRequest = EditorRequest(draft: model.newDraft(parentID: nil))
            } label: {
                Label("Add context", systemImage: "plus")
            }
            .buttonStyle(.ca(.primary, size: .small))
            Button {
                editorRequest = EditorRequest(draft: model.newDraft(parentID: model.selectedID))
            } label: {
                Label("Add child", systemImage: "arrow.turn.down.right")
            }
            .buttonStyle(.ca(.secondary, size: .small))
            .disabled(model.selectedID == nil)
            Button("Edit") { edit(model.selectedID) }
                .buttonStyle(.ca(.secondary, size: .small))
                .disabled(model.selectedID == nil)
            Button("Remove") { confirmRemoval(model.selectedID) }
                .buttonStyle(.ca(.secondary, size: .small, destructive: true))
                .disabled(model.selectedID == nil)
            Spacer(minLength: CASpacing.s.value)
        }
    }

    // MARK: Outline

    private var outlineCard: some View {
        let rows = model.rows
        let entries = Dictionary(
            model.ringEntries(limit: Int.max).visible.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let threshold = CARingSpec.percentText(model.coordinator.settings.minimumConfidence)
        return VStack(alignment: .leading, spacing: 0) {
            OutlineHeader(model: model)
            if rows.isEmpty {
                emptyState
            }
            ForEach(rows) { row in
                Rectangle()
                    .fill(Color.ca(.separator))
                    .frame(height: 1)
                if let entry = entries[row.id] {
                    ContextRowView(
                        row: row,
                        entry: entry,
                        isSelected: model.selectedID == row.id,
                        focus: $focusedRow,
                        model: model,
                        onEdit: { edit(row.id) },
                        onAddChild: { editorRequest = EditorRequest(draft: model.newDraft(parentID: row.id)) },
                        onRemove: { confirmRemoval(row.id) }
                    )
                }
            }
            if !rows.isEmpty {
                Text("A context switches on at \(threshold)% confidence. "
                    + "Drag a context onto another to nest it, or onto the column header to move it to the top level.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ca(.secondaryText))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, CASpacing.s.value)
                    .padding(.vertical, CASpacing.s.value)
            }
        }
        .padding(.vertical, CASpacing.xs.value)
        .editorPanel()
    }

    private var emptyState: some View {
        VStack(spacing: CASpacing.s.value) {
            Image(systemName: MainPane.contexts.systemImage)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Color.ca(.accent))
            Text("No contexts yet. Add one for each place or situation, such as Home or Work.")
                .foregroundStyle(Color.ca(.secondaryText))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CASpacing.xl.value)
    }

    private func edit(_ contextID: UUID?) {
        guard let contextID, let draft = model.draft(for: contextID) else { return }
        editorRequest = EditorRequest(draft: draft)
    }

    private func confirmRemoval(_ contextID: UUID?) {
        guard let contextID else { return }
        pendingRemoval = model.removalSummary(for: contextID)
    }
}

/// Column titles; also the drop target for moving a context to the top level.
private struct OutlineHeader: View {
    let model: ContextOutlineModel
    @State private var isTargeted = false

    var body: some View {
        HStack {
            Text("CONTEXT")
            Spacer()
            Text("STATUS")
                .frame(width: ContextRowView.statusWidth, alignment: .leading)
        }
        .font(.system(size: 10, weight: .bold))
        .tracking(0.6)
        .foregroundStyle(Color.ca(.secondaryText))
        .padding(.horizontal, CASpacing.s.value)
        .padding(.vertical, CASpacing.xs.value)
        .background(
            RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
                .fill(isTargeted ? Color.ca(.accentSoft) : .clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
                .strokeBorder(Color.ca(.accent), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .opacity(isTargeted ? 1 : 0)
        )
        .dropDestination(for: String.self) { items, _ in
            drop(items, onto: nil, model: model)
        } isTargeted: { targeted in
            isTargeted = targeted
        }
    }
}

/// One context: indent, confidence ring in the context tint, name and status text.
private struct ContextRowView: View {
    static let statusWidth: Double = 190

    let row: ContextOutlineRow
    let entry: ContextRingEntry
    let isSelected: Bool
    var focus: FocusState<UUID?>.Binding
    let model: ContextOutlineModel
    let onEdit: () -> Void
    let onAddChild: () -> Void
    let onRemove: () -> Void

    @State private var isTargeted = false

    private var isFocused: Bool { focus.wrappedValue == row.id }

    var body: some View {
        let highlighted = entry.state == .active || entry.state == .forced
        HStack(spacing: CASpacing.s.value) {
            HStack(spacing: CASpacing.s.value) {
                if row.depth > 0 {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.ca(.secondaryText))
                        .accessibilityHidden(true)
                }
                ConfidenceRing(value: entry.confidence, tint: Color.caTint(entry.iconColor),
                               size: 40, lineWidth: 4, accessibilityLabel: entry.accessibilityLabel)
                Text(row.name)
                    .font(.system(size: 14, weight: highlighted ? .bold : .semibold))
                    .foregroundStyle(Color.ca(.text))
                    .lineLimit(1)
            }
            .padding(.leading, row.indent)
            Spacer(minLength: CASpacing.s.value)
            Text(entry.statusText)
                .font(.system(size: 12))
                .foregroundStyle(Color.ca(highlighted ? .accentText : .secondaryText))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: Self.statusWidth, alignment: .leading)
        }
        .padding(.horizontal, CASpacing.s.value)
        .frame(minHeight: 52)
        .background(
            RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
                .fill(background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
                .strokeBorder(Color.ca(.accent),
                              style: StrokeStyle(lineWidth: isFocused ? 2 : 1, dash: isTargeted && !isFocused ? [4, 3] : []))
                .opacity(isFocused || isSelected || isTargeted ? 1 : 0)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { onEdit() }
        .simultaneousGesture(TapGesture().onEnded { model.selectedID = row.id })
        .focusable()
        .focused(focus, equals: row.id)
        .focusEffectDisabled()
        .onKeyPress(.return) { onEdit(); return .handled }
        .onKeyPress(.delete) { onRemove(); return .handled }
        .onChange(of: isFocused) { _, focused in
            if focused { model.selectedID = row.id }
        }
        .draggable(row.id.uuidString) {
            Text(row.name)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.ca(.text))
                .padding(.horizontal, CASpacing.s.value)
                .padding(.vertical, CASpacing.xs.value)
                .background(Capsule().fill(Color.ca(.panel)))
                .overlay(Capsule().strokeBorder(Color.ca(.border), lineWidth: 1))
        }
        .dropDestination(for: String.self) { items, _ in
            drop(items, onto: row.id, model: model)
        } isTargeted: { targeted in
            isTargeted = targeted
        }
        .contextMenu {
            Button("Edit…", action: onEdit)
            Button("Add child context…", action: onAddChild)
            Divider()
            Button("Remove…", role: .destructive, action: onRemove)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(entry.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var background: Color {
        if isTargeted || isSelected { return Color.ca(.accentSoft) }
        if entry.state == .active || entry.state == .forced { return Color.ca(.accentSoft).opacity(0.5) }
        return .clear
    }
}

/// Handles a dropped context ID; only valid (cycle-free) moves are performed.
@MainActor
private func drop(_ items: [String], onto parentID: UUID?, model: ContextOutlineModel) -> Bool {
    guard let text = items.first, let contextID = UUID(uuidString: text),
          model.canMove(contextID, to: parentID) else { return false }
    return model.move(contextID, to: parentID)
}

extension Color {
    /// Selected / drop-target row fill.
    static let caSelection = Color.ca(light: .lightestBlue, dark: .mutedBlue)
}
