import Foundation

/// Text rules shared by the list models.
enum DisplayText {
    /// "1 rule", "2 rules": the count with the noun, plural for anything but one.
    static func count(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    /// Whether any of `fields` contains `query`, ignoring case and diacritics. Callers trim the query and treat
    /// a blank one as matching everything.
    static func matches(_ query: String, in fields: [String]) -> Bool {
        fields.contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// The "Shown as “…”" line under an empty description field: the summary a blank description falls back to.
    static func descriptionPlaceholder(summary: String) -> String {
        "Shown as “\(summary)”"
    }
}
