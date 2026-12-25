import SwiftUI

@main
struct JourneyControlApp: App {
    @UIApplicationDelegateAdaptor(JourneyControlAppDelegate.self) private var appDelegate
    @StateObject private var mqtt = MQTTService.shared
    @StateObject private var proximity = ProximityMonitor()
    @StateObject private var devices = DeviceStore()
    @StateObject private var homeShortcuts = HomeScreenShortcutRouter.shared
    @StateObject private var nfcStore = NFCCredentialStore()
    @StateObject private var nfcRouter = NFCLaunchRouter.shared

    init() {
        JourneyI18n.syncWithDevice()
        // Demo mode and the car-shape picker were removed from Settings; clear old choices.
        UserDefaults.standard.set(false, forKey: "journey.demo.enabled")
        UserDefaults.standard.set("front", forKey: "journey.settings.carAppearance")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(mqtt)
                .environmentObject(proximity)
                .environmentObject(devices)
                .environmentObject(homeShortcuts)
                .environmentObject(nfcStore)
                .environmentObject(nfcRouter)
                .onOpenURL { url in
                    if !nfcRouter.route(url) {
                        _ = homeShortcuts.route(url)
                    }
                }
        }
    }
}
