import Foundation

/// Matches mounted volumes.
///
/// Rule type `mountedVolume`, parameter `name` (volume name, case-insensitive).
@MainActor
public final class MountedVolumeSource: EvidenceSource {
    public let id: SourceID = .mountedVolume
    public let name = "Mounted Volume"
    public let ruleTypes: [RuleType] = [.mountedVolume]

    private let probe: any VolumeProbe
    /// Volumes from the last refresh; `nil` = not refreshed yet.
    private var volumes: [MountedVolume]?

    public init(probe: any VolumeProbe = FileManagerVolumeProbe()) {
        self.probe = probe
    }

    public var status: SourceStatus {
        volumes == nil ? .noData : .ok
    }

    public func stop() {
        volumes = nil
    }

    public func refresh() async {
        volumes = await probe.mountedVolumes()
    }

    public func matches(_ rule: Rule) -> Bool? {
        // TODO(task 5): evaluate every object (ANY); today only the first object is used.
        guard rule.type == .mountedVolume, let volumes,
              let name = HardwareRule.normalized(rule.objects.first?["name"])
        else { return nil }
        return volumes.contains { HardwareRule.normalized($0.name) == name }
    }

    /// Every mounted volume except the startup volume, which is always present.
    public func suggestions() -> [RuleSuggestion] {
        let candidates = (volumes ?? []).filter { $0.path != "/" && HardwareRule.normalized($0.name) != nil }
        return HardwareRule.uniqueSorted(candidates, key: { $0.name.lowercased() }, name: \.name).map {
            RuleSuggestion(type: .mountedVolume, parameter: ["name": $0.name],
                           description: "\($0.name) is mounted")
        }
    }
}
