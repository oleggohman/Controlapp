import SwiftUI
import ControlAppKit

/// The preference panes of the main window, in icon-rail order.
public enum MainPane: String, CaseIterable, Identifiable, Hashable, Sendable {
    case general, contexts, rules, actions, evidenceSources, advanced

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .general: "General"
        case .contexts: "Contexts"
        case .rules: "Rules"
        case .actions: "Actions"
        case .evidenceSources: "Evidence Sources"
        case .advanced: "Advanced"
        }
    }

    /// Short caption under the rail icon; the full title stays in the tooltip and accessibility label.
    public var railCaption: String {
        self == .evidenceSources ? "Sources" : title
    }

    public var subtitle: String {
        switch self {
        case .general: "How and when ControlApp switches contexts."
        case .contexts: "Places and situations, arranged as a tree."
        case .rules: "Evidence that points to a context, with a confidence."
        case .actions: "What happens when you arrive at or leave a context."
        case .evidenceSources: "What ControlApp may observe on this Mac."
        case .advanced: "Multiple active contexts and the event log."
        }
    }

    public var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .contexts: "square.stack.3d.up"
        case .rules: "checklist"
        case .actions: "bolt"
        case .evidenceSources: "antenna.radiowaves.left.and.right"
        case .advanced: "slider.horizontal.3"
        }
    }
}

/// 76 pt icon rail: app mark at the top, one `IconRailItem` per pane (the selected one on
/// accent-soft) and the compact app version at the bottom. Up/down arrows step through the panes
/// while the rail has keyboard focus; the selected item then shows a 2 pt accent outline.
struct IconRail: View {
    @Binding var selection: MainPane
    /// Compact app version (`AppVersion.currentCompact` in the app; fixed in snapshots).
    let versionText: String

    static let width: Double = 76

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: CASpacing.xs.value) {
            appMark
                .padding(.bottom, CASpacing.s.value)
            ForEach(MainPane.allCases) { pane in
                IconRailItem(
                    pane.title, caption: pane.railCaption, systemImage: pane.systemImage,
                    isSelected: pane == selection, showsFocus: isFocused && pane == selection
                ) {
                    select(pane)
                }
            }
            Spacer(minLength: CASpacing.m.value)
            Text(versionText)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.ca(.secondaryText))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize()
        }
        .padding(.top, CASpacing.xl.value)
        .padding(.bottom, CASpacing.m.value)
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.ca(.railBackground))
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.ca(.separator)).frame(width: 1)
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()  // the selected item's accent outline is the visible focus indication
        .onKeyPress(.upArrow) { step(by: -1) }
        .onKeyPress(.downArrow) { step(by: 1) }
    }

    private var appMark: some View {
        Image(systemName: MenuBarModel.iconSystemName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color.ca(.onPrimaryButton))
            .frame(width: 36, height: 36)
            .background(RoundedRectangle(cornerRadius: CAShapeSpec.fieldRadius, style: .continuous)
                .fill(Color.ca(.primaryButton)))
            .accessibilityLabel("ControlApp")
    }

    private func select(_ pane: MainPane) {
        withAnimation(.ca(.fast)) { selection = pane }
    }

    /// Moves the selection one pane up or down, stopping at the ends.
    private func step(by offset: Int) -> KeyPress.Result {
        let panes = MainPane.allCases
        guard let index = panes.firstIndex(of: selection) else { return .ignored }
        let target = min(max(index + offset, 0), panes.count - 1)
        guard target != index else { return .handled }
        select(panes[target])
        return .handled
    }
}
