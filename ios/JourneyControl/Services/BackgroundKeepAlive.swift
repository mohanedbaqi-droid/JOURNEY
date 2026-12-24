import BackgroundTasks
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
        BackgroundLog.log("keep-alive start auth=\(manager.authorizationStatus.rawValue)")
        running = true
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = false
        manager.startUpdatingLocation()
        manager.startMonitoringSignificantLocationChanges()
    }

    func stop() {
        guard running else { return }
        BackgroundLog.log("keep-alive stop")
        running = false
        manager.stopUpdatingLocation()
        manager.stopMonitoringSignificantLocationChanges()
        manager.allowsBackgroundLocationUpdates = false
    }

    // MARK: 2.4.130 extra wake-ups when iOS has stopped the app

    /// A 150 m circle around the parked car. iOS relaunches the app when the
    /// phone enters or leaves it, even after the app was closed, so the server
    /// link (and the car's queued events) come back right when you walk to or
    /// away from the car.
    private var regionCenter: CLLocation?
    func updateCarRegion(latitude: Double, longitude: Double) {
        guard enabled, hasAlwaysPermission,
              CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        let here = CLLocation(latitude: latitude, longitude: longitude)
        if let c = regionCenter, c.distance(from: here) < 60 { return }
        regionCenter = here
        for r in manager.monitoredRegions where r.identifier == "journey.car" { manager.stopMonitoring(for: r) }
        let region = CLCircularRegion(center: here.coordinate, radius: 150, identifier: "journey.car")
        region.notifyOnEntry = true
        region.notifyOnExit = true
        manager.startMonitoring(for: region)
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        BackgroundLog.log("car region enter")
        Task { @MainActor in MQTTService.shared.ensureCloudConnected(staleAfter: 20) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        BackgroundLog.log("car region exit")
        Task { @MainActor in MQTTService.shared.ensureCloudConnected(staleAfter: 20) }
    }

    /// Background App Refresh: iOS wakes the app now and then (about every
    /// 15-60 minutes, its choice) to fetch the car's queued events.
    nonisolated static let refreshID = "com.punisher.sayartiiq.refresh"
    nonisolated static func registerBackgroundRefresh() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshID, using: nil) { task in
            BackgroundLog.log("background refresh wake")
            scheduleBackgroundRefresh()
            task.expirationHandler = { task.setTaskCompleted(success: false) }
            Task { @MainActor in
                MQTTService.shared.ensureCloudConnected(staleAfter: 20)
                try? await Task.sleep(for: .seconds(20))
                task.setTaskCompleted(success: true)
            }
        }
    }
    nonisolated static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        BackgroundLog.log("location auth=\(manager.authorizationStatus.rawValue)")
        Task { @MainActor in self.apply() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let acc = locations.last?.horizontalAccuracy ?? -1
        Task { @MainActor in
            BackgroundLog.shared.noteLocation(accuracy: acc)
            MQTTService.shared.ensureCloudConnected(staleAfter: 20)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        BackgroundLog.log("location error: \(error.localizedDescription)")
    }

    nonisolated func locationManagerDidPauseLocationUpdates(_ manager: CLLocationManager) {
        BackgroundLog.log("location PAUSED by iOS")
    }

    nonisolated func locationManagerDidResumeLocationUpdates(_ manager: CLLocationManager) {
        BackgroundLog.log("location resumed")
    }
}
