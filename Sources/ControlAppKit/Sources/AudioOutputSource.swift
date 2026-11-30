import Foundation

/// Matches the default audio output device.
///
/// Rule type `audioOutput`, parameter `name` (device name, case-insensitive).
@MainActor
public final class AudioOutputSource: EvidenceSource {
    public let id: SourceID = .audioOutput
    public let name = "Audio Output"
    public let ruleTypes: [RuleType] = [.audioOutput]

    private let probe: any AudioOutputProbe
    /// Default output device from the last refresh; `nil` = not refreshed yet or no output device.
    private var current: AudioDevice?
    /// Output devices from the last refresh, used for suggestions only.
    private var available: [AudioDevice] = []

    public init(probe: any AudioOutputProbe = CoreAudioOutputProbe()) {
        self.probe = probe
    }

    public var status: SourceStatus {
        current == nil ? .noData : .ok
    }

    public func stop() {
        current = nil
        available = []
    }

    public func refresh() async {
        current = await probe.defaultOutputDevice()
        available = await probe.outputDevices()
    }

    public func matches(_ rule: Rule) -> Bool? {
        // TODO(task 5): evaluate every object (ANY); today only the first object is used.
        guard rule.type == .audioOutput, let current,
              let name = HardwareRule.normalized(rule.objects.first?["name"])
        else { return nil }
        return HardwareRule.normalized(current.name) == name
    }

    public func suggestions() -> [RuleSuggestion] {
        let named = available.filter { HardwareRule.normalized($0.name) != nil }
        return HardwareRule.uniqueSorted(named, key: { $0.name.lowercased() }, name: \.name).map {
            RuleSuggestion(type: .audioOutput, parameter: ["name": $0.name],
                           description: "Audio plays through \($0.name)")
        }
    }
}
