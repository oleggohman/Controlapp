import Foundation

/// Runs the command of every enabled shell-script rule on refresh; exit status 0 = match.
///
/// Parameters: `command` = shell command line, run with `/bin/sh -c`. A command that times out is
/// killed and does not match; one that cannot be launched (or has not run yet) has no data.
@MainActor
public final class ShellScriptSource: EvidenceSource {
    public static let defaultTimeout: TimeInterval = 5

    public let id: SourceID = .shellScript
    public let name = "Shell Script"
    public let ruleTypes: [RuleType] = [.shellScript]
    public let status: SourceStatus = .ok

    private let runner: any CommandRunner
    private let timeout: TimeInterval
    /// Commands of the current enabled shell-script rules.
    private var commands: Set<String> = []
    /// Last result per command; absent = no data.
    private var results: [String: Bool] = [:]

    public init(runner: any CommandRunner = ProcessCommandRunner(), timeout: TimeInterval = defaultTimeout) {
        self.runner = runner
        self.timeout = timeout
    }

    public func rulesDidChange(_ rules: [Rule]) {
        commands = Set(rules.filter { $0.type == .shellScript && $0.enabled }.compactMap(Self.command))
        results = results.filter { commands.contains($0.key) }
    }

    /// Runs all tracked commands concurrently, off the main actor.
    public func refresh() async {
        let runner = runner
        let timeout = timeout
        let outcomes = await withTaskGroup(of: (String, CommandResult).self) { group in
            for command in commands {
                group.addTask {
                    (command, await runner.run(executable: "/bin/sh", arguments: ["-c", command], timeout: timeout))
                }
            }
            var collected: [(String, CommandResult)] = []
            for await outcome in group {
                collected.append(outcome)
            }
            return collected
        }
        for (command, outcome) in outcomes where commands.contains(command) {
            switch outcome {
            case .exited(let status): results[command] = status == 0
            case .timedOut: results[command] = false
            case .failed: results[command] = nil
            }
        }
    }

    public func matches(_ rule: Rule) -> Bool? {
        guard let command = Self.command(of: rule) else { return nil }
        return results[command]
    }

    private static func command(of rule: Rule) -> String? {
        // TODO(task 5): track and evaluate every object's command; today only the first object is used.
        guard let command = rule.objects.first?["command"], !command.trimmingCharacters(in: .whitespaces).isEmpty
        else { return nil }
        return command
    }
}
