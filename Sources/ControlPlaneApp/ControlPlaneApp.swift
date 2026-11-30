import SwiftUI
import ControlPlaneKit

/// Placeholder menu-bar app; the real UI arrives in later tasks.
@main
struct ControlPlaneApp: App {
    var body: some Scene {
        MenuBarExtra("ControlPlane", systemImage: "switch.2") {
            Button("Quit ControlPlane") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}
