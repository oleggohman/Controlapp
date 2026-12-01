import Foundation
import Testing
@testable import ControlAppKit

/// A coordinator with stub sources and a temp config dir.
@MainActor
private final class SourcesHarness {
    let directory: URL
    let coordinator: ControlAppCoordinator

    init(rules: [Rule], sources: [any EvidenceSource], enabled: Set<SourceID>) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("EvidenceSourcesModelTests-\(UUID().uuidString)", isDirectory: true)
        var settings = Settings()
        settings.enabledSources = enabled
        let store = ConfigStore(directory: directory)
        try store.save(Configuration(contexts: [EvidenceSourcesModelTests.home], rules: rules, actions: [],
                                     settings: settings))
        coordinator = ControlAppCoordinator(
            store: store,
            registry: SourceRegistry(sources: sources),
            performer: ActionPerformer(),
            scheduler: ManualScheduler(),
            timer: FakeTimer(),
            triggers: FakeTriggers()
        )
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }
}

@Suite("EvidenceSourcesModel")
@MainActor
struct EvidenceSourcesModelTests {
    static let home = ContextItem(name: "Home", iconColor: .blue)

    let wifi = StubSource(id: .wifi, ruleTypes: [.wifiSSID, .wifiBSSID])
    let power = StubSource(id: .power, ruleTypes: [.power])
    let usb = StubSource(id: .usb, ruleTypes: [.usbDevice])

    private func rule(_ type: RuleType) -> Rule {
        Rule(type: type, objects: [[:]], contextID: Self.home.id)
    }

    private func makeModel(
        rules: [Rule] = [], enabled: Set<SourceID>? = nil
    ) throws -> (SourcesHarness, EvidenceSourcesModel) {
        let harness = try SourcesHarness(rules: rules, sources: [wifi, power, usb],
                                         enabled: enabled ?? [.wifi, .power, .usb])
        return (harness, EvidenceSourcesModel(coordinator: harness.coordinator))
    }

    @Test("one row per registered source, in registry order")
    func rowPerSource() throws {
        let (_, model) = try makeModel()
        #expect(model.rows.map(\.id) == [.wifi, .power, .usb])
        #expect(model.rows.map(\.name) == ["wifi", "power", "usb"])
    }

    @Test("rows list the titles of the rule types a source evaluates")
    func ruleTypeTitles() throws {
        let (_, model) = try makeModel()
        let row = try #require(model.rows.first { $0.id == .wifi })
        #expect(row.ruleTypeTitles == ["Wi-Fi network", "Wi-Fi access point"])
        #expect(row.ruleTypesText == "Wi-Fi network, Wi-Fi access point")
    }

    @Test("rows count the configured rules that use the source")
    func ruleCounts() throws {
        let (_, model) = try makeModel(rules: [rule(.wifiSSID), rule(.wifiBSSID), rule(.power)])
        let rows = Dictionary(uniqueKeysWithValues: model.rows.map { ($0.id, $0) })
        #expect(rows[.wifi]?.ruleCount == 2)
        #expect(rows[.wifi]?.ruleCountText == "2 rules")
        #expect(rows[.power]?.ruleCount == 1)
        #expect(rows[.power]?.ruleCountText == "1 rule")
        #expect(rows[.usb]?.ruleCount == 0)
        #expect(rows[.usb]?.ruleCountText == "No rules")
    }

    @Test("status text reflects the source status")
    func statusTexts() throws {
        power.status = .noData
        wifi.status = .unauthorized("Location access is required.")
        let (_, model) = try makeModel()
        let rows = Dictionary(uniqueKeysWithValues: model.rows.map { ($0.id, $0) })

        #expect(rows[.usb]?.state == .ok)
        #expect(rows[.usb]?.statusText == "OK")
        #expect(rows[.usb]?.statusDetail == nil)
        #expect(rows[.usb]?.needsAccess == false)

        #expect(rows[.power]?.state == .noData)
        #expect(rows[.power]?.statusText == "No data yet")
        #expect(rows[.power]?.needsAccess == false)

        #expect(rows[.wifi]?.state == .unauthorized)
        #expect(rows[.wifi]?.statusText == "Unauthorized")
        #expect(rows[.wifi]?.statusDetail == "Location access is required.")
        #expect(rows[.wifi]?.needsAccess == true)
    }

    @Test("unauthorized sources offer the Grant access hint, others do not")
    func grantAccessHint() throws {
        wifi.status = .unauthorized("Needs Location.")
        let (_, model) = try makeModel()
        #expect(EvidenceSourcesModel.grantAccessTitle == "Grant access")
        #expect(EvidenceSourcesModel.locationServicesSettingsURL.absoluteString
                == "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")
        #expect(model.rows.filter(\.needsAccess).map(\.id) == [.wifi])
    }

    @Test("the access banner title names the source and its status")
    func bannerTitle() throws {
        wifi.status = .unauthorized("Needs Location.")
        let (_, model) = try makeModel()
        let row = try #require(model.rows.first { $0.id == .wifi })
        #expect(row.bannerTitle == "wifi: \(row.statusText)")
    }

    @Test("a disabled source shows as turned off; unauthorized still wins so access can be granted")
    func disabledSource() throws {
        wifi.status = .unauthorized("Needs Location.")
        let (_, model) = try makeModel(enabled: [.power])
        let rows = Dictionary(uniqueKeysWithValues: model.rows.map { ($0.id, $0) })
        #expect(rows[.usb]?.enabled == false)
        #expect(rows[.usb]?.state == .off)
        #expect(rows[.usb]?.statusText == "Turned off")
        #expect(rows[.wifi]?.enabled == false)
        #expect(rows[.wifi]?.state == .unauthorized)
        #expect(rows[.power]?.enabled == true)
    }

    @Test("toggling a source updates and persists enabledSources")
    func toggleSource() throws {
        let (harness, model) = try makeModel()
        model.setEnabled(false, for: .power)
        #expect(harness.coordinator.settings.enabledSources == [.wifi, .usb])
        #expect(model.rows.first { $0.id == .power }?.enabled == false)
        let saved = ConfigStore(directory: harness.directory).load().configuration.settings
        #expect(saved.enabledSources == [.wifi, .usb])

        model.setEnabled(true, for: .power)
        #expect(harness.coordinator.settings.enabledSources == [.wifi, .power, .usb])
    }

    @Test("toggling an unknown source changes nothing")
    func toggleUnknownSource() throws {
        let (harness, model) = try makeModel()
        model.setEnabled(true, for: "missing")
        #expect(harness.coordinator.settings.enabledSources == [.wifi, .power, .usb])
    }

    @Test("summary counts enabled sources")
    func summary() throws {
        let (_, model) = try makeModel(enabled: [.wifi])
        #expect(model.summaryText == "1 of 3 sources on")
    }
}
