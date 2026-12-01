import SwiftUI
import ControlAppKit

/// Colour roles of a capsule pill.
enum CAPillTone {
    /// Highlighted state (matching rule, arrival trigger): accent-soft fill.
    case accent
    /// Default state: sunken fill, secondary text.
    case neutral
    /// Warnings ("Switching is off").
    case warning

    var text: CATheme.Role {
        switch self {
        case .accent: .accentText
        case .neutral: .secondaryText
        case .warning: .warningText
        }
    }

    var fill: CATheme.Role {
        switch self {
        case .accent: .accentSoft
        case .neutral: .panelSunken
        case .warning: .warningBackground
        }
    }

    var border: CATheme.Role {
        switch self {
        case .accent: .accentSoftBorder
        case .neutral: .border
        case .warning: .warningBorder
        }
    }
}

extension View {
    /// Capsule pill (status and trigger badges, header warnings): text in the tone colour, 8 x 3 pt padding,
    /// tone fill and 1 pt tone border.
    func caPill(_ tone: CAPillTone) -> some View {
        foregroundStyle(Color.ca(tone.text))
            .padding(.horizontal, CASpacing.xs.value)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.ca(tone.fill)))
            .overlay(Capsule().strokeBorder(Color.ca(tone.border), lineWidth: 1))
    }
}
