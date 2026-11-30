import Foundation
import Testing

/// Audit helper: user-visible text must never contain a bundle ID.
///
/// Tests pass every string a surface shows (titles, rows, summaries, log lines, errors) together with the bundle IDs
/// their fixtures use; any occurrence, in any letter case, is recorded as a test issue at the caller's location.
enum BundleIDVisibility {
    /// Bundle IDs used across the test fixtures; pass these plus any test-specific ones.
    static let commonFixtures = [
        "us.zoom.xos", "com.tinyspeck.slackmacgap", "com.microsoft.teams2", "com.microsoft.teams",
        "com.cisco.webexmeetingsapp", "com.apple.FaceTime", "com.apple.Safari", "com.apple.mail",
    ]

    /// One fixture bundle ID found in one string.
    struct Violation: Hashable {
        var bundleID: String
        var text: String
    }

    /// Every (fixture, string) pair where the string contains the fixture, case-insensitively.
    static func violations(in strings: [String], fixtures: [String]) -> [Violation] {
        let ids = fixtures.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return strings.flatMap { text in
            ids.filter { text.range(of: $0, options: .caseInsensitive) != nil }
                .map { Violation(bundleID: $0, text: text) }
        }
    }

    /// Records an issue per violation. Empty `fixtures` is an issue too, so a test can never pass vacuously.
    static func assertNone(
        in strings: [String], fixtures: [String] = commonFixtures, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        guard fixtures.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            Issue.record("BundleIDVisibility.assertNone needs at least one fixture bundle ID",
                         sourceLocation: sourceLocation)
            return
        }
        for violation in violations(in: strings, fixtures: fixtures) {
            Issue.record("Bundle ID \"\(violation.bundleID)\" is visible in \"\(violation.text)\"",
                         sourceLocation: sourceLocation)
        }
    }
}
