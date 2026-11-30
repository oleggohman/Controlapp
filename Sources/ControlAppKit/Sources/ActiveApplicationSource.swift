import Foundation

/// Matches the frontmost (active) application.
///
/// Rule type `activeApplication`, parameter `bundleID` (case-insensitive, surrounding whitespace ignored).
/// Suggestions offer every regular running app, since any of them may become frontmost.
@MainActor
public final class ActiveApplicationSource: EvidenceSource {
    public let id: SourceID = .activeApplication
    public let name = "Active Application"
    public let ruleTypes: [RuleType] = [.activeApplication]

    private let probe: any WorkspaceProbe
    /// `false` until the first refresh.
    private var hasData = false
    private var frontmost: RunningApp?
    /// Running apps from the last refresh, used for suggestions only.
    private var running: [RunningApp] = []

    public init(probe: any WorkspaceProbe = NSWorkspaceProbe()) {
        self.probe = probe
    }

    public var status: SourceStatus {
        hasData ? .ok : .noData
    }

    public func stop() {
        hasData = false
        frontmost = nil
        running = []
    }

    public func refresh() async {
        frontmost = await probe.frontmostApplication()
        running = await probe.runningApplications()
        hasData = true
    }

    public func matches(object: [String: String], type: RuleType) -> Bool? {
        guard type == .activeApplication, hasData,
              let bundleID = AppRule.normalizedBundleID(object["bundleID"])
        else { return nil }
        return AppRule.normalizedBundleID(frontmost?.bundleID) == bundleID
    }

    public func suggestions() -> [RuleSuggestion] {
        AppRule.suggestions(for: running, type: .activeApplication) { "\($0) is the active application" }
    }
}
