import Foundation

/// Recognises the descriptions 1.0.0 generated for app rules and actions. 1.0.0 saved its summary as the
/// description, named apps by bundle ID, and kept that text when the app, the app list or the type changed later,
/// so a stale "com.foo is running" may sit on a rule that now lists com.bar. Any text in one of the 1.0.0 shapes
/// whose app part is bundle IDs counts as generated, not only the summary of the current objects.
enum LegacyApplicationSummary {
    /// "<ID> is running", "<ID> is the active application", "Microphone in use by <ID>, <ID>…".
    static func isRuleSummary(_ text: String) -> Bool {
        for suffix in [" is running", " is the active application"] where text.hasSuffix(suffix) {
            return isBundleID(text.dropLast(suffix.count))
        }
        let microphone = "Microphone in use by "
        guard text.hasPrefix(microphone) else { return false }
        return text.dropFirst(microphone.count).components(separatedBy: ", ").allSatisfy { isBundleID($0[...]) }
    }

    /// "Open <ID>" or "Quit <ID>".
    static func isActionSummary(_ text: String) -> Bool {
        for prefix in ["Open ", "Quit "] where text.hasPrefix(prefix) {
            return isBundleID(text.dropFirst(prefix.count))
        }
        return false
    }

    /// Reverse-DNS shape: at least two dot-separated labels of letters, digits, `-` or `_`, a first label of
    /// lowercase letters (`com`, `us`, `io` …) and no `.app` ending, so text the user typed such as "Safari.app",
    /// "Zoom.us" or "v1.2" does not count.
    static func isBundleID(_ token: Substring) -> Bool {
        let labels = token.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let first = labels.first, let last = labels.last,
              first.unicodeScalars.allSatisfy({ ("a"..."z").contains($0) }),
              last.lowercased() != "app" else { return false }
        return labels.allSatisfy { label in
            !label.isEmpty && label.unicodeScalars.allSatisfy { scalar in
                scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
            }
        }
    }
}
