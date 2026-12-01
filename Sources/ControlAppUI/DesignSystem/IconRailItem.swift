import SwiftUI
import ControlAppKit

/// One item of the 76 pt icon rail: SF Symbol in a 44 x 44 hit target with a small caption.
/// The selected item sits on accent-soft with an accent-soft border. `caption` (default: the title)
/// is the visible label; the tooltip and the accessibility label always use the full title. `showsFocus`
/// draws a 2 pt accent outline: the rail's keyboard focus indication on its selected item.
public struct IconRailItem: View {
    private let title: String
    private let caption: String
    private let systemImage: String
    private let isSelected: Bool
    private let showsFocus: Bool
    private let action: () -> Void

    @Environment(\.caPreviewInteraction) private var previewInteraction
    @State private var isHovered = false

    public init(
        _ title: String, caption: String? = nil, systemImage: String, isSelected: Bool, showsFocus: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.caption = caption ?? title
        self.systemImage = systemImage
        self.isSelected = isSelected
        self.showsFocus = showsFocus
        self.action = action
    }

    private var hovered: Bool { isHovered || previewInteraction }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: CAShapeSpec.fieldRadius, style: .continuous)
        Button(action: action) {
            VStack(spacing: CASpacing.xxs.value) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.ca(.accentText) : Color.ca(.secondaryText))
                    .frame(width: 44, height: 44)
                    .background(shape.fill(fill))
                    .overlay(shape.strokeBorder(border, lineWidth: showsFocus ? 2 : 1))
                Text(caption)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.ca(.accentText) : Color.ca(.secondaryText))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(width: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.ca(.fast), value: hovered)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var border: Color {
        if showsFocus { return Color.ca(.accent) }
        return isSelected ? Color.ca(.accentSoftBorder) : .clear
    }

    private var fill: Color {
        if isSelected { return Color.ca(.accentSoft) }
        return hovered ? Color.ca(.panelSunken) : .clear
    }
}
