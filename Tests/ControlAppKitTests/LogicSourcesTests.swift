import Foundation
import Testing
@testable import ControlAppKit

// MARK: - Fakes

/// Returns canned results per command line and records every call.
final class FakeCommandRunner: CommandRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var results: [String: CommandResult]
    private let errorOutputs: [String: String]
    private var _calls: [(executable: String, arguments: [String], timeout: TimeInterval)] = []

    init(results: [String: CommandResult] = [:], errorOutputs: [String: String] = [:]) {
        self.results = results
        self.errorOutputs = errorOutputs
    }

    var calls: [(executable: String, arguments: [String], timeout: TimeInterval)] {
        lock.withLock { _calls }
    }

    func run(executable: String, arguments: [String], timeout: TimeInterval) async -> CommandResult {
        lock.withLock {
            _calls.append((executable, arguments, timeout))
            return results[arguments.last ?? ""] ?? .failed("no canned result")
        }
    }

    func runCapturingErrorOutput(
        executable: String, arguments: [String], timeout: TimeInterval
    ) async -> CommandOutput {
        let result = await run(executable: executable, arguments: arguments, timeout: timeout)
        return CommandOutput(result: result, errorOutput: errorOutputs[arguments.last ?? ""] ?? "")
    }
}

/// Answers reachability from a fixed table; unknown hosts have no data.
final class FakeHostProber: HostProber, @unchecked Sendable {
    private let lock = NSLock()
    private let reachable: [String: Bool]
    private var _probed: [String] = []

    init(_ reachable: [String: Bool]) {
        self.reachable = reachable
    }

    var probed: [String] { lock.withLock { _probed } }

    func isReachable(host: String, timeout: TimeInterval) async -> Bool? {
        lock.withLock {
            _probed.append(host)
            return reachable[host]
        }
    }
}

// MARK: - Time of day

@Suite("Time of day source")
@MainActor
struct TimeOfDaySourceTests {
    let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    /// 2026-11-30 is a Monday.
    private func date(day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func source(at now: Date) -> TimeOfDaySource {
        TimeOfDaySource(calendar: calendar, now: { now })
    }

    private func rule(_ day: String, _ start: String, _ end: String) -> Rule {
        Rule(type: .timeOfDay, objects: [["day": day, "start": start, "end": end]], contextID: UUID())
    }

    @Test("Daytime range matches inside, not outside; end is exclusive")
    func daytimeRange() {
        let r = rule("any", "09:00", "17:00")
        #expect(source(at: date(day: 30, 9, 0)).matches(r) == true)
        #expect(source(at: date(day: 30, 12, 30)).matches(r) == true)
        #expect(source(at: date(day: 30, 17, 0)).matches(r) == false)
        #expect(source(at: date(day: 30, 8, 59)).matches(r) == false)
    }

    @Test("Overnight range wraps past midnight")
    func overnightRange() {
        let r = rule("any", "22:00", "06:00")
        #expect(source(at: date(day: 30, 23, 0)).matches(r) == true)
        #expect(source(at: date(day: 30, 2, 0)).matches(r) == true)
        #expect(source(at: date(day: 30, 6, 0)).matches(r) == false)
        #expect(source(at: date(day: 30, 12, 0)).matches(r) == false)
    }

    @Test("Overnight range after midnight belongs to the day it started on")
    func overnightDayAttribution() {
        // Friday 22:00 - 06:00: Saturday 01:00 matches, Friday 01:00 does not.
        let r = rule("friday", "22:00", "06:00")
        #expect(source(at: date(day: 28, 1, 0)).matches(r) == true)   // Saturday
        #expect(source(at: date(day: 27, 1, 0)).matches(r) == false)  // Friday early morning
        #expect(source(at: date(day: 27, 23, 0)).matches(r) == true)  // Friday night
    }

    @Test("Weekday / weekend / any / specific day")
    func dayFilters() {
        let monday = date(day: 30, 10)
        let saturday = date(day: 28, 10)
        #expect(source(at: monday).matches(rule("weekday", "09:00", "17:00")) == true)
        #expect(source(at: saturday).matches(rule("weekday", "09:00", "17:00")) == false)
        #expect(source(at: saturday).matches(rule("weekend", "09:00", "17:00")) == true)
        #expect(source(at: monday).matches(rule("weekend", "09:00", "17:00")) == false)
        #expect(source(at: saturday).matches(rule("any", "09:00", "17:00")) == true)
        #expect(source(at: monday).matches(rule("monday", "09:00", "17:00")) == true)
        #expect(source(at: monday).matches(rule("tuesday", "09:00", "17:00")) == false)
    }

    @Test("Equal start and end means the whole day")
    func wholeDay() {
        let r = rule("weekend", "00:00", "00:00")
        #expect(source(at: date(day: 29, 23, 59)).matches(r) == true)
        #expect(source(at: date(day: 30, 0, 0)).matches(r) == false)
    }

    @Test("Invalid parameters cannot be evaluated")
    func invalidParameters() {
        let s = source(at: date(day: 30, 10))
        #expect(s.matches(rule("someday", "09:00", "17:00")) == nil)
        #expect(s.matches(rule("any", "9am", "17:00")) == nil)
        #expect(s.matches(rule("any", "24:00", "17:00")) == nil)
        #expect(s.matches(Rule(type: .timeOfDay, contextID: UUID())) == nil)
    }

    @Test("Status is ok and suggestions are time rules")
    func statusAndSuggestions() {
        let s = source(at: date(day: 30, 10))
        #expect(s.status == .ok)
        #expect(!s.suggestions().isEmpty)
        #expect(s.suggestions().allSatisfy { $0.type == .timeOfDay })
    }
}

// MARK: - Context evidence

@Suite("Context evidence source")
@MainActor
struct ContextEvidenceSourceTests {
    @Test("Matches when the referenced context is active")
    func matchesActiveContext() {
        let home = ContextItem(name: "Home")
        let work = ContextItem(name: "Work")
        let source = ContextEvidenceSource()
        source.contexts = [home, work]
        source.activeContextIDs = [home.id]

        let homeRule = Rule(type: .contextActive, objects: [["context": home.id.uuidString]], contextID: work.id)
        let workRule = Rule(type: .contextActive, objects: [["context": work.id.uuidString]], contextID: home.id)
        #expect(source.matches(homeRule) == true)
        #expect(source.matches(workRule) == false)
    }

    @Test("Bad or missing context ID cannot be evaluated")
    func badParameter() {
        let source = ContextEvidenceSource()
        #expect(source.matches(Rule(type: .contextActive, objects: [["context": "nope"]], contextID: UUID())) == nil)
        #expect(source.matches(Rule(type: .contextActive, contextID: UUID())) == nil)
    }

    @Test("Suggests one rule per known context")
    func suggestions() {
        let home = ContextItem(name: "Home")
        let source = ContextEvidenceSource()
        source.contexts = [home]
        let suggestions = source.suggestions()
        #expect(suggestions.count == 1)
        #expect(suggestions.first?.parameter["context"] == home.id.uuidString)
        #expect(suggestions.first?.description.contains("Home") == true)
    }
}

// MARK: - Shell script

@Suite("Shell script source")
@MainActor
struct ShellScriptSourceTests {
    private func rule(_ command: String) -> Rule {
        Rule(type: .shellScript, objects: [["command": command]], contextID: UUID())
    }

    @Test("Exit 0 matches, non-zero does not, timeout does not, launch failure has no data")
    func exitCodes() async {
        let runner = FakeCommandRunner(results: [
            "ok": .exited(0), "fail": .exited(1), "slow": .timedOut, "broken": .failed("boom"),
        ])
        let source = ShellScriptSource(runner: runner, timeout: 2)
        let rules = ["ok", "fail", "slow", "broken"].map(rule)
        source.rulesDidChange(rules)

        await source.refresh()

        #expect(source.matches(rules[0]) == true)
        #expect(source.matches(rules[1]) == false)
        #expect(source.matches(rules[2]) == false)
        #expect(source.matches(rules[3]) == nil)
        #expect(runner.calls.count == 4)
        #expect(runner.calls.allSatisfy { $0.executable == "/bin/sh" && $0.arguments.first == "-c" && $0.timeout == 2 })
    }

    @Test("Scripts that have not run yet have no data; only shell rules are tracked")
    func untrackedHasNoData() async {
        let runner = FakeCommandRunner(results: ["ok": .exited(0)])
        let source = ShellScriptSource(runner: runner)
        let other = Rule(type: .timeOfDay, objects: [["command": "ignored"]], contextID: UUID())
        source.rulesDidChange([rule("ok"), other])

        #expect(source.matches(rule("ok")) == nil)
        await source.refresh()
        #expect(source.matches(rule("ok")) == true)
        #expect(source.matches(rule("never-registered")) == nil)
        #expect(runner.calls.map { $0.arguments.last } == ["ok"])
    }

    @Test("Removed scripts drop their cached result")
    func removedScripts() async {
        let runner = FakeCommandRunner(results: ["ok": .exited(0)])
        let source = ShellScriptSource(runner: runner)
        source.rulesDidChange([rule("ok")])
        await source.refresh()
        source.rulesDidChange([])
        #expect(source.matches(rule("ok")) == nil)
    }

    @Test("Disabled shell rules are not run")
    func disabledRulesNotRun() async {
        let runner = FakeCommandRunner(results: ["on": .exited(0), "off": .exited(0)])
        let source = ShellScriptSource(runner: runner)
        var disabled = rule("off")
        disabled.enabled = false
        source.rulesDidChange([rule("on"), disabled])

        await source.refresh()

        #expect(runner.calls.map { $0.arguments.last } == ["on"])
        #expect(source.matches(disabled) == nil)
    }

    @Test("Default timeout is 5 seconds")
    func defaultTimeout() {
        #expect(ShellScriptSource.defaultTimeout == 5)
    }
}

// MARK: - Real process runner

@Suite("Process command runner")
struct ProcessCommandRunnerTests {
    let runner = ProcessCommandRunner()

    @Test("Reports the exit status")
    func exitStatus() async {
        #expect(await runner.run(executable: "/bin/sh", arguments: ["-c", "exit 0"], timeout: 5) == .exited(0))
        #expect(await runner.run(executable: "/bin/sh", arguments: ["-c", "exit 3"], timeout: 5) == .exited(3))
    }

    @Test("Standard error is captured on request")
    func capturesErrorOutput() async {
        let output = await runner.runCapturingErrorOutput(
            executable: "/bin/sh", arguments: ["-c", "echo ignored; echo oops >&2; exit 3"], timeout: 5)
        #expect(output == CommandOutput(result: .exited(3), errorOutput: "oops\n"))
    }

    @Test("Captured standard error is cut at the limit and a chatty process still finishes")
    func errorOutputIsBounded() async {
        // Far more than a pipe buffer holds: the process would block if nobody kept reading.
        let output = await runner.runCapturingErrorOutput(
            executable: "/bin/sh", arguments: ["-c", "head -c 300000 /dev/zero | tr '\\0' x >&2; exit 2"], timeout: 10)
        #expect(output.result == .exited(2))
        #expect(output.errorOutput == String(repeating: "x", count: ProcessCommandRunner.errorOutputLimit))
    }

    @Test("A finished run with captured standard error keeps no file descriptor open")
    func capturingRunsReleaseTheirPipe() async {
        let before = Self.openDescriptorCount()
        // A long timeout: nothing may stay open until that deadline.
        for _ in 0..<30 {
            let output = await runner.runCapturingErrorOutput(
                executable: "/bin/sh", arguments: ["-c", "echo oops >&2"], timeout: 3600)
            #expect(output == CommandOutput(result: .exited(0), errorOutput: "oops\n"))
        }
        // Some slack for descriptors the test process opens on its own.
        #expect(Self.openDescriptorCount() < before + 10)
    }

    @Test("A capture started after it finished (the process exited first) is released")
    func startAfterFinishReleasesTheCapture() {
        weak var released: ErrorCapture?
        do {
            let capture = ErrorCapture()
            released = capture
            #expect(capture.finish() == "")
            capture.start()
        }
        #expect(released == nil)
    }

    private static func openDescriptorCount() -> Int {
        (0..<getdtablesize()).count { fcntl($0, F_GETFD) != -1 }
    }

    @Test("Kills the process when the timeout expires")
    func timeoutKills() async {
        let start = Date()
        let result = await runner.run(executable: "/bin/sleep", arguments: ["10"], timeout: 0.3)
        #expect(result == .timedOut)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test("Missing executable is a launch failure")
    func missingExecutable() async {
        let result = await runner.run(executable: "/nonexistent/tool", arguments: [], timeout: 1)
        guard case .failed = result else {
            Issue.record("expected .failed, got \(result)")
            return
        }
    }
}

// MARK: - Host availability

@Suite("Host availability source")
@MainActor
struct HostAvailabilitySourceTests {
    private func rule(_ host: String) -> Rule {
        Rule(type: .hostAvailability, objects: [["host": host]], contextID: UUID())
    }

    @Test("Reachable host matches, unreachable does not, unknown has no data")
    func reachability() async {
        let prober = FakeHostProber(["nas.local": true, "10.0.0.9": false])
        let source = HostAvailabilitySource(prober: prober)
        source.rulesDidChange([rule("nas.local"), rule("10.0.0.9"), rule("ghost")])

        #expect(source.matches(rule("nas.local")) == nil)
        await source.refresh()

        #expect(source.matches(rule("nas.local")) == true)
        #expect(source.matches(rule("10.0.0.9")) == false)
        #expect(source.matches(rule("ghost")) == nil)
        #expect(Set(prober.probed) == ["nas.local", "10.0.0.9", "ghost"])
    }

    @Test("Hosts of disabled rules are not probed")
    func disabledRulesNotProbed() async {
        let prober = FakeHostProber(["on.local": true, "off.local": true])
        let source = HostAvailabilitySource(prober: prober)
        var disabled = rule("off.local")
        disabled.enabled = false
        source.rulesDidChange([rule("on.local"), disabled])

        await source.refresh()

        #expect(prober.probed == ["on.local"])
        #expect(source.matches(disabled) == nil)
    }

    @Test("Empty host cannot be evaluated and is not probed")
    func emptyHost() async {
        let prober = FakeHostProber([:])
        let source = HostAvailabilitySource(prober: prober)
        source.rulesDidChange([rule("  ")])
        await source.refresh()
        #expect(source.matches(rule("  ")) == nil)
        #expect(prober.probed.isEmpty)
    }

    @Test("Ping prober passes the host as a separate argument and maps exit status")
    func pingProber() async {
        let runner = FakeCommandRunner(results: ["up.example": .exited(0), "down.example": .exited(2)])
        let prober = PingHostProber(runner: runner)
        #expect(await prober.isReachable(host: "up.example", timeout: 2) == true)
        #expect(await prober.isReachable(host: "down.example", timeout: 2) == false)
        #expect(await prober.isReachable(host: "-evil", timeout: 2) == nil)
        #expect(runner.calls.count == 2)
        #expect(runner.calls.first?.executable == "/sbin/ping")
    }
}

// MARK: - Registry

/// Minimal source used to exercise the registry.
@MainActor
final class StubSource: EvidenceSource {
    let id: SourceID
    let name: String
    let ruleTypes: [RuleType]
    var status: SourceStatus = .ok
    var result: Bool? = true
    var started = false
    var refreshCount = 0
    var lastRules: [Rule] = []

    init(id: SourceID, ruleTypes: [RuleType]) {
        self.id = id
        self.name = id.rawValue
        self.ruleTypes = ruleTypes
    }

    func start() { started = true }
    func stop() { started = false }
    func refresh() async { refreshCount += 1 }
    func matches(object: [String: String], type: RuleType) -> Bool? { result }
    func rulesDidChange(_ rules: [Rule]) { lastRules = rules }
}

@Suite("Source registry")
@MainActor
struct SourceRegistryTests {
    let a = StubSource(id: "a", ruleTypes: ["typeA"])
    let b = StubSource(id: "b", ruleTypes: ["typeB1", "typeB2"])

    private func rule(_ type: RuleType) -> Rule {
        Rule(type: type, contextID: UUID())
    }

    @Test("Exposes all source IDs and looks sources up by rule type")
    func lookup() {
        let registry = SourceRegistry(sources: [a, b])
        #expect(registry.allSourceIDs == ["a", "b"])
        #expect(registry.source(for: "typeB2")?.id == "b")
        #expect(registry.source(id: "a")?.id == "a")
        #expect(registry.source(for: "unknown") == nil)
    }

    @Test("match: enabled source answers, disabled / unknown / not-ok source gives nil")
    func match() {
        let registry = SourceRegistry(sources: [a, b])
        #expect(registry.match(rule("typeA"), enabledSources: ["a"]) == true)
        #expect(registry.match(rule("typeA"), enabledSources: ["b"]) == nil)
        #expect(registry.match(rule("unknown"), enabledSources: ["a", "b"]) == nil)

        b.result = false
        #expect(registry.match(rule("typeB1"), enabledSources: ["b"]) == false)

        b.status = .noData
        #expect(registry.match(rule("typeB1"), enabledSources: ["b"]) == nil)
        b.status = .unauthorized("Location denied")
        #expect(registry.match(rule("typeB1"), enabledSources: ["b"]) == nil)
    }

    @Test("isMatch closure plugs straight into the confidence engine")
    func confidenceIntegration() {
        let context = ContextItem(name: "Home")
        let registry = SourceRegistry(sources: [a, b])
        let rules = [
            Rule(type: "typeA", contextID: context.id, confidence: 0.6),
            Rule(type: "typeB1", contextID: context.id, confidence: 0.9),  // source disabled → ignored
        ]
        let guesses = ConfidenceEngine.guesses(
            rules: rules,
            isMatch: registry.isMatch(enabledSources: ["a"]),
            tree: ContextTree(contexts: [context])
        )
        #expect(abs((guesses[context.id] ?? 0) - 0.6) < 1e-9)
    }

    @Test("start/stop follow the enabled set; refresh only touches enabled sources")
    func lifecycle() async {
        let registry = SourceRegistry(sources: [a, b])
        registry.start(enabledSources: ["a", "b"])
        #expect(a.started && b.started)
        registry.start(enabledSources: ["a"])
        #expect(a.started && !b.started)

        await registry.refresh(enabledSources: ["a"])
        #expect(a.refreshCount == 1)
        #expect(b.refreshCount == 0)

        registry.stopAll()
        #expect(!a.started && !b.started)
    }

    @Test("Enabled sources refresh concurrently, so a slow one does not hold up the rest")
    func refreshIsConcurrent() async {
        let log = RefreshLog()
        let slow = WaitingSource(id: "slow", log: log, waitsFor: "fast")
        let fast = WaitingSource(id: "fast", log: log, waitsFor: nil)
        let registry = SourceRegistry(sources: [slow, fast])

        await registry.refresh(enabledSources: ["slow", "fast"])

        #expect(log.events == ["slow:start", "fast:start", "fast:end", "slow:end"])
    }

    @Test("Rule changes are forwarded to every source")
    func rulesForwarded() {
        let registry = SourceRegistry(sources: [a, b])
        let rules = [rule("typeA")]
        registry.rulesDidChange(rules)
        #expect(a.lastRules == rules)
        #expect(b.lastRules == rules)
    }

    @Test("Logic sources register with distinct IDs and rule types")
    func logicSources() {
        let registry = SourceRegistry(sources: SourceRegistry.logicSources(
            runner: FakeCommandRunner(), prober: FakeHostProber([:])
        ))
        #expect(registry.allSourceIDs == [.timeOfDay, .contextEvidence, .shellScript, .hostAvailability])
        #expect(registry.source(for: .timeOfDay)?.id == .timeOfDay)
        #expect(registry.source(for: .contextActive)?.id == .contextEvidence)
        #expect(registry.source(for: .shellScript)?.id == .shellScript)
        #expect(registry.source(for: .hostAvailability)?.id == .hostAvailability)
    }
}

/// Order of refresh starts and ends across sources.
@MainActor
final class RefreshLog {
    var events: [String] = []
}

/// A source whose refresh does not return until the source named `waitsFor` has finished its own
/// (it gives up after a bounded number of yields so a serial registry fails the test instead of hanging).
@MainActor
final class WaitingSource: EvidenceSource {
    let id: SourceID
    let name = "Waiting"
    let ruleTypes: [RuleType] = []
    let status: SourceStatus = .ok
    private let log: RefreshLog
    private let waitsFor: String?

    init(id: SourceID, log: RefreshLog, waitsFor: String?) {
        self.id = id
        self.log = log
        self.waitsFor = waitsFor
    }

    func refresh() async {
        log.events.append("\(id.rawValue):start")
        if let waitsFor {
            var remaining = 1000
            while !log.events.contains("\(waitsFor):end"), remaining > 0 {
                await Task.yield()
                remaining -= 1
            }
        }
        log.events.append("\(id.rawValue):end")
    }

    func matches(object: [String: String], type: RuleType) -> Bool? { nil }
}
