import SwiftUI
import ControlAppKit

/// Uppercase caption above an editor field.
struct FieldLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .tracking(0.6)
            .textCase(.uppercase)
            .foregroundStyle(Color.ca(.secondaryText))
    }
}

extension View {
    /// Panel card of the editors: panel fill, 1 pt border, radius 12.
    func editorPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return background(shape.fill(Color.ca(.panel))).overlay(shape.strokeBorder(Color.ca(.border), lineWidth: 1))
    }
}

/// Validation message under an editor field, in the danger role.
struct IssueText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.system(size: 11))
            .foregroundStyle(Color.ca(.danger))
    }
}

/// Title and caption of an editor switch.
struct ToggleLabel: View {
    let title: String
    let caption: String

    init(_ title: String, caption: String) {
        self.title = title
        self.caption = caption
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.ca(.text))
            Text(caption)
                .font(.system(size: 11))
                .foregroundStyle(Color.ca(.secondaryText))
        }
    }
}
