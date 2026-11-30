import CoreLocation
import Foundation

/// Location permission state, as far as reading Wi-Fi names is concerned.
public enum LocationAuthorization: Hashable, Sendable {
    case notDetermined
    case denied
    case restricted
    case authorized
}

/// Reports and requests Location permission (macOS hides Wi-Fi SSID/BSSID without it).
@MainActor
public protocol LocationAuthorizer: AnyObject {
    var authorization: LocationAuthorization { get }
    /// Shows the system prompt when the user has not decided yet.
    func requestAuthorization()
}

/// `LocationAuthorizer` backed by `CLLocationManager`. Thin adapter, not unit-tested.
@MainActor
public final class CoreLocationAuthorizer: LocationAuthorizer {
    // Kept alive for the lifetime of the authorizer; a released manager dismisses its prompt.
    private let manager = CLLocationManager()

    public init() {}

    public var authorization: LocationAuthorization {
        switch manager.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .denied: return .denied
        case .restricted: return .restricted
        case .authorizedAlways, .authorizedWhenInUse: return .authorized
        @unknown default: return .denied
        }
    }

    public func requestAuthorization() {
        manager.requestWhenInUseAuthorization()
    }
}
