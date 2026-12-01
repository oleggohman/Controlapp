import SwiftUI
import ControlAppKit

/// Context confidence as a trimmed circle over a track, with the integer percent in the middle.
/// The accessibility label comes from a Kit model ("Office, confidence 97 percent, active").
public struct ConfidenceRing: View {
    private let value: Double
    private let tint: Color
    private let size: Double
    private let lineWidth: Double
    private let accessibilityLabel: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Ring with the geometry of a placement (`.mainStrip`, `.editor`, `.menuPanel`, `.outline`); `value` is a
    /// confidence in 0...1, values outside are clamped.
    public init(value: Double, tint: Color, spec: CARingSpec, accessibilityLabel: String) {
        self.value = CARingSpec.clamped(value)
        self.tint = tint
        self.size = spec.size
        self.lineWidth = spec.lineWidth
        self.accessibilityLabel = accessibilityLabel
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(CARingSpec.track.shapeStyle, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: value)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // A round cap still draws a dot at 0 %: hide the stroke (kept in place so it animates).
                .opacity(value > 0 ? 1 : 0)
            Text(CARingSpec.percentText(value))
                .font(.system(size: size * 0.3, weight: .bold))
                .monospacedDigit()
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .foregroundStyle(Color.ca(.text))
                .padding(.horizontal, lineWidth)
        }
        // The stroke is centred on the path; inset it so the ring stays inside `size`.
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .ca(.normal), value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }
}
