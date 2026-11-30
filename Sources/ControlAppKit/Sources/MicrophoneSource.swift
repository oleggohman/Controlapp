import Foundation

/// Helpers for the `microphoneInUse` rule.
enum MicrophoneRule {
    /// Parses the `bundleIDs` parameter: splits on commas and whitespace (incl. newlines), drops empty entries and
    /// removes case-insensitive duplicates. The first spelling of each ID is kept so descriptions read naturally;
    /// matching lowercases at compare time.
    static func bundleIDs(from text: String?) -> [String] {
        guard let text else { return [] }
        var seen: Set<String> = []
        var result: [String] = []
        let separators = CharacterSet(charactersIn: ",").union(.whitespacesAndNewlines)
        for part in text.components(separatedBy: separators) where !part.isEmpty {
            if seen.insert(part.lowercased()).inserted {
                result.append(part)
            }
        }
        return result
    }
}
