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
            .buttonStyle(.ca(.inverted, size: .small))
            .disabled(model.selectedID == nil)
            Button("Edit") { edit(model.selectedID) }
                .buttonStyle(.ca(.inverted, size: .small))
                .disabled(model.selectedID == nil)
            Button("Remove") { confirmRemoval(model.selectedID) }
                .buttonStyle(.ca(.inverted, size: .small))
                .disabled(model.selectedID == nil)
            Spacer(minLength: CASpacing.s.value)
        }
    }

    // MARK: Outline

    private var outlineCard: some View {
        let rows = model.rows
        let threshold = model.coordinator.settings.minimumConfidence
        return CACard {
            VStack(alignment: .leading, spacing: 0) {
                OutlineHeader(model: model)
                if rows.isEmpty {
                    emptyState
                }
                ForEach(rows) { row in
                    Rectangle()
                        .fill(Color.caBorder)
                        .frame(height: 1)
                    ContextRowView(
                        row: row,
                        threshold: threshold,
                        isSelected: model.selectedID == row.id,
                        model: model,
                        onEdit: { edit(row.id) },
                        onAddChild: { editorRequest = EditorRequest(draft: model.newDraft(parentID: row.id)) },
                        onRemove: { confirmRemoval(row.id) }
                    )
                }
                if !rows.isEmpty {
                    Text("Drag a context onto another to nest it, or onto the column header to move it to the top level. "
                        + "The mark on each bar is the confidence threshold.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.caCaption)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, CASpacing.s.value)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: CASpacing.s.value) {
            Image(systemName: MainPane.contexts.systemImage)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Color(CAColorToken.mediumBlue))
            Text("No contexts yet. Add one for each place or situation, such as Home or Work.")
                .foregroundStyle(Color.caSecondaryText)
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
            Text("CONFIDENCE")
                .frame(width: ContextRowView.barWidth + ContextRowView.percentWidth + CASpacing.xs.value,
                       alignment: .leading)
        }
        .font(.system(size: 10, weight: .semibold))
        .tracking(0.6)
        .foregroundStyle(Color.caSecondaryText)
        .padding(.horizontal, CASpacing.xs.value)
        .padding(.vertical, CASpacing.xs.value)
        .background(
            RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
                .fill(isTargeted ? Color.caSelection : .clear)
        )
        .dropDestination(for: String.self) { items, _ in
            drop(items, onto: nil, model: model)
        } isTargeted: { targeted in
            isTargeted = targeted
        }
    }
}

/// One context: indent, colour dot, name, state badges and confidence bar.
private struct ContextRowView: View {
    static let barWidth: Double = 160
    static let percentWidth: Double = 40

    let row: ContextOutlineRow
    let threshold: Double
    let isSelected: Bool
    let model: ContextOutlineModel
    let onEdit: () -> Void
    let onAddChild: () -> Void
    let onRemove: () -> Void

    @State private var isTargeted = false

    var body: some View {
        HStack(spacing: CASpacing.xs.value) {
            HStack(spacing: CASpacing.xs.value) {
                if row.depth > 0 {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.caCaption)
                }
                Circle()
                    .fill(Color(row.iconColor))
                    .frame(width: 12, height: 12)
                    .overlay(Circle().strokeBorder(Color.caBorder, lineWidth: 1))
                Text(row.name)
                    .font(.system(size: 14, weight: row.isActive ? .semibold : .medium))
                    .foregroundStyle(Color.caText)
                    .lineLimit(1)
                if row.isActive {
                    Badge(text: row.isForced ? "Active · forced" : "Active", tint: .blue)
                }
            }
            .padding(.leading, row.indent)
            Spacer(minLength: CASpacing.s.value)
            ConfidenceBar(value: row.confidence, threshold: threshold, highlighted: row.isActive)
                .frame(width: Self.barWidth, height: 8)
            Text(row.confidenceText)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(row.isActive ? Color(CAColorToken.blue) : Color.caSecondaryText)
                .frame(width: Self.percentWidth, alignment: .trailing)
        }
        .padding(.horizontal, CASpacing.xs.value)
        .frame(minHeight: 44)
        .background(
            RoundedRectangle(cornerRadius: CARadius.xs.value, style: .continuous)
                .fill(background)
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { onEdit() }
        .simultaneousGesture(TapGesture().onEnded { model.selectedID = row.id })
        .draggable(row.id.uuidString) {
            Text(row.name)
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, CASpacing.s.value)
                .padding(.vertical, CASpacing.xs.value)
                .background(Capsule().fill(Color.caSurface))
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
        .accessibilityValue("Confidence \(row.confidenceText)\(row.isActive ? ", active" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var background: Color {
        if isTargeted { return .caSelection }
        if isSelected { return .caSelection.opacity(0.7) }
        if row.isActive { return Color(CAColorToken.blue).opacity(0.08) }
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

/// Horizontal bar: track, value fill and a tick at the switching threshold.
private struct ConfidenceBar: View {
    let value: Double
    let threshold: Double
    let highlighted: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let fraction = value.isFinite ? min(max(value, 0), 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.caBorder)
                Capsule()
                    .fill(Color(fraction >= threshold ? CAColorToken.blue : CAColorToken.mediumBlue))
                    .frame(width: width * fraction)
                    .opacity(fraction > 0 ? 1 : 0)
                Rectangle()
                    .fill(highlighted ? Color(CAColorToken.darkBlue) : Color(CAColorToken.mediumGray))
                    .frame(width: 2, height: proxy.size.height + 6)
                    .offset(x: width * min(max(threshold, 0), 1) - 1)
            }
            .frame(height: proxy.size.height)
        }
        .animation(.ca(.normal), value: value)
        .accessibilityHidden(true)
    }
}

/// Small rounded label, e.g. "Active".
private struct Badge: View {
    let text: String
    let tint: CAColorToken

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color(tint))
            .padding(.horizontal, CASpacing.xs.value)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color(tint).opacity(0.15)))
    }
}

extension Color {
    /// Selected / drop-target row fill.
    static let caSelection = Color.ca(light: .lightestBlue, dark: .mutedBlue)
}
