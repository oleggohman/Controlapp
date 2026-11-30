import Foundation
import Testing
@testable import ControlAppKit

// MARK: - Fakes

/// Returns canned workspace state; `frontmost == nil` means no app is frontmost.
final class FakeWorkspaceProbe: WorkspaceProbe, @unchecked Sendable {
    private let lock = NSLock()
    private var _running: [RunningApp]
    private var _frontmost: RunningApp?

    init(running: [RunningApp], frontmost: RunningApp? = nil) {
        _running = running
        _frontmost = frontmost
    }

    var running: [RunningApp] {
        get { lock.withLock { _running } }
        set { lock.withLock { _running = newValue } }
    }

    var frontmost: RunningApp? {
        get { lock.withLock { _frontmost } }
        set { lock.withLock { _frontmost = newValue } }
    }

    func runningApplications() async -> [RunningApp] {
        lock.withLock { _running }
    }

    func frontmostApplication() async -> RunningApp? {
        lock.withLock { _frontmost }
    }
}

private let safari = RunningApp(bundleID: "com.apple.Safari", name: "Safari")
private let mail = RunningApp(bundleID: "com.apple.mail", name: "Mail")
private let agent = RunningApp(bundleID: "com.example.agent", name: "Agent", isRegular: false)

private func runningRule(_ bundleID: String?) -> Rule {
    Rule(type: .runningApplication, objects: [bundleID.map { ["bundleID": $0] } ?? [:]], contextID: UUID())
}

private func activeRule(_ bundleID: String?) -> Rule {
    Rule(type: .activeApplication, objects: [bundleID.map { ["bundleID": $0] } ?? [:]], contextID: UUID())
}

// MARK: - Running application

@Suite("Running application source")
@MainActor
struct RunningApplicationSourceTests {
    private func source(_ running: [RunningApp]) async -> (RunningApplicationSource, FakeWorkspaceProbe) {
        let probe = FakeWorkspaceProbe(running: running)
        let source = RunningApplicationSource(probe: probe)
        await source.refresh()
        return (source, probe)
    }

    @Test("Bundle ID matches a running app, case-insensitively")
    func match() async {
        let (apps, _) = await source([safari, mail])
        #expect(apps.status == .ok)
        #expect(apps.matches(runningRule("com.apple.Safari")) == true)
        #expect(apps.matches(runningRule("COM.APPLE.MAIL")) == true)
        #expect(apps.matches(runningRule(" com.apple.mail ")) == true)
        #expect(apps.matches(runningRule("com.apple.Music")) == false)
    }

    @Test("Background (non-regular) apps also match")
    func backgroundApps() async {
        let (apps, _) = await source([agent])
        #expect(apps.matches(runningRule("com.example.agent")) == true)
    }

    @Test("No data before refresh; empty or missing bundle ID cannot be evaluated")
    func noDataAndBadParameters() async {
        let fresh = RunningApplicationSource(probe: FakeWorkspaceProbe(running: [safari]))
        #expect(fresh.status == .noData)
        #expect(fresh.matches(runningRule("com.apple.Safari")) == nil)

        let (apps, _) = await source([safari])
        #expect(apps.matches(runningRule("")) == nil)
        #expect(apps.matches(runningRule("  ")) == nil)
        #expect(apps.matches(runningRule(nil)) == nil)
        #expect(apps.matches(activeRule("com.apple.Safari")) == nil)
    }

    @Test("Refresh picks up launches and quits; stop drops data")
    func refreshAndStop() async {
        let (apps, probe) = await source([safari])
        probe.running = [mail]
        await apps.refresh()
        #expect(apps.matches(runningRule("com.apple.Safari")) == false)
        #expect(apps.matches(runningRule("com.apple.mail")) == true)
        apps.stop()
        #expect(apps.status == .noData)
    }

    @Test("Suggested applications are the regular running apps, deduplicated, sorted by name")
    func suggestedApplications() async {
        let (apps, _) = await source([safari, agent, mail, safari])
        #expect(apps.suggestedApplications() == [mail, safari])

        let fresh = RunningApplicationSource(probe: FakeWorkspaceProbe(running: [safari]))
        #expect(fresh.suggestedApplications().isEmpty)
    }

    @Test("Suggestions list regular running apps, deduplicated, sorted by name")
    func suggestions() async {
        let (apps, _) = await source([safari, agent, mail, safari])
        let suggestions = apps.suggestions()
        #expect(suggestions.map { $0.object["bundleID"] } == ["com.apple.mail", "com.apple.Safari"])
        // The object carries the display name so a saved rule can show it when the app cannot be resolved.
        #expect(suggestions.map { $0.object["name"] } == [mail.name, safari.name])
        #expect(suggestions.allSatisfy { $0.type == .runningApplication })
        #expect(suggestions.first?.description.contains("Mail") == true)

        let fresh = RunningApplicationSource(probe: FakeWorkspaceProbe(running: [safari]))
        #expect(fresh.suggestions().isEmpty)
    }
}

// MARK: - Active application

@Suite("Active application source")
@MainActor
struct ActiveApplicationSourceTests {
    private func source(running: [RunningApp], frontmost: RunningApp?) async -> (ActiveApplicationSource, FakeWorkspaceProbe) {
        let probe = FakeWorkspaceProbe(running: running, frontmost: frontmost)
        let source = ActiveApplicationSource(probe: probe)
        await source.refresh()
        return (source, probe)
    }

    @Test("Bundle ID matches the frontmost app only")
    func match() async {
        let (active, _) = await source(running: [safari, mail], frontmost: safari)
        #expect(active.status == .ok)
        #expect(active.matches(activeRule("com.apple.safari")) == true)
        #expect(active.matches(activeRule("com.apple.mail")) == false)
    }

    @Test("No frontmost app: data present, nothing matches")
    func noFrontmost() async {
        let (active, _) = await source(running: [safari], frontmost: nil)
        #expect(active.status == .ok)
        #expect(active.matches(activeRule("com.apple.Safari")) == false)
    }

    @Test("No data before refresh; bad parameters cannot be evaluated")
    func noDataAndBadParameters() async {
        let fresh = ActiveApplicationSource(probe: FakeWorkspaceProbe(running: [safari], frontmost: safari))
        #expect(fresh.status == .noData)
        #expect(fresh.matches(activeRule("com.apple.Safari")) == nil)

        let (active, _) = await source(running: [safari], frontmost: safari)
        #expect(active.matches(activeRule("")) == nil)
        #expect(active.matches(activeRule(nil)) == nil)
        #expect(active.matches(runningRule("com.apple.Safari")) == nil)
    }

    @Test("Refresh follows focus changes")
    func focusChange() async {
        let (active, probe) = await source(running: [safari, mail], frontmost: safari)
        probe.frontmost = mail
        await active.refresh()
        #expect(active.matches(activeRule("com.apple.Safari")) == false)
        #expect(active.matches(activeRule("com.apple.mail")) == true)
    }

    @Test("Suggestions list regular running apps as active-app rules")
    func suggestions() async {
        let (active, _) = await source(running: [safari, agent, mail], frontmost: safari)
        let suggestions = active.suggestions()
        #expect(suggestions.map { $0.object["bundleID"] } == ["com.apple.mail", "com.apple.Safari"])
        #expect(suggestions.map { $0.object["name"] } == [mail.name, safari.name])
        #expect(suggestions.allSatisfy { $0.type == .activeApplication && !$0.description.isEmpty })
    }
}

// MARK: - Registry factory

@Suite("Application sources in the system factory")
@MainActor
struct AppSourcesFactoryTests {
    @Test("Factory registers both application sources with the injected probe")
    func factory() async {
        let sources = fakeSystemSources(
            workspaceProbe: FakeWorkspaceProbe(running: [safari, mail], frontmost: mail)
        )
        let registry = SourceRegistry(sources: sources)
        #expect(registry.allSourceIDs.isSuperset(of: [.runningApplication, .activeApplication]))
        #expect(registry.source(for: .runningApplication)?.id == .runningApplication)
        #expect(registry.source(for: .activeApplication)?.id == .activeApplication)

        await registry.refresh(enabledSources: registry.allSourceIDs)
        let enabled = registry.allSourceIDs
        #expect(registry.match(runningRule("com.apple.Safari"), enabledSources: enabled) == true)
        #expect(registry.match(activeRule("com.apple.Safari"), enabledSources: enabled) == false)
        #expect(registry.match(activeRule("com.apple.mail"), enabledSources: enabled) == true)
    }
}
