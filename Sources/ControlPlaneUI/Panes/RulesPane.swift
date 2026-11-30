import AppKit
import SwiftUI
import ControlPlaneKit

/// The rules table with live match status; add, edit, enable/disable, negate and remove rules.
public struct RulesPane: View {
    @Bindable private var model: RuleEditorModel

    public init(model: RuleEditorModel) {
        self.model = model
    }

    public var body: some View {
        PaneContainer(.rules) {
            RulesPaneContent(model: model)
        }
    }
}

/// Sheet request for the rule editor.
private struct RuleEditorRequest: Identifiable {
    let id = UUID()
    let draft: RuleDraft
}

/// The pane's toolbar, source alerts and rules table without header or scrolling; rendered on its own by
/// the snapshot tool.
public struct RulesPaneContent: View {
    @Bindable private var model: RuleEditorModel
    @State private var editorRequest: RuleEditorRequest?
    @State private var pendingRemoval: RuleRow?

    public init(model: RuleEditorModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CZSpacing.m.value) {
            toolbar
            ForEach(model.alerts, id: \.self) { alert in
                SourceAlertBanner(alert: alert)
            }
            if let error = model.errorMessage {
                CZAlertBanner(title: "Could not change the rule", message: error,
                              actionTitle: "Dismiss") { model.errorMessage = nil }
            }
            tableCard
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
        HStack(spacing: CZSpacing.xs.value) {
            Button {
                editorRequest = RuleEditorRequest(draft: model.newDraft(contextID: nil))
            } label: {
                Label("Add rule", systemImage: "plus")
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
        }
    }

    // MARK: Table

    private var tableCard: some View {
        let rows = model.rows
        return CZCard {
            VStack(alignment: .leading, spacing: 0) {
                RuleTableHeader()
                if rows.isEmpty {
                    emptyState
                }
                ForEach(rows) { row in
                    Rectangle()
                        .fill(Color.czBorder)
                        .frame(height: 1)
                    RuleRowView(
                        row: row,
                        isSelected: model.selectedID == row.id,
                        onSelect: { model.selectedID = row.id },
                        onEdit: { edit(row.id) },
                        onRemove: { pendingRemoval = row },
                        enabled: Binding(get: { row.enabled }, set: { model.setEnabled($0, for: row.id) }),
                        negate: Binding(get: { row.negate }, set: { model.setNegate($0, for: row.id) })
                    )
                }
                if !rows.isEmpty {
                    StatusLegend()
                        .padding(.top, CZSpacing.s.value)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: CZSpacing.s.value) {
            Image(systemName: MainPane.rules.systemImage)
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Color(CZColorToken.mediumBlue))
            Text(model.contextOptions.isEmpty
                 ? "Add a context first, then add rules that point to it."
                 : "No rules yet. Add one for each piece of evidence, such as a Wi-Fi network or a monitor.")
                .foregroundStyle(Color.czSecondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, CZSpacing.xl.value)
    }

    private func edit(_ ruleID: UUID?) {
        guard let ruleID, let draft = model.draft(for: ruleID) else { return }
        editorRequest = RuleEditorRequest(draft: draft)
    }

    private func confirmRemoval(_ ruleID: UUID?) {
        guard let ruleID else { return }
        pendingRemoval = model.rows.first { $0.id == ruleID }
    }
}

/// Column widths shared by the header and the rows.
private enum RuleColumn {
    static let status: Double = 16
    static let context: Double = 130
    static let confidence: Double = 90
    static let negate: Double = 56
    static let enabled: Double = 48
}

private struct RuleTableHeader: View {
    var body: some View {
        HStack(spacing: CZSpacing.s.value) {
            Color.clear.frame(width: RuleColumn.status, height: 1)
            Text("RULE").frame(maxWidth: .infinity, alignment: .leading)
            Text("CONTEXT").frame(width: RuleColumn.context, alignment: .leading)
            Text("CONFIDENCE").frame(width: RuleColumn.confidence, alignment: .trailing)
            Text("NEGATE").frame(width: RuleColumn.negate, alignment: .center)
            Text("ON").frame(width: RuleColumn.enabled, alignment: .center)
        }
        .font(.system(size: 10, weight: .semibold))
        .tracking(0.6)
        .foregroundStyle(Color.czSecondaryText)
        .padding(.horizontal, CZSpacing.xs.value)
        .padding(.vertical, CZSpacing.xs.value)
    }
}

/// One rule: status dot, description with type, context, confidence, negate checkbox and enable switch.
private struct RuleRowView: View {
    let row: RuleRow
    let isSelected: Bool
    let onSelect: () -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void
    @Binding var enabled: Bool
    @Binding var negate: Bool

    var body: some View {
        HStack(spacing: CZSpacing.s.value) {
            MatchDot(state: row.matchState)
                .frame(width: RuleColumn.status)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.description)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(row.enabled ? Color.czText : Color.czSecondaryText)
                    .lineLimit(1)
                HStack(spacing: CZSpacing.xxs.value) {
                    if row.alert != nil {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color(CZColorToken.orange))
                    }
                    Text(row.typeTitle)
                }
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
            .frame(width: RuleColumn.context, alignment: .leading)
            Text(row.confidenceText)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.czSecondaryText)
                .frame(width: RuleColumn.confidence, alignment: .trailing)
            Toggle("Negate", isOn: $negate)
                .toggleStyle(.checkbox)
                .labelsHidden()
                .help("Match when the evidence is absent")
                .frame(width: RuleColumn.negate)
            Toggle("Enabled", isOn: $enabled)
                .toggleStyle(.czSwitch)
                .labelsHidden()
                // With a hidden label the switch would grow vertically; pin it to the track height.
                .frame(width: RuleColumn.enabled, height: 24)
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
            Button(row.enabled ? "Disable" : "Enable") { enabled.toggle() }
            Divider()
            Button("Remove…", role: .destructive, action: onRemove)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(row.description), \(row.contextName), \(row.confidenceText), \(MatchDot.title(row.matchState))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Live match state: filled blue = matching, gray ring = not matching, orange = unknown, dashed = disabled.
private struct MatchDot: View {
    let state: RuleMatchState

    static func title(_ state: RuleMatchState) -> String {
        switch state {
        case .matching: "Matching"
        case .notMatching: "Not matching"
        case .unknown: "Unknown"
        case .disabled: "Disabled"
        }
    }

    var body: some View {
        ZStack {
            switch state {
            case .matching:
                Circle().fill(Color(CZColorToken.blue))
            case .notMatching:
                Circle().strokeBorder(Color(CZColorToken.lightGray), lineWidth: 2)
            case .unknown:
                Circle().fill(Color(CZColorToken.orange))
            case .disabled:
                Circle().strokeBorder(Color.czCaption, style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
            }
        }
        .frame(width: 10, height: 10)
        .help(Self.title(state))
    }
}

private struct StatusLegend: View {
    var body: some View {
        HStack(spacing: CZSpacing.m.value) {
            ForEach([RuleMatchState.matching, .notMatching, .unknown, .disabled], id: \.self) { state in
                HStack(spacing: CZSpacing.xxs.value) {
                    MatchDot(state: state)
                    Text(MatchDot.title(state))
                }
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
        .foregroundStyle(Color.czCaption)
    }
}

/// Warning banner for a source whose rules are ignored; unauthorized sources link to System Settings.
struct SourceAlertBanner: View {
    let alert: RuleSourceAlert

    var body: some View {
        if case .unauthorized = alert {
            CZAlertBanner(.warning, title: alert.title, message: alert.message,
                          actionTitle: "Open System Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                    NSWorkspace.shared.open(url)
                }
            }
        } else {
            CZAlertBanner(.warning, title: alert.title, message: alert.message)
        }
    }
}
