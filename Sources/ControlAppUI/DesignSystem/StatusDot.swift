import SwiftUI
import ControlAppKit

/// Live rule state as a small glyph. Each state has its own shape, so it does not rely on colour:
/// matching = filled dot, not matching = hollow ring, unknown = dashed ring, disabled = dash.
/// Hidden from VoiceOver: the surrounding badge or row describes the state.
public struct StatusDot: View {
    private let state: RuleMatchState
    private let size: Double

    public init(state: RuleMatchState, size: Double = 10) {
        self.state = state
        self.size = size
    }

    public var body: some View {
        glyph
            .frame(width: size, height: size)
            .accessibilityHidden(true)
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

/// Pill with the match state: shape glyph plus text (never colour alone); matching uses accent colours.
struct StatusBadge: View {
    let state: RuleMatchState
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            StatusDot(state: state, size: 8)
            Text(text)
                .font(.system(size: 11, weight: .semibold))
        }
        .caPill(state == .matching ? .accent : .neutral)
    }
}
