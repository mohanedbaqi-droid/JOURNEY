import Combine
import Foundation
import UIKit
import UserNotifications

enum HomeScreenShortcut: Equatable {
    case lockPreview
    case unlockPreview
    case startPreview

    init?(shortcutItem: UIApplicationShortcutItem) {
        switch shortcutItem.type {
        case "com.example.JourneyControlBench.preview.lock":
            self = .lockPreview
        case "com.example.JourneyControlBench.preview.unlock":
            self = .unlockPreview
        default:
            return nil
        }
    }

    init?(url: URL) {
        guard url.scheme?.lowercased() == "journeycontrol",
              url.host?.lowercased() == "widget" else { return nil }

        switch url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased() {
        case "lock": self = .lockPreview
        case "unlock": self = .unlockPreview
        case "start": self = .startPreview
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .lockPreview: return JL("قفل السيارة", "Lock vehicle")
        case .unlockPreview: return JL("فتح السيارة", "Unlock vehicle")
        case .startPreview: return JL("تشغيل السيارة", "Start vehicle")
        }
    }

    var action: BenchAction {
        switch self {
        case .lockPreview: return .lock
        case .unlockPreview: return .unlock
        case .startPreview: return .start
        }
    }
}

final class HomeScreenShortcutRouter: ObservableObject {
    static let shared = HomeScreenShortcutRouter()

    @Published private(set) var pendingShortcut: HomeScreenShortcut?

    private init() {}

    @discardableResult
    func route(_ shortcutItem: UIApplicationShortcutItem) -> Bool {
        guard let shortcut = HomeScreenShortcut(shortcutItem: shortcutItem) else { return false }
        pendingShortcut = shortcut
        return true
    }

    @discardableResult
    func route(_ url: URL) -> Bool {
        guard let shortcut = HomeScreenShortcut(url: url) else { return false }
        pendingShortcut = shortcut
        return true
    }

    func consume() -> HomeScreenShortcut? {
        defer { pendingShortcut = nil }
        return pendingShortcut
    }

    func clear() {
        pendingShortcut = nil
    }
}

final class JourneyControlAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let keys = launchOptions?.keys.map(\.rawValue).joined(separator: ",") ?? ""
        BackgroundLog.log("LAUNCH \(keys.isEmpty ? "normal" : keys)")
        // Activate the paired-watch transport on every iPhone launch,
        // including launches initiated in the background by WatchConnectivity.
        Task { @MainActor in JourneyWatchBridge.shared.activate() }
        // 2.4.130: periodic background wake-ups for the car's queued events.
        BackgroundKeepAlive.registerBackgroundRefresh()
        BackgroundKeepAlive.scheduleBackgroundRefresh()
        // 2.4.127: also runs when iOS relaunches the app in the background
        // for a location change, so the server link comes back by itself.
        Task { @MainActor in
            BackgroundKeepAlive.shared.apply()
            MQTTService.shared.ensureCloudConnected(staleAfter: 20)
        }
        let notificationCenter = UNUserNotificationCenter.current()
        notificationCenter.delegate = self
        // 2.4.150: buttons on car alerts. They need the phone unlocked.
        let start = UNNotificationAction(identifier: "journey.action.start", title: JL("شغّل السيارة", "Start the car"), options: [.authenticationRequired])
        let lock = UNNotificationAction(identifier: "journey.action.lock", title: JL("اقفل", "Lock"), options: [.authenticationRequired])
        let unlock = UNNotificationAction(identifier: "journey.action.unlock", title: JL("افتح", "Unlock"), options: [.authenticationRequired, .destructive])
        // 2.4.160: which petrol was it? Buttons on the refuel notification.
        let regular = UNNotificationAction(identifier: "journey.refuel.regular", title: JL("عادي", "Regular"), options: [])
        let premium = UNNotificationAction(identifier: "journey.refuel.premium", title: JL("محسن", "Premium"), options: [])
        let notRefuel = UNNotificationAction(identifier: "journey.refuel.none", title: JL("ما فولت", "I did not refuel"), options: [.destructive])
        notificationCenter.setNotificationCategories([
            UNNotificationCategory(identifier: "JOURNEY_START", actions: [start], intentIdentifiers: []),
            UNNotificationCategory(identifier: "JOURNEY_LOCK", actions: [lock, unlock], intentIdentifiers: []),
            UNNotificationCategory(identifier: "JOURNEY_REFUEL", actions: [regular, premium, notRefuel], intentIdentifiers: []),
        ])
        notificationCenter.requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
        if let shortcutItem = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
            DispatchQueue.main.async {
                _ = HomeScreenShortcutRouter.shared.route(shortcutItem)
            }
        }
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
        BackgroundLog.log("TERMINATE")
    }

    func applicationDidReceiveMemoryWarning(_ application: UIApplication) {
        BackgroundLog.log("memory warning")
    }

    func applicationProtectedDataWillBecomeUnavailable(_ application: UIApplication) {
        BackgroundLog.log("phone locked")
    }

    func applicationProtectedDataDidBecomeAvailable(_ application: UIApplication) {
        BackgroundLog.log("phone unlocked")
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let refuelInfo = response.notification.request.content.userInfo
        if response.actionIdentifier.hasPrefix("journey.refuel."),
           let carID = refuelInfo["journey.refuel.car"] as? String,
           let entryTS = refuelInfo["journey.refuel.ts"] as? Double {
            let kind = response.actionIdentifier
            Task { @MainActor in
                let care = CarCareStore.shared
                if kind == "journey.refuel.regular" {
                    care.setFuelPrice(carID, ts: entryTS, price: care.pricePerLiter)
                } else if kind == "journey.refuel.premium" {
                    care.setFuelPrice(carID, ts: entryTS, price: CarCareStore.premiumPrice)
                } else if kind == "journey.refuel.none" {
                    care.deleteFuel(carID, ts: entryTS)
                }
                care.saveNow()
                completionHandler()
            }
            return
        }
        // 2.4.167: a plain tap on the refuel notification asks inside the app.
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let carID = refuelInfo["journey.refuel.car"] as? String,
           let entryTS = refuelInfo["journey.refuel.ts"] as? Double {
            DispatchQueue.main.async {
                RefuelPrompt.shared.request = RefuelRequest(car: carID, ts: entryTS)
                completionHandler()
            }
            return
        }
        let actionMap: [String: BenchAction] = ["journey.action.start": .start, "journey.action.lock": .lock, "journey.action.unlock": .unlock]
        if let action = actionMap[response.actionIdentifier] {
            Task { @MainActor in
                await Self.runNotificationAction(action)
                completionHandler()
            }
            return
        }
        let watchStart = response.notification.request.content.userInfo[
            "journey.watch.startRequest"
        ] as? Bool == true
        if watchStart {
            DispatchQueue.main.async {
                if let url = URL(string: "journeycontrol://widget/start") {
                    _ = HomeScreenShortcutRouter.shared.route(url)
                }
                completionHandler()
            }
        } else {
            completionHandler()
        }
    }

    /// Sends the command from a notification button; if the link is down it
    /// reconnects once and tries again, then tells the user the result.
    @MainActor
    static func runNotificationAction(_ action: BenchAction) async {
        guard let id = DeviceStore().selectedDevice?.deviceID else { return }
        let mqtt = MQTTService.shared
        var ok = mqtt.send(action, to: id)
        if !ok {
            mqtt.ensureCloudConnected(staleAfter: 0)
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            ok = mqtt.send(action, to: id)
        }
        let name: String
        switch action {
        case .start: name = JL("التشغيل", "Start")
        case .lock: name = JL("القفل", "Lock")
        default: name = JL("الفتح", "Unlock")
        }
        let content = UNMutableNotificationContent()
        content.title = "Sayarti IQ"
        content.body = ok ? JL("انرسل أمر \(name).", "\(name) command sent.") : JL("ما انرسل أمر \(name)، السيارة مو متصلة.", "\(name) command not sent: the car is not connected.")
        content.threadIdentifier = "journey.care"
        let result = UNNotificationRequest(identifier: "journey.action.result", content: content, trigger: nil)
        NotificationLog.shared.record(result)
        try? await UNUserNotificationCenter.current().add(result)
    }

    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        DispatchQueue.main.async {
            completionHandler(HomeScreenShortcutRouter.shared.route(shortcutItem))
        }
    }
}
