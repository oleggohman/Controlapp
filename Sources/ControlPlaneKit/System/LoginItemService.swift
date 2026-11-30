import Foundation
import ServiceManagement

/// Registers the app to start at login. Injectable so the General pane can be tested without touching the system.
@MainActor
public protocol LoginItemService: AnyObject {
    /// Whether the app is currently registered (or awaiting the user's approval) as a login item.
    var isEnabled: Bool { get }
    /// Registers or unregisters the login item; throws when the system refuses.
    func setEnabled(_ enabled: Bool) throws
}

/// `LoginItemService` backed by `SMAppService.mainApp`. Thin adapter, not unit-tested.
@MainActor
public final class MainAppLoginItemService: LoginItemService {
    public init() {}

    public var isEnabled: Bool {
        switch SMAppService.mainApp.status {
        case .enabled, .requiresApproval: true
        default: false
        }
    }

    public func setEnabled(_ enabled: Bool) throws {
        guard enabled != isEnabled else { return }
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
