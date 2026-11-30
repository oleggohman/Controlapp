import SwiftUI
import ControlPlaneKit

/// CloudZone card: 2 pt border, radius 20, padding 32, optional title.
public struct CZCard<Content: View>: View {
    private let title: String?
    private let content: Content

    public init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: CZCardSpec.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: CZSpacing.s.value) {
            if let title {
                Text(title)
                    .font(.system(size: CZCardSpec.titleSize, weight: .semibold))
                    .foregroundStyle(Color.czText)
            }
            content
                .font(.system(size: CZCardSpec.bodySize, weight: .medium))
        }
        .padding(CZCardSpec.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Color.czSurface))
        .overlay(shape.strokeBorder(Color.czBorder, lineWidth: CZCardSpec.borderWidth))
    }
}

/// Severity of a `CZAlertBanner`.
public enum CZAlertKind: Sendable {
    case error, warning, success

    var tint: CZColorToken {
        switch self {
        case .error: .red
        case .warning: .orange
        case .success: .blue
        }
    }

    var symbol: String {
        switch self {
        case .error: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .success: "checkmark.circle.fill"
        }
    }
}

/// CloudZone error / alert banner: red tint at 20 %, radius 16, padding 24, 12 pt text,
/// with an optional action (e.g. "Grant access").
public struct CZAlertBanner: View {
    private let kind: CZAlertKind
    private let title: String
    private let message: String?
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(
        _ kind: CZAlertKind = .error,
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
        let background: CZPaint = kind == .error ? CZAlertSpec.background : .tinted(kind.tint, opacity: 0.2)
        HStack(alignment: .top, spacing: CZSpacing.s.value) {
            Image(systemName: kind.symbol)
                .font(.system(size: CZAlertSpec.fontSize + 4))
                .foregroundStyle(Color(kind.tint))
            VStack(alignment: .leading, spacing: CZSpacing.xxs.value) {
                Text(title).fontWeight(.semibold)
                if let message {
                    Text(message).foregroundStyle(Color.czSecondaryText)
                }
            }
            .font(.system(size: CZAlertSpec.fontSize))
            .foregroundStyle(Color.czText)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.cz(.secondary, size: .small))
            }
        }
        .padding(CZAlertSpec.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: CZAlertSpec.cornerRadius, style: .continuous)
                .fill(background.shapeStyle)
        )
        .accessibilityElement(children: .combine)
    }
}
