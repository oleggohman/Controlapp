import SwiftUI
import ControlAppKit

/// Small capsule naming one object of a rule (an app, a Wi-Fi network, a device), with an optional
/// SF Symbol and a tinted leading dot.
public struct Chip: View {
    private let title: String
    private let systemImage: String?
    private let tint: Color?

    public init(_ title: String, systemImage: String? = nil, tint: Color? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
    }

    public var body: some View {
        HStack(spacing: CASpacing.xxs.value) {
            if let tint {
                Circle().fill(tint).frame(width: 6, height: 6)
            }
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.ca(.secondaryText))
            }
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.ca(.text))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, CASpacing.xs.value)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.ca(.panelSunken)))
        .overlay(Capsule().strokeBorder(Color.ca(.border), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}
