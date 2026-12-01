import Foundation

/// Text rules for the chips on rule and action cards.
enum CardChip {
    /// Longest chip text before it is cut with an ellipsis.
    static let maximumLength = 40

    /// The first non-empty line of `text`, trimmed, cut at `maximumLength` characters with "…".
    static func shortened(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        return line.count > maximumLength ? String(line.prefix(maximumLength)) + "…" : line
    }
}
