import Foundation

/// Matches applications that are currently running.
///
/// Rule type `runningApplication`, parameter `bundleID` (case-insensitive, surrounding whitespace ignored).
/// Background agents match too; suggestions offer only regular apps.
@MainActor
public final class RunningApplicationSource: EvidenceSource, ApplicationSuggesting {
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

    public func matches(object: [String: String], type: RuleType) -> Bool? {
        guard type == .runningApplication, let running,
              let bundleID = AppRule.normalizedBundleID(object["bundleID"])
        else { return nil }
        return running.contains { AppRule.normalizedBundleID($0.bundleID) == bundleID }
    }

    public func suggestions() -> [RuleSuggestion] {
        AppRule.suggestions(for: running ?? [], type: .runningApplication) { "\($0) is running" }
    }

    public func suggestedApplications() -> [RunningApp] {
        AppRule.regularApplications(running ?? [])
    }
}

/// A source that can list applications for the user to pick from (e.g. as the target of an action).
@MainActor
public protocol ApplicationSuggesting: AnyObject {
    /// Regular running apps, one per bundle ID, sorted by display name.
    func suggestedApplications() -> [RunningApp]
}

/// Helpers shared by the application sources.
enum AppRule {
    /// Trimmed, lowercased bundle ID; `nil` when empty.
    static func normalizedBundleID(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty else { return nil }
        return trimmed.lowercased()
    }

    /// Whether the process with `processBundleID` belongs to the app `appBundleID`: the IDs are equal, or the
    /// process is a helper whose ID starts with `appBundleID + "."` (e.g. `com.tinyspeck.slackmacgap.helper`).
    /// Case-insensitive; empty IDs never match.
    static func owns(processBundleID: String, appBundleID: String) -> Bool {
        guard let process = normalizedBundleID(processBundleID),
              let app = normalizedBundleID(appBundleID) else { return false }
        return process == app || process.hasPrefix(app + ".")
    }

    /// The regular apps, deduplicated by bundle ID, sorted by display name.
    static func regularApplications(_ apps: [RunningApp]) -> [RunningApp] {
        var seen: Set<String> = []
        let unique = apps.filter { app in
            guard app.isRegular, let key = normalizedBundleID(app.bundleID) else { return false }
            return seen.insert(key).inserted
        }
        return unique.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// One suggestion per regular app (object: `bundleID` + display `name`), deduplicated by bundle ID, sorted by
    /// display name.
    static func suggestions(for apps: [RunningApp], type: RuleType,
                            describe: (String) -> String) -> [RuleSuggestion] {
        regularApplications(apps)
            .map {
                RuleSuggestion(type: type, object: ["bundleID": $0.bundleID, "name": $0.name],
                               description: describe($0.name))
            }
    }
}
