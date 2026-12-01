import AppKit
import SwiftUI
import ControlAppKit

/// Warning banner for a source whose rules are ignored; unauthorized sources link to System Settings.
struct SourceAlertBanner: View {
    let alert: RuleSourceAlert

    var body: some View {
        let unauthorized = if case .unauthorized = alert { true } else { false }
        CAAlertBanner(.warning, title: alert.title, message: alert.message,
                      actionTitle: unauthorized ? "Open System Settings" : nil,
                      action: unauthorized ? { NSWorkspace.shared.open(EvidenceSourcesModel.locationServicesSettingsURL) } : nil)
    }
}

/// Success or failure of "Test action".
struct ActionTestBanner: View {
    let result: ActionTestResult
    var onDismiss: (() -> Void)?

    var body: some View {
        CAAlertBanner(result.isSuccess ? .success : .error, title: title, message: result.message,
                      actionTitle: onDismiss == nil ? nil : "Dismiss", action: onDismiss)
    }

    private var title: String {
        result.isSuccess ? "Test succeeded" : "Test failed"
    }
}
