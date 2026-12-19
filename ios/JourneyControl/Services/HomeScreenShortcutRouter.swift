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
