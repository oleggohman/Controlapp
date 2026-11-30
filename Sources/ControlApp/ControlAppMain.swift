import AppKit
import SwiftUI
import ControlAppKit
import ControlAppUI

/// Owns the single live coordinator: starts it at launch and stops it on quit.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = ControlAppCoordinator.live()
    let loginItems: any LoginItemService = MainAppLoginItemService()
    /// Starts Sparkle's scheduled checks; shared by the General pane and the menu.
    let updates = UpdatesSettingsModel(controller: SparkleUpdateController())
    private(set) lazy var menuBarModel = MenuBarModel(coordinator: coordinator, updates: updates)

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await coordinator.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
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
                updates: appDelegate.updates
            )
        }
        .defaultLaunchBehavior(.suppressed)
        .windowResizability(.contentMinSize)
    }
}
