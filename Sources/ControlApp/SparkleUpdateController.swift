import Foundation
import ControlAppKit
import Sparkle

/// `UpdateController` backed by Sparkle's standard updater (feed, schedule and dialogs come from Info.plist
/// and Sparkle's own UI). A thin adapter: the logic around it lives in `UpdatesSettingsModel`.
@MainActor
final class SparkleUpdateController: NSObject, UpdateController {
    var onChange: (@MainActor () -> Void)?

    private var controller: SPUStandardUpdaterController!
    private var observations: [NSKeyValueObservation] = []

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        let updater = controller.updater
        observations = [
            updater.observe(\.canCheckForUpdates) { [weak self] _, _ in self?.changed() },
            updater.observe(\.automaticallyChecksForUpdates) { [weak self] _, _ in self?.changed() },
            updater.observe(\.automaticallyDownloadsUpdates) { [weak self] _, _ in self?.changed() },
            updater.observe(\.lastUpdateCheckDate) { [weak self] _, _ in self?.changed() },
        ]
    }

    var automaticallyChecksForUpdates: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    var automaticallyDownloadsUpdates: Bool {
        get { controller.updater.automaticallyDownloadsUpdates }
        set { controller.updater.automaticallyDownloadsUpdates = newValue }
    }

    var canCheckForUpdates: Bool { controller.updater.canCheckForUpdates }

    var lastUpdateCheckDate: Date? { controller.updater.lastUpdateCheckDate }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    /// KVO may call back on any thread; `onChange` runs on the main actor.
    private nonisolated func changed() {
        if Thread.isMainThread {
            MainActor.assumeIsolated { onChange?() }
        } else {
            Task { @MainActor in self.onChange?() }
        }
    }
}

extension SparkleUpdateController: SPUStandardUserDriverDelegate {
    /// Menu-bar app without a Dock icon: let Sparkle show scheduled updates without stealing focus.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}
