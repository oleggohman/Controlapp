import Foundation

/// One tile of an editor's application grid: a picked app (display name, icon location) or, for a draft row
/// without an app, the "Add application" placeholder (`title == nil`).
public struct ApplicationTile: Identifiable, Hashable, Sendable {
    /// The draft row's ID.
    public var id: UUID
    /// The app's display name (never a bundle ID); nil for the placeholder.
    public var title: String?
    /// Where the app is installed (for its icon); nil for the placeholder or an app that is not installed.
    public var url: URL?

    public init(id: UUID, title: String?, url: URL?) {
        self.id = id
        self.title = title
        self.url = url
    }

    public var isPlaceholder: Bool { title == nil }
}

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
