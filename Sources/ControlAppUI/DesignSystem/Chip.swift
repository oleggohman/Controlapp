import SwiftUI
import ControlAppKit

/// Small capsule naming one object of a rule (an app, a Wi-Fi network, a device), with an optional
/// tinted leading dot.
public struct Chip: View {
    private let title: String
    private let tint: Color?

    public init(_ title: String, tint: Color? = nil) {
        self.title = title
        self.tint = tint
    }

    public var body: some View {
        HStack(spacing: CASpacing.xxs.value) {
            if let tint {
                Circle().fill(tint).frame(width: 6, height: 6)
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

/// Left-to-right layout that wraps its children onto new lines. A child wider than the row is offered the
/// row's width (a chip then truncates its text) so nothing overflows the card.
struct ChipFlow: Layout {
    var spacing: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let placed = arrange(width: bounds.width, subviews: subviews)
        for (subview, frame) in zip(subviews, placed.frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(width: Double, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x = 0.0, y = 0.0, lineHeight = 0.0, maxX = 0.0
        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let size = ideal.width > width ? subview.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            lineHeight = max(lineHeight, size.height)
        }
        return (CGSize(width: maxX, height: y + lineHeight), frames)
    }
}
