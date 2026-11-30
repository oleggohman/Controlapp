import Foundation

/// Matches the providing power source.
///
/// Rule type `power`, parameter `source` = "ac" | "battery" (case-insensitive).
@MainActor
public final class PowerSource: EvidenceSource {
    public let id: SourceID = .power
    public let name = "Power"
    public let ruleTypes: [RuleType] = [.power]

    private let probe: any PowerProbe
    /// State from the last refresh; `nil` = not refreshed yet or undeterminable.
    private var state: PowerSourceState?

    public init(probe: any PowerProbe = IOPSPowerProbe()) {
        self.probe = probe
    }

    public var status: SourceStatus {
        state == nil ? .noData : .ok
    }

    public func stop() {
        state = nil
    }

    public func refresh() async {
        state = await probe.powerSource()
    }

    public func matches(_ rule: Rule) -> Bool? {
        // TODO(task 5): evaluate every object (ANY); today only the first object is used.
        guard rule.type == .power, let state,
              let text = HardwareRule.normalized(rule.objects.first?["source"]),
              let wanted = PowerSourceState(rawValue: text)
        else { return nil }
        return state == wanted
    }

    /// Both states are always offered: the user may set up the other one before it happens.
    public func suggestions() -> [RuleSuggestion] {
        [
            RuleSuggestion(type: .power, parameter: ["source": PowerSourceState.ac.rawValue],
                           description: "Running on AC power"),
            RuleSuggestion(type: .power, parameter: ["source": PowerSourceState.battery.rawValue],
                           description: "Running on battery"),
        ]
    }
}

/// Helpers shared by the hardware sources.
enum HardwareRule {
    /// Trimmed, lowercased text; `nil` when empty.
    static func normalized(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespaces), !trimmed.isEmpty else { return nil }
        return trimmed.lowercased()
    }

    /// Items deduplicated by `key` (first wins), sorted by `name` in Finder order.
    static func uniqueSorted<Item>(_ items: [Item], key: (Item) -> String, name: (Item) -> String) -> [Item] {
        var seen: Set<String> = []
        return items
            .filter { seen.insert(key($0)).inserted }
            .sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }
}
