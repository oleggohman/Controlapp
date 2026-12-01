import AppKit
import SwiftUI
import ControlAppKit

/// The rules as cards with live match status; add, edit, enable/disable, negate and remove rules.
public struct RulesPane: View {
    @Bindable private var model: RuleEditorModel
    private let outline: ContextOutlineModel
    private let onShowContexts: () -> Void

    public init(model: RuleEditorModel, outline: ContextOutlineModel, onShowContexts: @escaping () -> Void) {
        self.model = model
        self.outline = outline
        self.onShowContexts = onShowContexts
    }

    public var body: some View {
        PaneContainer(.rules) {
            RulesPaneContent(model: model, outline: outline, onShowContexts: onShowContexts)
        }
    }
}

/// Sheet request for the rule editor.
private struct RuleEditorRequest: Identifiable {
    let id = UUID()
    let draft: RuleDraft
}

/// Number of context rings in the strip before the "+N" button.
private let ringStripLimit = 6

/// The pane's toolbar, context ring strip, source alerts and rule cards without header or scrolling;
/// rendered on its own by the snapshot tool.
public struct RulesPaneContent: View {
    @Bindable private var model: RuleEditorModel
    private let outline: ContextOutlineModel
    private let onShowContexts: () -> Void
    @State private var editorRequest: RuleEditorRequest?
    @State private var pendingRemoval: RuleRow?
    @State private var query = ""
    @FocusState private var focusedCard: UUID?

    public init(model: RuleEditorModel, outline: ContextOutlineModel, onShowContexts: @escaping () -> Void) {
        self.model = model
        self.outline = outline
        self.onShowContexts = onShowContexts
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.m.value) {
            toolbar
            ringStrip
            ForEach(model.alerts, id: \.self) { alert in
                SourceAlertBanner(alert: alert)
            }
            if let error = model.errorMessage {
                CAAlertBanner(title: "Could not change the rule", message: error,
                              actionTitle: "Dismiss") { model.errorMessage = nil }
            }
            cards
        }
        .sheet(item: $editorRequest) { request in
            RuleEditor(model: model, draft: request.draft) { editorRequest = nil }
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
                TextField("Search rules", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Color.ca(.text))
                    .accessibilityLabel("Search rules")
            }
            .padding(.horizontal, CASpacing.s.value)
            .frame(width: 220, height: 34)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.ca(.panel)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.ca(.border), lineWidth: 1))
            Button {
                editorRequest = RuleEditorRequest(draft: model.newDraft(contextID: nil))
            } label: {
                Label("New rule", systemImage: "plus")
            }
            .buttonStyle(.ca(.primary, size: .small))
            .disabled(model.contextOptions.isEmpty)
        }
    }

    // MARK: Ring strip

    @ViewBuilder
    private var ringStrip: some View {
        let entries = outline.ringEntries(limit: ringStripLimit)
        if !entries.visible.isEmpty {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: CASpacing.s.value), count: 3),
                      spacing: CASpacing.s.value) {
                ForEach(entries.visible) { RingCard(entry: $0) }
            }
            if !entries.overflow.isEmpty {
                Button("+\(entries.overflow.count) more contexts", action: onShowContexts)
                    .buttonStyle(.ca(.secondary, size: .small))
                    .help("Show all contexts")
            }
        }
    }

    // MARK: Cards

    private var cards: some View {
        let rows = model.filteredRows(query: query)
        return Group {
            if model.rows.isEmpty {
                emptyState(model.contextOptions.isEmpty
                           ? "Add a context first, then add rules that point to it."
                           : "No rules yet. Add one for each piece of evidence, such as a Wi-Fi network or a monitor.")
            } else if rows.isEmpty {
                emptyState("No rules match “\(query)”.")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: CASpacing.s.value, alignment: .top)],
                          alignment: .leading, spacing: CASpacing.s.value) {
                    ForEach(rows) { row in
                        RuleCard(
                            row: row,
                            isSelected: model.selectedID == row.id,
                            focus: $focusedCard,
                            onSelect: { model.selectedID = row.id },
                            onEdit: { edit(row.id) },
                            onRemove: { pendingRemoval = row },
                            enabled: Binding(get: { row.enabled }, set: { model.setEnabled($0, for: row.id) }),
                            negate: Binding(get: { row.negate }, set: { model.setNegate($0, for: row.id) })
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
            Image(systemName: MainPane.rules.systemImage)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Color.ca(.accent))
            Text(text)
                .foregroundStyle(Color.ca(.secondaryText))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CASpacing.xl.value)
    }

    private func edit(_ ruleID: UUID?) {
        guard let ruleID, let draft = model.draft(for: ruleID) else { return }
        editorRequest = RuleEditorRequest(draft: draft)
    }
}

/// One context of the strip: confidence ring, name and status line; the active context is highlighted.
private struct RingCard: View {
    let entry: ContextRingEntry

    var body: some View {
        let highlighted = entry.state == .active || entry.state == .forced
        HStack(spacing: CASpacing.s.value) {
            ConfidenceRing(value: entry.confidence, tint: Color.caTint(entry.iconColor),
                           spec: .mainStrip, accessibilityLabel: entry.accessibilityLabel)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.ca(.text))
                    .lineLimit(1)
                Text(entry.statusText)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ca(highlighted ? .accentText : .secondaryText))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, CASpacing.s.value)
        .padding(.vertical, CASpacing.xs.value)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(Color.ca(highlighted ? .accentSoft : .panel)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.ca(highlighted ? .accentSoftBorder : .border), lineWidth: 1))
    }
}

/// One rule as a card: type tile, title with target, status badge, object chips, confidence bar and
/// enable switch. Click selects, double-click or Return edits, Delete removes.
private struct RuleCard: View {
    let row: RuleRow
    let isSelected: Bool
    var focus: FocusState<UUID?>.Binding
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void
    @Binding var enabled: Bool
    @Binding var negate: Bool

    private var isFocused: Bool { focus.wrappedValue == row.id }

    private var tint: Color {
        row.matchState == .matching ? row.contextColor.map { Color.caTint($0) } ?? Color.ca(.accent) : Color.ca(.switchOff)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.s.value) {
            header
            if !row.chips.isEmpty {
                ChipFlow(spacing: 6) {
                    ForEach(Array(row.chips.enumerated()), id: \.offset) { Chip($0.element) }
                }
            }
            HStack(spacing: CASpacing.s.value) {
                ConfidenceBar(value: row.confidence, tint: tint)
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
        .focusEffectDisabled()  // the 2 pt accent outline above is the visible focus indication
        .onKeyPress(.return) { onEdit(); return .handled }
        .onKeyPress(.delete) { onRemove(); return .handled }
        .contextMenu {
            Button("Edit…", action: onEdit)
            Button(row.negate ? "Match when present" : "Negate") { negate.toggle() }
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
                .foregroundStyle(row.matchState == .matching ? tint : Color.ca(.secondaryText))
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(row.matchState == .matching ? tint.opacity(0.18) : Color.ca(.separator)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: CASpacing.xxs.value) {
                    if row.alert != nil {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.ca(.warningLink))
                    }
                    Text(row.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.ca(row.enabled ? .text : .secondaryText))
                        .lineLimit(1)
                }
                Text(row.subtitleText)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ca(.secondaryText))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StatusBadge(state: row.matchState, text: row.statusBadge)
        }
    }
}

extension View {
    /// Card look shared by the rule and action cards: panel fill (panelSunken and a dashed border when
    /// disabled), 1 pt accent outline when selected, 2 pt when focused.
    func cardChrome(enabled: Bool, isSelected: Bool, isFocused: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return padding(.horizontal, 15)
            .padding(.vertical, 13)
            .background(shape.fill(Color.ca(enabled ? .panel : .panelSunken)))
            .overlay(
                shape.strokeBorder(
                    isFocused || isSelected ? Color.ca(.accent) : Color.ca(.border),
                    style: StrokeStyle(lineWidth: isFocused ? 2 : 1,
                                       dash: enabled || isSelected || isFocused ? [] : [4, 3])
                )
            )
            .contentShape(shape)
    }
}

/// Pill with the match state: shape glyph plus text (never colour alone); matching uses accent colours.
struct StatusBadge: View {
    let state: RuleMatchState
    let text: String

    var body: some View {
        let matching = state == .matching
        HStack(spacing: 5) {
            StatusDot(state: state, size: 8)
            Text(text)
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(Color.ca(matching ? .accentText : .secondaryText))
        .padding(.horizontal, CASpacing.xs.value)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.ca(matching ? .accentSoft : .panelSunken)))
        .overlay(Capsule().strokeBorder(Color.ca(matching ? .accentSoftBorder : .border), lineWidth: 1))
    }
}

/// Thin confidence bar: the filled part is `value` of the width.
private struct ConfidenceBar: View {
    let value: Double
    let tint: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.ca(.ringTrack))
                Capsule().fill(tint).frame(width: proxy.size.width * CARingSpec.clamped(value))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

/// Left-to-right layout that wraps its children onto new lines. A child wider than the row is offered the
/// row's width (a chip then truncates its text) so nothing overflows the card.
struct ChipFlow: Layout {
    var spacing: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let placed = arrange(width: bounds.width, subviews: subviews)
        for (subview, frame) in zip(subviews, placed.frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: Double, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x = 0.0, y = 0.0, lineHeight = 0.0, maxX = 0.0
        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let size = ideal.width > width ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return (CGSize(width: maxX, height: y + lineHeight), frames)
    }
}

/// Warning banner for a source whose rules are ignored; unauthorized sources link to System Settings.
struct SourceAlertBanner: View {
    let alert: RuleSourceAlert

    var body: some View {
        if case .unauthorized = alert {
            CAAlertBanner(.warning, title: alert.title, message: alert.message,
                          actionTitle: "Open System Settings") {
                NSWorkspace.shared.open(EvidenceSourcesModel.locationServicesSettingsURL)
            }
        } else {
            CAAlertBanner(.warning, title: alert.title, message: alert.message)
        }
    }
}
