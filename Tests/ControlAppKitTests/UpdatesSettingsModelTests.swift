import Foundation
import Testing
@testable import ControlAppKit

/// In-memory updater; `simulateChange` mimics Sparkle changing a value on its own.
@MainActor
final class FakeUpdateController: UpdateController {
    var automaticallyChecksForUpdates: Bool
    var automaticallyDownloadsUpdates: Bool
    var canCheckForUpdates: Bool
    var lastUpdateCheckDate: Date?
    var pendingUpdateVersion: String?
    var onChange: (@MainActor () -> Void)?
    private(set) var checkCount = 0

    init(automaticallyChecks: Bool = true, automaticallyDownloads: Bool = false,
         canCheck: Bool = true, lastCheck: Date? = nil) {
        automaticallyChecksForUpdates = automaticallyChecks
        automaticallyDownloadsUpdates = automaticallyDownloads
        canCheckForUpdates = canCheck
        lastUpdateCheckDate = lastCheck
    }

    func checkForUpdates() {
        checkCount += 1
    }

    func simulateChange(_ change: (FakeUpdateController) -> Void) {
        change(self)
        onChange?()
    }
}

/// 2027-01-15 08:00:00 UTC.
private let checkDate = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("UpdatesSettingsModel")
@MainActor
struct UpdatesSettingsModelTests {
    private func makeModel(_ controller: FakeUpdateController) -> UpdatesSettingsModel {
        UpdatesSettingsModel(controller: controller, timeZone: TimeZone(identifier: "UTC")!)
    }

    // MARK: Toggles

    @Test("automatic checks read and write through the controller")
    func automaticChecks() {
        let controller = FakeUpdateController(automaticallyChecks: true)
        let model = makeModel(controller)
        #expect(model.automaticallyChecksForUpdates)
        model.automaticallyChecksForUpdates = false
        #expect(controller.automaticallyChecksForUpdates == false)
        #expect(model.automaticallyChecksForUpdates == false)
    }

    @Test("automatic install reads and writes through the controller")
    func automaticDownloads() {
        let controller = FakeUpdateController(automaticallyDownloads: false)
        let model = makeModel(controller)
        #expect(model.automaticallyDownloadsUpdates == false)
        model.automaticallyDownloadsUpdates = true
        #expect(controller.automaticallyDownloadsUpdates)
        #expect(model.automaticallyDownloadsUpdates)
    }

    @Test("install automatically is disabled while automatic checks are off")
    func automaticDownloadsDependsOnChecks() {
        let controller = FakeUpdateController(automaticallyChecks: true)
        let model = makeModel(controller)
        #expect(model.canChangeAutomaticDownloads)
        model.automaticallyChecksForUpdates = false
        #expect(model.canChangeAutomaticDownloads == false)
    }

    @Test("writing install automatically is ignored while automatic checks are off")
    func automaticDownloadsIgnoredWhenDisabled() {
        let controller = FakeUpdateController(automaticallyChecks: false, automaticallyDownloads: false)
        let model = makeModel(controller)
        model.automaticallyDownloadsUpdates = true
        #expect(controller.automaticallyDownloadsUpdates == false)
        #expect(model.automaticallyDownloadsUpdates == false)
    }

    // MARK: Check Now

    @Test("Check Now is enabled only when the updater can check", arguments: [true, false])
    func checkNowEnablement(canCheck: Bool) {
        let model = makeModel(FakeUpdateController(canCheck: canCheck))
        #expect(model.canCheckForUpdates == canCheck)
    }

    @Test("Check Now starts a check when allowed")
    func checkNowStartsCheck() {
        let controller = FakeUpdateController(canCheck: true)
        makeModel(controller).checkForUpdates()
        #expect(controller.checkCount == 1)
    }

    @Test("Check Now does nothing while a check is not possible")
    func checkNowIgnoredWhenDisabled() {
        let controller = FakeUpdateController(canCheck: false)
        makeModel(controller).checkForUpdates()
        #expect(controller.checkCount == 0)
    }

    // MARK: Last check

    @Test("last check text says never before the first check")
    func lastCheckNever() {
        let model = makeModel(FakeUpdateController(lastCheck: nil))
        #expect(model.lastCheckText == "Last checked: never")
    }

    @Test("last check text shows the date and time")
    func lastCheckDate() {
        let model = makeModel(FakeUpdateController(lastCheck: checkDate))
        #expect(model.lastCheckText == "Last checked: Jan 15, 2027 at 08:00")
    }

    @Test("without an injected time zone the last check text follows time zone changes after launch")
    func lastCheckFollowsTimeZoneChanges() {
        // Stands in for the user changing the system time zone (the suite runs serially).
        let saved = ProcessInfo.processInfo.environment["TZ"]
        func setSystemTimeZone(_ identifier: String?) {
            if let identifier { setenv("TZ", identifier, 1) } else { unsetenv("TZ") }
            NSTimeZone.resetSystemTimeZone()
        }
        defer { setSystemTimeZone(saved) }
        setSystemTimeZone("UTC")
        let model = UpdatesSettingsModel(controller: FakeUpdateController(lastCheck: checkDate))
        #expect(model.lastCheckText == "Last checked: Jan 15, 2027 at 08:00")
        setSystemTimeZone("Asia/Tokyo")
        #expect(model.lastCheckText == "Last checked: Jan 15, 2027 at 17:00")
    }

    // MARK: Controller changes

    @Test("the model follows changes the updater makes on its own")
    func followsControllerChanges() {
        let controller = FakeUpdateController(automaticallyChecks: true, canCheck: true, lastCheck: nil)
        let model = makeModel(controller)
        controller.simulateChange {
            $0.canCheckForUpdates = false
            $0.automaticallyChecksForUpdates = false
            $0.automaticallyDownloadsUpdates = true
            $0.lastUpdateCheckDate = checkDate
        }
        #expect(model.canCheckForUpdates == false)
        #expect(model.automaticallyChecksForUpdates == false)
        #expect(model.automaticallyDownloadsUpdates)
        #expect(model.lastCheckText == "Last checked: Jan 15, 2027 at 08:00")
    }

    // MARK: Pending update

    @Test("the model mirrors the update the updater found in the background and clears it again")
    func mirrorsPendingUpdate() {
        let controller = FakeUpdateController()
        let model = makeModel(controller)
        #expect(model.pendingUpdateVersion == nil)
        controller.simulateChange { $0.pendingUpdateVersion = "1.0.1" }
        #expect(model.pendingUpdateVersion == "1.0.1")
        controller.simulateChange { $0.pendingUpdateVersion = nil }
        #expect(model.pendingUpdateVersion == nil)
    }

    @Test("a newly found update is announced once, not on every later change")
    func announcesPendingUpdateOnce() {
        let controller = FakeUpdateController()
        let model = makeModel(controller)
        var announced: [String] = []
        model.onUpdateAvailable = { announced.append($0) }

        controller.simulateChange { $0.pendingUpdateVersion = "1.0.1" }
        controller.simulateChange { $0.canCheckForUpdates = false }
        model.refresh()
        #expect(announced == ["1.0.1"])

        // Dismissed, then found again by a later scheduled check: a new announcement.
        controller.simulateChange { $0.pendingUpdateVersion = nil }
        controller.simulateChange { $0.pendingUpdateVersion = "1.0.2" }
        #expect(announced == ["1.0.1", "1.0.2"])
    }

    // MARK: Updater configuration

    @Test("the real updater is used only in a bundle that names a feed", arguments: [
        ("me.ohlz.ControlApp", "https://example.com/appcast.xml", true),
        (nil, "https://example.com/appcast.xml", false),
        ("me.ohlz.ControlApp", nil, false),
        ("me.ohlz.ControlApp", "", false),
        (nil, nil, false),
    ] as [(String?, String?, Bool)])
    func updaterConfiguration(bundleIdentifier: String?, feedURL: String?, expected: Bool) {
        #expect(UpdaterConfiguration.canStartUpdater(bundleIdentifier: bundleIdentifier, feedURL: feedURL) == expected)
    }

    @Test("a scheduled update is left to Sparkle's alert unless it would take focus", arguments: [
        (false, true), (true, false),
    ])
    func scheduledUpdateFocus(immediateFocus: Bool, expected: Bool) {
        #expect(UpdaterConfiguration.standardDriverShowsScheduledUpdate(inImmediateFocus: immediateFocus) == expected)
    }

    @Test("a click on the update notification opens the update; other notifications do not", arguments: [
        (UpdateNotification.category, true, 1),
        ("", true, 0),
        ("something-else", true, 0),
        (UpdateNotification.category, false, 0),
    ])
    func notificationClick(category: String, canCheck: Bool, expectedChecks: Int) {
        let controller = FakeUpdateController(canCheck: canCheck)
        makeModel(controller).handleNotificationClick(category: category)
        #expect(controller.checkCount == expectedChecks)
    }

    // MARK: NoUpdateController

    @Test("NoUpdateController cannot check and keeps toggles in memory")
    func noUpdateController() {
        let controller = NoUpdateController()
        let model = UpdatesSettingsModel(controller: controller)
        #expect(model.canCheckForUpdates == false)
        model.automaticallyChecksForUpdates = false
        #expect(controller.automaticallyChecksForUpdates == false)
        model.checkForUpdates()
        #expect(model.pendingUpdateVersion == nil)
        #expect(model.lastCheckText == "Last checked: never")
    }
}
