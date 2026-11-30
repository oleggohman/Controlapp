import SwiftUI
import ControlAppKit

/// The preference panes of the main window, in sidebar order.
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

/// Dark-blue navigation column: app title, one item per pane (the selected one as a blue pill)
/// and the active contexts at the bottom, followed by the app version.
struct Sidebar: View {
    @Binding var selection: MainPane
    let coordinator: ControlAppCoordinator
    /// App version label (`AppVersion.current` in the app; fixed in snapshots).
    let versionText: String

    static let width: Double = 240

    var body: some View {
        VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
            header
                .padding(.bottom, CASpacing.m.value)
            ForEach(MainPane.allCases) { pane in
                SidebarItem(pane: pane, isSelected: pane == selection) {
                    withAnimation(.ca(.fast)) { selection = pane }
                }
            }
            Spacer(minLength: CASpacing.m.value)
            activeContexts
            Text(versionText)
                .font(.system(size: 12))
                .foregroundStyle(Color(CAColorToken.mediumBlue))
                .lineLimit(1)
                .padding(.horizontal, CASpacing.xs.value)
                .padding(.top, CASpacing.xs.value)
        }
        .padding(.horizontal, CASpacing.s.value)
        .padding(.top, CASpacing.xl.value)
        .padding(.bottom, CASpacing.m.value)
        .frame(width: Self.width, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.caBrandSurface)
    }

    private var header: some View {
        HStack(spacing: CASpacing.xs.value) {
            Image(systemName: "switch.2")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color(CAColorToken.white))
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color(CAColorToken.blue)))
            Text("ControlApp")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color(CAColorToken.white))
        }
        .padding(.horizontal, CASpacing.xs.value)
    }

    private var activeContexts: some View {
        let active = coordinator.tree.contexts.filter { coordinator.activeContextIDs.contains($0.id) }
        return VStack(alignment: .leading, spacing: CASpacing.xs.value) {
            Text("ACTIVE CONTEXT")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Color(CAColorToken.mediumBlue))
            if active.isEmpty {
                Text("None")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(CAColorToken.lightBlue))
            }
            ForEach(active) { context in
                HStack(spacing: CASpacing.xs.value) {
                    Circle()
                        .fill(Color(context.iconColor))
                        .frame(width: 8, height: 8)
                    Text(context.name)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(CAColorToken.white))
                }
            }
            if !coordinator.settings.enableSwitching {
                Text("Switching is off")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(CAColorToken.orange))
            }
        }
        .padding(CASpacing.s.value)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CARadius.s.value, style: .continuous)
                .fill(Color(CAColorToken.mutedBlue).opacity(0.5))
        )
    }
}

/// One navigation row; blue pill when selected, faint highlight on hover.
private struct SidebarItem: View {
    let pane: MainPane
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var fill: Color {
        if isSelected { return Color(CAColorToken.blue) }
        if isHovered { return Color(CAColorToken.white).opacity(0.08) }
        return .clear
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: CASpacing.xs.value) {
                Image(systemName: pane.systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 20)
                Text(pane.title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? Color(CAColorToken.white) : Color(CAColorToken.lightBlue))
            .padding(.horizontal, CASpacing.s.value)
            .frame(height: 40)
            .background(Capsule().fill(fill))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.ca(.fast), value: isHovered)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
