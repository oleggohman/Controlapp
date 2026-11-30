import AppKit
import SwiftUI
import ControlPlaneKit
import ControlPlaneUI

/// Owns the single live coordinator: starts it at launch and stops it on quit.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = ControlPlaneCoordinator.live()
    let loginItems: any LoginItemService = MainAppLoginItemService()
    private(set) lazy var menuBarModel = MenuBarModel(coordinator: coordinator)

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await coordinator.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        coordinator.stop()
    }
}

/// Menu-bar app: the menu-bar extra is always present; the main window opens on demand
/// ("Open ControlPlane…") and is not shown at launch.
@main
struct ControlPlaneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent(model: appDelegate.menuBarModel)
        } label: {
            MenuBarLabel(model: appDelegate.menuBarModel)
        }
        .menuBarExtraStyle(.menu)

        Window("ControlPlane", id: MainWindow.sceneID) {
            MainWindow(coordinator: appDelegate.coordinator, loginItems: appDelegate.loginItems)
        }
        .defaultLaunchBehavior(.suppressed)
        .windowResizability(.contentMinSize)
    }
}
