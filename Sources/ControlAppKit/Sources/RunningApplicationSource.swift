import Foundation

/// Matches applications that are currently running.
///
/// Rule type `runningApplication`, parameter `bundleID` (case-insensitive, surrounding whitespace ignored).
/// Background agents match too; suggestions offer only regular apps.
@MainActor
public final class RunningApplicationSource: EvidenceSource {
    public let id: SourceID = .runningApplication
    public let name = "Running Application"
    public let ruleTypes: [RuleType] = [.runningApplication]

    private let probe: any WorkspaceProbe
    /// Apps from the last refresh; `nil` = not refreshed yet.
    private var running: [RunningApp]?

    public init(probe: any WorkspaceProbe = NSWorkspaceProbe()) {
        self.probe = probe
    }

    public var status: SourceStatus {
        running == nil ? .noData : .ok
    }

    public func stop() {
        running = nil
    }

    public func refresh() async {
        running = await probe.runningApplications()
    }

    public func matches(_ rule: Rule) -> Bool? {
        guard rule.type == .runningApplication, let running,
              let bundleID = AppRule.normalizedBundleID(rule.parameter["bundleID"])
        else { return nil }
        return running.contains { AppRule.normalizedBundleID($0.bundleID) == bundleID }
    }

    public func suggestions() -> [RuleSuggestion] {
        AppRule.suggestions(for: running ?? [], type: .runningApplication) { "\($0) is running" }
    }
}

/// Helpers shared by the application sources.
enum AppRule {
    /// Trimmed, lowercased bundle ID; `nil` when empty.
    static func normalizedBundleID(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty else { return nil }
        return trimmed.lowercased()
    }

    /// One suggestion per regular app, deduplicated by bundle ID, sorted by display name.
    static func suggestions(for apps: [RunningApp], type: RuleType,
                            describe: (String) -> String) -> [RuleSuggestion] {
        var seen: Set<String> = []
        let unique = apps.filter { app in
            guard app.isRegular, let key = normalizedBundleID(app.bundleID) else { return false }
            return seen.insert(key).inserted
        }
        return unique
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { RuleSuggestion(type: type, parameter: ["bundleID": $0.bundleID], description: describe($0.name)) }
    }
}
