import AppKit
import SwiftUI
import UserNotifications
import ControlAppKit
import ControlAppUI

/// Owns the single live coordinator: starts it at launch and stops it on quit.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = ControlAppCoordinator.live()
    let loginItems: any LoginItemService = MainAppLoginItemService()
    /// Starts Sparkle's scheduled checks; shared by the General pane and the menu.
    let updates = UpdatesSettingsModel(controller: AppDelegate.makeUpdateController())
    private(set) lazy var menuBarModel = MenuBarModel(coordinator: coordinator, updates: updates)
    /// The notification center keeps its delegate weakly.
    private var notificationResponder: UpdateNotificationResponder?

    /// Sparkle in the app bundle; an updater that never checks for an unbundled development run
    /// (`swift run ControlApp`), where Sparkle could not start and would show an error alert at every launch.
    private static func makeUpdateController() -> any UpdateController {
        let feedURL = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
        guard UpdaterConfiguration.canStartUpdater(
            bundleIdentifier: Bundle.main.bundleIdentifier, feedURL: feedURL) else {
            return NoUpdateController()
        }
        return SparkleUpdateController()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        updates.onUpdateAvailable = { [coordinator] version in
            coordinator.notifyUpdateAvailable(version: version)
        }
        // UNUserNotificationCenter traps outside an app bundle (e.g. `swift run`).
        if Bundle.main.bundleIdentifier != nil {
            let responder = UpdateNotificationResponder { [updates] category in
                updates.handleNotificationClick(category: category)
            }
            notificationResponder = responder
            UNUserNotificationCenter.current().delegate = responder
        }
        Task { await coordinator.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // An interval still within its commit delay; the window that staged it is usually closed by now.
        coordinator.commitPendingEdits()
        coordinator.stop()
    }
}

/// Menu-bar app: the menu-bar extra is always present; the main window opens on demand
/// ("Open ControlApp…") and is not shown at launch.
@main
struct ControlAppMain: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent(model: appDelegate.menuBarModel)
        } label: {
            MenuBarLabel(model: appDelegate.menuBarModel)
        }
        .menuBarExtraStyle(.menu)

        Window("ControlApp", id: MainWindow.sceneID) {
            MainWindow(
                coordinator: appDelegate.coordinator,
                loginItems: appDelegate.loginItems,
                updates: appDelegate.updates,
                versionText: AppVersion.currentCompact
            )
        }
        .defaultLaunchBehavior(.suppressed)
        .windowResizability(.contentMinSize)
    }
}
