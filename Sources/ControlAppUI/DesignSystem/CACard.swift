import SwiftUI
import ControlAppKit

/// ControlApp card: panel fill, 2 pt border, radius 20, padding 32, optional title.
public struct CACard<Content: View>: View {
    private let title: String?
    private let content: Content

    public init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: CACardSpec.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: CASpacing.s.value) {
            if let title {
                Text(title)
                    .font(.system(size: CACardSpec.titleSize, weight: .semibold))
                    .foregroundStyle(Color.ca(.text))
            }
            content
                .font(.system(size: CACardSpec.bodySize, weight: .medium))
        }
        .padding(CACardSpec.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(CACardSpec.background.shapeStyle))
        .overlay(shape.strokeBorder(CACardSpec.border.shapeStyle, lineWidth: CACardSpec.borderWidth))
    }
}

/// Severity of a `CAAlertBanner`.
public enum CAAlertKind: Sendable {
    case error, warning, success

    var background: CAPaint {
        switch self {
        case .error: CAAlertSpec.background
        case .warning: .role(.warningBackground)
        case .success: .role(.accentSoft)
        }
    }

    var icon: CAPaint {
        switch self {
        case .error: CAAlertSpec.icon
        case .warning: .role(.warningLink)
        case .success: .role(.accent)
        }
    }

    var text: CATheme.Role {
        self == .warning ? .warningText : .text
    }

    var symbol: String {
        switch self {
        case .error: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .success: "checkmark.circle.fill"
        }
    }
}

/// ControlApp error / alert banner: danger tint at 12 % (warning and success roles for the others), radius 16, padding 24, 12 pt text,
/// with an optional action (e.g. "Grant access").
public struct CAAlertBanner: View {
    private let kind: CAAlertKind
    private let title: String
    private let message: String?
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(
        _ kind: CAAlertKind = .error,
        title: String,
        message: String? = nil,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.kind = kind
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        HStack(alignment: .top, spacing: CASpacing.s.value) {
            Image(systemName: kind.symbol)
                .font(.system(size: CAAlertSpec.fontSize + 4))
                .foregroundStyle(kind.icon.shapeStyle)
            VStack(alignment: .leading, spacing: CASpacing.xxs.value) {
                Text(title).fontWeight(.semibold)
                if let message {
                    Text(message).foregroundStyle(kind == .warning ? Color.ca(.warningText) : Color.ca(.secondaryText))
                }
            }
            .font(.system(size: CAAlertSpec.fontSize))
            .foregroundStyle(Color.ca(kind.text))
            .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.ca(.secondary, size: .small))
            }
        }
        .padding(CAAlertSpec.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CAAlertSpec.cornerRadius, style: .continuous)
                .fill(kind.background.shapeStyle)
        )
        .accessibilityElement(children: .combine)
    }
}
