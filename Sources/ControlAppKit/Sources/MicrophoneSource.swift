import Foundation

/// Matches when any of a list of applications is capturing microphone input.
///
/// Rule type `microphoneInUse`, one object per app with key `bundleID` (1.0.0 files stored them as one
/// comma-separated `bundleIDs` parameter; `Rule` decoding converts it). A listed app matches when a capturing
/// process belongs to it: same bundle ID or a helper (`<id>.<suffix>`), case-insensitive.
@MainActor
public final class MicrophoneSource: EvidenceSource {
    public let id: SourceID = .microphone
    public let name = "Microphone"
    public let ruleTypes: [RuleType] = [.microphoneInUse]

    /// The common video-call apps as rule objects (`bundleID` + fixed display `name`), in preset order.
    nonisolated public static let videoCallPresetObjects: [[String: String]] = [
        ("us.zoom.xos", "Zoom"),
        ("com.tinyspeck.slackmacgap", "Slack"),
        ("com.microsoft.teams2", "Microsoft Teams"),
        ("com.microsoft.teams", "Microsoft Teams classic"),
        ("com.cisco.webexmeetingsapp", "Webex"),
        ("com.apple.FaceTime", "FaceTime"),
    ].map { [MicrophoneRule.bundleIDKey: $0.0, MicrophoneRule.nameKey: $0.1] }

    /// One suggestion per video-call app, in preset order.
    public static let videoCallPresetSuggestions: [RuleSuggestion] = videoCallPresetObjects.map {
        RuleSuggestion(type: .microphoneInUse, object: $0,
                       description: "Microphone in use by \($0[MicrophoneRule.nameKey] ?? "")")
    }

    private let probe: any MicrophoneProbe
    private let workspaceProbe: any WorkspaceProbe
    /// Capturing bundle IDs from the last refresh; `nil` = not refreshed yet or the probe failed.
    private var capturing: [String]?
    /// Running apps from the last refresh, read only while something captures; used for suggestions only.
    private var running: [RunningApp] = []

    public init(probe: any MicrophoneProbe, workspaceProbe: any WorkspaceProbe = NSWorkspaceProbe()) {
        self.probe = probe
        self.workspaceProbe = workspaceProbe
    }

    public var status: SourceStatus {
        capturing == nil ? .noData : .ok
    }

    public func stop() {
        capturing = nil
        running = []
    }

    public func refresh() async {
        let ids = await probe.capturingBundleIDs()
        capturing = ids
        // Running apps are only needed to name capturing apps in suggestions.
        if let ids, !ids.isEmpty {
            running = await workspaceProbe.runningApplications()
        } else {
            running = []
        }
    }

    /// One object = one app (`bundleID`); `SourceRegistry.match` combines the apps of a rule.
    public func matches(object: [String: String], type: RuleType) -> Bool? {
        guard type == .microphoneInUse, let capturing,
              let app = object[MicrophoneRule.bundleIDKey]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !app.isEmpty
        else { return nil }
        return capturing.contains { AppRule.owns(processBundleID: $0, appBundleID: app) }
    }

    public func suggestions() -> [RuleSuggestion] {
        let regular = running.filter(\.isRegular)
        // Each capturing process maps to the regular app with the longest owning bundle ID, so
        // `com.google.Chrome.canary.helper` belongs to Chrome Canary rather than Chrome.
        let owners = (capturing ?? []).compactMap { process in
            regular.filter { AppRule.owns(processBundleID: process, appBundleID: $0.bundleID) }
                .max { $0.bundleID.count < $1.bundleID.count }
        }
        // Capturing apps the preset already offers are not repeated.
        let preset = Set(Self.videoCallPresetObjects.compactMap {
            AppRule.normalizedBundleID($0[MicrophoneRule.bundleIDKey])
        })
        let apps = AppRule.regularApplications(owners)
            .filter { app in AppRule.normalizedBundleID(app.bundleID).map { !preset.contains($0) } ?? false }
            .map {
                RuleSuggestion(type: .microphoneInUse,
                               object: [MicrophoneRule.bundleIDKey: $0.bundleID, MicrophoneRule.nameKey: $0.name],
                               description: "Microphone in use by \($0.name)")
            }
        return Self.videoCallPresetSuggestions + apps
    }
}

/// Helpers for the `microphoneInUse` rule.
enum MicrophoneRule {
    /// Per-object key of the app's bundle ID.
    static let bundleIDKey = "bundleID"
    /// Per-object key of the app's display name captured when it was added.
    static let nameKey = "name"
    /// Key of the 1.0.0 parameter that held every bundle ID as one comma-separated string.
    static let legacyBundleIDsKey = "bundleIDs"

    /// The trimmed, non-empty bundle IDs of the rule's objects, in row order.
    static func bundleIDs(of rule: Rule) -> [String] {
        rule.objects.compactMap { $0[bundleIDKey]?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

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
