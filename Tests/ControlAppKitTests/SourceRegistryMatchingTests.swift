import Foundation
import Testing
@testable import ControlAppKit

// Multi-object rules: a rule matches when ANY of its objects matches (Kleene OR in `SourceRegistry.match`).

extension EvidenceSource {
    /// Test shorthand: evaluates a whole rule against this source with the registry's combinator, without
    /// the registry's enabled/status guards.
    func matches(_ rule: Rule) -> Bool? {
        SourceRegistry.anyMatch(rule.objects) { matches(object: $0, type: rule.type) }
    }
}

private func objectRule(_ type: RuleType, _ objects: [[String: String]], negate: Bool = false,
                        contextID: UUID = UUID(), confidence: Double = 0.5) -> Rule {
    Rule(type: type, objects: objects, contextID: contextID, confidence: confidence, negate: negate)
}

// MARK: - Combinator

@Suite("Source registry ANY matching")
@MainActor
struct SourceRegistryAnyMatchingTests {
    let active = ContextItem(name: "Active")
    let inactive = ContextItem(name: "Inactive")
    let other = ContextItem(name: "Other")

    /// Context evidence gives all three answers: active → true, inactive → false, bad UUID → nil.
    private func registry() -> SourceRegistry {
        let source = ContextEvidenceSource()
        source.activeContextIDs = [active.id]
        return SourceRegistry(sources: [source])
    }

    private var trueObject: [String: String] { ["context": active.id.uuidString] }
    private var falseObject: [String: String] { ["context": inactive.id.uuidString] }
    private let nilObject: [String: String] = ["context": "nope"]

    private func match(_ objects: [[String: String]]) -> Bool? {
        registry().match(objectRule(.contextActive, objects), enabledSources: [.contextEvidence])
    }

    @Test("Kleene OR: any true → true; else any nil → nil; else false; empty → nil")
    func truthTable() {
        #expect(match([nilObject, falseObject]) == nil)
        #expect(match([falseObject, nilObject]) == nil)
        #expect(match([nilObject, trueObject]) == true)
        #expect(match([trueObject, nilObject]) == true)
        #expect(match([falseObject, trueObject]) == true)
        #expect(match([falseObject, falseObject]) == false)
        #expect(match([trueObject]) == true)
        #expect(match([falseObject]) == false)
        #expect(match([nilObject]) == nil)
        #expect(match([]) == nil)
    }

    /// Guess of a 0.5-confidence rule after the confidence engine applied `negate`.
    private func guess(_ objects: [[String: String]], negate: Bool) -> Double {
        let rule = objectRule(.contextActive, objects, negate: negate, contextID: other.id)
        let guesses = ConfidenceEngine.guesses(
            rules: [rule], isMatch: registry().isMatch(enabledSources: [.contextEvidence]),
            tree: ContextTree(contexts: [active, inactive, other]))
        return guesses[other.id] ?? -1
    }

    @Test("negate applies only to a non-nil result", arguments: [false, true])
    func negateTruthTable(negate: Bool) {
        let whenMatched = negate ? 0.0 : 0.5
        let whenNotMatched = negate ? 0.5 : 0.0
        #expect(guess([nilObject, falseObject], negate: negate) == 0)
        #expect(guess([nilObject, trueObject], negate: negate) == whenMatched)
        #expect(guess([falseObject, falseObject], negate: negate) == whenNotMatched)
        #expect(guess([], negate: negate) == 0)
    }

    @Test("An explicit empty objects list in JSON evaluates to nil, also when negated")
    func decodedEmptyObjects() throws {
        for negate in [false, true] {
            let json = """
            {"id":"\(UUID().uuidString)","type":"contextActive","objects":[],"parameter":{},
             "contextID":"\(other.id.uuidString)","confidence":0.5,"description":"","negate":\(negate),"enabled":true}
            """
            let rule = try JSONDecoder().decode(Rule.self, from: Data(json.utf8))
            #expect(rule.objects.isEmpty)
            #expect(registry().match(rule, enabledSources: [.contextEvidence]) == nil)
            let guesses = ConfidenceEngine.guesses(
                rules: [rule], isMatch: registry().isMatch(enabledSources: [.contextEvidence]),
                tree: ContextTree(contexts: [active, inactive, other]))
            #expect(guesses[other.id] == 0)
        }
    }

    @Test("Disabled, not-ok or unknown sources still give nil for multi-object rules")
    func sourceGuards() {
        let reg = registry()
        let rule = objectRule(.contextActive, [trueObject, falseObject])
        #expect(reg.match(rule, enabledSources: []) == nil)
        #expect(reg.match(objectRule("unknown", [trueObject]), enabledSources: [.contextEvidence]) == nil)

        let stub = StubSource(id: "stub", ruleTypes: ["stubType"])
        let stubRegistry = SourceRegistry(sources: [stub])
        let stubRule = objectRule("stubType", [["a": "1"], ["b": "2"]])
        #expect(stubRegistry.match(stubRule, enabledSources: ["stub"]) == true)
        stub.status = .noData
        #expect(stubRegistry.match(stubRule, enabledSources: ["stub"]) == nil)
    }
}

// MARK: - Every source evaluates every object

@Suite("Sources evaluate every object of a rule")
@MainActor
struct MultiObjectSourceTests {
    let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        return cal
    }()

    /// 2026-11-30 is a Monday.
    private func date(day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func time(at now: Date, _ ranges: [[String: String]]) -> Bool? {
        TimeOfDaySource(calendar: calendar, now: { now }).matches(objectRule(.timeOfDay, ranges))
    }

    @Test("Time of day: each object is its own range, incl. overnight")
    func timeOfDayRanges() {
        let split = [["day": "weekday", "start": "09:00", "end": "12:00"],
                     ["day": "weekday", "start": "13:00", "end": "18:00"]]
        #expect(time(at: date(day: 30, 10), split) == true)
        #expect(time(at: date(day: 30, 14), split) == true)
        #expect(time(at: date(day: 30, 12, 30), split) == false)
        #expect(time(at: date(day: 28, 14), split) == false)  // Saturday

        let dayAndNight = [["day": "weekday", "start": "09:00", "end": "17:00"],
                           ["day": "any", "start": "22:00", "end": "06:00"]]
        #expect(time(at: date(day: 30, 2), dayAndNight) == true)
        #expect(time(at: date(day: 30, 23), dayAndNight) == true)
        #expect(time(at: date(day: 30, 10), dayAndNight) == true)
        #expect(time(at: date(day: 30, 20), dayAndNight) == false)

        let invalidFirst = [["day": "someday", "start": "09:00", "end": "17:00"],
                            ["day": "any", "start": "13:00", "end": "18:00"]]
        #expect(time(at: date(day: 30, 14), invalidFirst) == true)
        #expect(time(at: date(day: 30, 10), invalidFirst) == nil)
    }

    @Test("Shell script: every command of a rule runs; any exit 0 matches")
    func twoCommands() async {
        let runner = FakeCommandRunner(results: ["fail": .exited(1), "ok": .exited(0), "no": .exited(2)])
        let source = ShellScriptSource(runner: runner)
        let rule = objectRule(.shellScript, [["command": "fail"], ["command": "ok"]])
        let neither = objectRule(.shellScript, [["command": "fail"], ["command": "no"]])
        source.rulesDidChange([rule, neither])

        await source.refresh()

        #expect(Set(runner.calls.compactMap { $0.arguments.last }) == ["fail", "ok", "no"])
        #expect(runner.calls.count == 3)
        #expect(source.matches(rule) == true)
        #expect(source.matches(neither) == false)
    }

    @Test("Shell script: a removed object drops its cached result")
    func removedCommandDropsCache() async {
        let runner = FakeCommandRunner(results: ["a": .exited(0), "b": .exited(0)])
        let source = ShellScriptSource(runner: runner)
        source.rulesDidChange([objectRule(.shellScript, [["command": "a"], ["command": "b"]])])
        await source.refresh()
        #expect(source.matches(objectRule(.shellScript, [["command": "b"]])) == true)

        source.rulesDidChange([objectRule(.shellScript, [["command": "a"]])])
        #expect(source.matches(objectRule(.shellScript, [["command": "b"]])) == nil)
        #expect(source.matches(objectRule(.shellScript, [["command": "a"]])) == true)
    }

    @Test("Host availability: every host of a rule is probed; any reachable matches")
    func twoHosts() async {
        let prober = FakeHostProber(["down.local": false, "up.local": true])
        let source = HostAvailabilitySource(prober: prober)
        let rule = objectRule(.hostAvailability, [["host": "down.local"], ["host": "up.local"]])
        source.rulesDidChange([rule])

        await source.refresh()

        #expect(Set(prober.probed) == ["down.local", "up.local"])
        #expect(source.matches(rule) == true)
        #expect(source.matches(objectRule(.hostAvailability, [["host": "down.local"], ["host": "ghost"]])) == nil)
    }

    @Test("Host availability: a removed object drops its cached result")
    func removedHostDropsCache() async {
        let source = HostAvailabilitySource(prober: FakeHostProber(["a": true, "b": true]))
        source.rulesDidChange([objectRule(.hostAvailability, [["host": "a"], ["host": "b"]])])
        await source.refresh()
        #expect(source.matches(objectRule(.hostAvailability, [["host": "b"]])) == true)

        source.rulesDidChange([objectRule(.hostAvailability, [["host": "a"]])])
        #expect(source.matches(objectRule(.hostAvailability, [["host": "b"]])) == nil)
    }

    @Test("Wi-Fi SSID and BSSID: any listed network matches")
    func wifi() async {
        let probe = FakeWiFiProbe(current: [WiFiNetwork(ssid: "Home", bssid: "aa:bb:cc:dd:ee:01")])
        let wifi = WiFiSource(probe: probe, authorizer: FakeLocationAuthorizer(.authorized))
        await wifi.refresh()
        #expect(wifi.matches(objectRule(.wifiSSID, [["ssid": "Office"], ["ssid": "Home"]])) == true)
        #expect(wifi.matches(objectRule(.wifiSSID, [["ssid": "Office"], ["ssid": "Cafe"]])) == false)
        #expect(wifi.matches(objectRule(.wifiBSSID, [["bssid": "aa:bb:cc:dd:ee:02"], ["bssid": "AA:BB:CC:DD:EE:01"]]))
            == true)
    }

    @Test("IP address: any listed network matches")
    func ipAddress() async {
        let ip = IPAddressSource(probe: FakeInterfaceProbe([InterfaceAddress(interface: "en0", address: "192.168.1.42")]))
        await ip.refresh()
        #expect(ip.matches(objectRule(.ipAddress, [["network": "10.0.0.0/8"], ["network": "192.168.1.0/24"]])) == true)
        #expect(ip.matches(objectRule(.ipAddress, [["network": "10.0.0.0/8"], ["network": "172.16.0.0/12"]])) == false)
    }

    @Test("Running and active application: any listed app matches")
    func applications() async {
        let safari = RunningApp(bundleID: "com.apple.Safari", name: "Safari")
        let probe = FakeWorkspaceProbe(running: [safari], frontmost: safari)
        let running = RunningApplicationSource(probe: probe)
        let active = ActiveApplicationSource(probe: probe)
        await running.refresh()
        await active.refresh()
        let apps = [["bundleID": "com.apple.Music", "name": "Music"], ["bundleID": "com.apple.safari"]]
        #expect(running.matches(objectRule(.runningApplication, apps)) == true)
        #expect(active.matches(objectRule(.activeApplication, apps)) == true)
        let others = [["bundleID": "com.apple.Music"], ["bundleID": "com.apple.mail"]]
        #expect(running.matches(objectRule(.runningApplication, others)) == false)
        #expect(active.matches(objectRule(.activeApplication, others)) == false)
    }

    @Test("Power: any listed state matches (row limits are the editor's job)")
    func power() async {
        let power = PowerSource(probe: FakePowerProbe(.ac))
        await power.refresh()
        #expect(power.matches(objectRule(.power, [["source": "battery"], ["source": "ac"]])) == true)
        #expect(power.matches(objectRule(.power, [["source": "battery"]])) == false)
    }

    @Test("Hardware: monitor, volume, USB and audio output match any listed object")
    func hardware() async {
        let monitor = MonitorSource(probe: FakeDisplayProbe([DisplayInfo(id: "1:2:3", name: "Studio Display")]))
        let volumes = MountedVolumeSource(probe: FakeVolumeProbe([MountedVolume(name: "Backup", path: "/Volumes/Backup")]))
        let usb = USBSource(probe: FakeUSBProbe([USBDevice(vendorID: 0x05AC, productID: 0x024F, name: "Keyboard")]))
        let audio = AudioOutputSource(probe: FakeAudioProbe(current: AudioDevice(uid: "s", name: "Speakers")))
        await monitor.refresh()
        await volumes.refresh()
        await usb.refresh()
        await audio.refresh()

        #expect(monitor.matches(objectRule(.monitor, [["name": "LG"], ["id": "1:2:3"]])) == true)
        #expect(monitor.matches(objectRule(.monitor, [["name": "LG"], ["name": "Dell"]])) == false)
        #expect(volumes.matches(objectRule(.mountedVolume, [["name": "Photos"], ["name": "backup"]])) == true)
        #expect(volumes.matches(objectRule(.mountedVolume, [["name": "Photos"], ["name": "Music"]])) == false)
        #expect(usb.matches(objectRule(.usbDevice, [["vendorID": "0x1234"], ["vendorID": "0x05ac", "productID": "0x024f"]]))
            == true)
        #expect(usb.matches(objectRule(.usbDevice, [["vendorID": "0x1234"], ["vendorID": "0x05ac", "productID": "0x0001"]]))
            == false)
        #expect(audio.matches(objectRule(.audioOutput, [["name": "AirPods"], ["name": "speakers"]])) == true)
        #expect(audio.matches(objectRule(.audioOutput, [["name": "AirPods"], ["name": "HDMI"]])) == false)
    }

    @Test("Context active: any listed context active matches")
    func contextActive() {
        let home = ContextItem(name: "Home")
        let work = ContextItem(name: "Work")
        let source = ContextEvidenceSource()
        source.activeContextIDs = [work.id]
        let rule = objectRule(.contextActive, [["context": home.id.uuidString], ["context": work.id.uuidString]])
        #expect(source.matches(rule) == true)
    }
}


// MARK: - Unknown reasons

@Suite("Source registry evaluation reasons")
@MainActor
struct SourceRegistryEvaluationTests {
    private let stub = StubSource(id: "stub", ruleTypes: ["stubType"])

    private func evaluate(_ rule: Rule, enabled: Set<SourceID> = ["stub"]) -> SourceRegistry.RuleEvaluation {
        SourceRegistry(sources: [stub]).evaluate(rule, enabledSources: enabled)
    }

    @Test("A definite answer is reported as a result and agrees with match")
    func definiteResult() {
        let rule = objectRule("stubType", [["a": "1"]])
        #expect(evaluate(rule) == .result(true))
        #expect(SourceRegistry(sources: [stub]).match(rule, enabledSources: ["stub"]) == true)
    }

    @Test("No source for the rule type")
    func noSource() {
        #expect(evaluate(objectRule("unknownType", [["a": "1"]])) == .unknown(.noSource))
    }

    @Test("The source is disabled")
    func sourceDisabled() {
        #expect(evaluate(objectRule("stubType", [["a": "1"]]), enabled: []) == .unknown(.sourceDisabled))
    }

    @Test("The source has no data")
    func noData() {
        stub.status = .noData
        #expect(evaluate(objectRule("stubType", [["a": "1"]])) == .unknown(.noData))
    }

    @Test("The source is unauthorized and the reason text is kept")
    func unauthorized() {
        stub.status = .unauthorized("Location access denied")
        #expect(evaluate(objectRule("stubType", [["a": "1"]])) == .unknown(.unauthorized("Location access denied")))
    }

    @Test("A rule without objects")
    func noObjects() {
        #expect(evaluate(objectRule("stubType", [])) == .unknown(.noObjects))
    }

    @Test("The objects give no definite answer")
    func noDefiniteAnswer() {
        let source = ContextEvidenceSource()
        let registry = SourceRegistry(sources: [source])
        let rule = objectRule(.contextActive, [["context": "nope"]])
        #expect(registry.evaluate(rule, enabledSources: [.contextEvidence]) == .unknown(.noDefiniteAnswer))
        #expect(registry.match(rule, enabledSources: [.contextEvidence]) == nil)
    }
}
