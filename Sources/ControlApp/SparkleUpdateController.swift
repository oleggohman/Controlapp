import Foundation
import ControlAppKit
import Sparkle

/// `UpdateController` backed by Sparkle's standard updater (feed, schedule and dialogs come from Info.plist
/// and Sparkle's own UI). A thin adapter: the logic around it lives in `UpdatesSettingsModel`.
@MainActor
final class SparkleUpdateController: NSObject, UpdateController {
    var onChange: (@MainActor () -> Void)?
    private(set) var pendingUpdateVersion: String? {
        didSet {
            if pendingUpdateVersion != oldValue { onChange?() }
        }
    }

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
    /// Menu-bar app without a Dock icon: Sparkle shows scheduled updates without stealing focus (its alert opens
    /// behind other apps, or not at all near launch, see below), and `pendingUpdateVersion` lets the app point
    /// at it (menu item, notification).
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Within a few seconds of the updater's start (an overdue check at login) Sparkle would activate the app
    /// and show the alert in front. Declining makes it show nothing; it still reports the update through
    /// `standardUserDriverWillHandleShowingUpdate`, and `checkForUpdates` opens the alert when the user asks.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        UpdaterConfiguration.standardDriverShowsScheduledUpdate(inImmediateFocus: immediateFocus)
    }

    /// Sparkle calls the user driver delegate on the main thread.
    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        // A check the user started shows its alert in front: nothing to point at.
        guard !state.userInitiated else { return }
        let version = update.displayVersionString
        MainActor.assumeIsolated { pendingUpdateVersion = version }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { pendingUpdateVersion = nil }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { pendingUpdateVersion = nil }
    }
}
