import Foundation

/// Checks whether a host answers.
public protocol HostProber: Sendable {
    /// `nil` when reachability cannot be determined (e.g. invalid host).
    func isReachable(host: String, timeout: TimeInterval) async -> Bool?
}

/// `HostProber` that sends a single ICMP echo with `/sbin/ping`.
public struct PingHostProber: HostProber {
    private let runner: any CommandRunner

    public init(runner: any CommandRunner = ProcessCommandRunner()) {
        self.runner = runner
    }

    public func isReachable(host: String, timeout: TimeInterval) async -> Bool? {
        // A leading "-" would be parsed as a ping option.
        guard !host.isEmpty, !host.hasPrefix("-") else { return nil }
        let wait = String(max(1, Int(timeout.rounded(.up))))
        // -c 1: one packet; -t: overall timeout in seconds. Runner timeout adds a safety margin.
        let result = await runner.run(executable: "/sbin/ping", arguments: ["-c", "1", "-t", wait, host],
                                      timeout: timeout + 1)
        switch result {
        case .exited(let status): return status == 0
        case .timedOut: return false
        case .failed: return nil
        }
    }
}

/// Matches when the rule's host is reachable. Hosts are probed on refresh.
///
/// Parameters: `host` = host name or IP address.
@MainActor
public final class HostAvailabilitySource: EvidenceSource {
    public static let defaultTimeout: TimeInterval = 2

    public let id: SourceID = .hostAvailability
    public let name = "Host Availability"
    public let ruleTypes: [RuleType] = [.hostAvailability]
    public let status: SourceStatus = .ok

    private let prober: any HostProber
    private let timeout: TimeInterval
    private var hosts: Set<String> = []
    /// Last result per host; absent = no data.
    private var results: [String: Bool] = [:]

    public init(prober: any HostProber = PingHostProber(), timeout: TimeInterval = defaultTimeout) {
        self.prober = prober
        self.timeout = timeout
    }

    public func rulesDidChange(_ rules: [Rule]) {
        hosts = Set(rules.filter { $0.type == .hostAvailability && $0.enabled }.compactMap(Self.host))
        results = results.filter { hosts.contains($0.key) }
    }

    /// Probes all tracked hosts concurrently, off the main actor.
    public func refresh() async {
        let prober = prober
        let timeout = timeout
        let outcomes = await withTaskGroup(of: (String, Bool?).self) { group in
            for host in hosts {
                group.addTask { (host, await prober.isReachable(host: host, timeout: timeout)) }
            }
            var collected: [(String, Bool?)] = []
            for await outcome in group {
                collected.append(outcome)
            }
            return collected
        }
        for (host, reachable) in outcomes where hosts.contains(host) {
            results[host] = reachable
        }
    }

    public func matches(_ rule: Rule) -> Bool? {
        guard let host = Self.host(of: rule) else { return nil }
        return results[host]
    }

    private static func host(of rule: Rule) -> String? {
        // TODO(task 5): track and evaluate every object's host; today only the first object is used.
        guard let host = rule.objects.first?["host"]?.trimmingCharacters(in: .whitespaces), !host.isEmpty
        else { return nil }
        return host
    }
}
