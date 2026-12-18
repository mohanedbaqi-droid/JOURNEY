import CoreLocation
import Foundation

/// 2.4.127: keeps the app running in the background so the server connection
/// stays open and vehicle notifications (door, engine, lights, lock) are raised
/// by the app itself while it is closed.
///
/// The app is signed with a third-party certificate, so our server cannot send
/// Apple push notifications to it. Instead a low-accuracy background location
/// session (cell towers, not GPS) keeps iOS from suspending the app, the same
/// way tracking apps stay alive. Significant-location monitoring relaunches the
/// app after iOS terminates it.
@MainActor
final class BackgroundKeepAlive: NSObject, CLLocationManagerDelegate {
    static let shared = BackgroundKeepAlive()
    nonisolated static let enabledKey = "journey.settings.backgroundAlive"

    private let manager = CLLocationManager()
    private var running = false

    var enabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    var hasAlwaysPermission: Bool { manager.authorizationStatus == .authorizedAlways }

    private override init() {
        super.init()
        manager.delegate = self
        // 2.4.129: 3 km accuracy let iOS suspend the app (and its server
        // link). 100 m keeps it running; iOS still uses Wi-Fi and cell
        // towers for this, not continuous GPS.
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 200
        manager.pausesLocationUpdatesAutomatically = false
        manager.activityType = .other
    }

    /// Start or stop the background session to match the setting and permission.
    func apply() {
        guard enabled else { stop(); return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestAlwaysAuthorization()
        case .authorizedWhenInUse:
            // iOS shows the "Always" upgrade prompt once; until then the
            // session still runs (with the blue location indicator).
            manager.requestAlwaysAuthorization()
            start()
        case .authorizedAlways:
            start()
        default:
            stop()
        }
    }

    private func start() {
        guard !running else { return }
        running = true
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = false
        manager.startUpdatingLocation()
        manager.startMonitoringSignificantLocationChanges()
    }

    func stop() {
        guard running else { return }
        running = false
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        manager.allowsBackgroundLocationUpdates = false
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.apply() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor in MQTTService.shared.ensureCloudConnected(staleAfter: 20) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
