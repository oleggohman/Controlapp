import SwiftUI
import ControlAppKit

/// Live rule state as a small glyph. Each state has its own shape, so it does not rely on colour:
/// matching = filled dot, not matching = hollow ring, unknown = dashed ring, disabled = dash.
public struct StatusDot: View {
    private let state: RuleMatchState
    private let size: Double
    private let accessibilityLabel: String?

    /// Without `accessibilityLabel` the dot is hidden from VoiceOver (the row describes the state).
    public init(state: RuleMatchState, size: Double = 10, accessibilityLabel: String? = nil) {
        self.state = state
        self.size = size
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        glyph
            .frame(width: size, height: size)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel ?? "")
            .accessibilityHidden(accessibilityLabel == nil)
    }

    @ViewBuilder
    private var glyph: some View {
        switch state {
        case .matching:
            Circle().fill(Color.ca(.accent))
        case .notMatching:
            Circle().strokeBorder(Color.ca(.secondaryText), lineWidth: 1.5)
        case .unknown:
            Circle().strokeBorder(
                Color.ca(.warningLink),
                style: StrokeStyle(lineWidth: 1.5, dash: [2, 1.6])
            )
        case .disabled:
            Capsule()
                .fill(Color.ca(.tertiaryText))
                .frame(width: size, height: max(2, size * 0.25))
        }
    }
}
