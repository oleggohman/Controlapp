import Foundation

/// Matches connected displays.
///
/// Rule type `monitor`, parameters `name` (case-insensitive) and/or `id` ("vendor:model:serial").
/// Every non-empty parameter must match the same display; a rule with neither cannot be evaluated.
@MainActor
public final class MonitorSource: EvidenceSource {
    public let id: SourceID = .monitor
    public let name = "Monitor"
    public let ruleTypes: [RuleType] = [.monitor]

    private let probe: any DisplayProbe
    /// Displays from the last refresh; `nil` = not refreshed yet.
    private var displays: [DisplayInfo]?

    public init(probe: any DisplayProbe = NSScreenDisplayProbe()) {
        self.probe = probe
    }

    public var status: SourceStatus {
        displays == nil ? .noData : .ok
    }

    public func stop() {
        displays = nil
    }

    public func refresh() async {
        displays = await probe.connectedDisplays()
    }

    public func matches(object: [String: String], type: RuleType) -> Bool? {
        guard type == .monitor, let displays else { return nil }
        let name = HardwareRule.normalized(object["name"])
        let displayID = HardwareRule.normalized(object["id"])
        guard name != nil || displayID != nil else { return nil }
        return displays.contains { display in
            (name == nil || HardwareRule.normalized(display.name) == name)
                && (displayID == nil || HardwareRule.normalized(display.id) == displayID)
        }
    }

    public func suggestions() -> [RuleSuggestion] {
        HardwareRule.uniqueSorted(displays ?? [], key: \.id, name: \.name).map {
            RuleSuggestion(type: .monitor, parameter: ["name": $0.name, "id": $0.id],
                           description: "\($0.name) is connected")
        }
    }
}
