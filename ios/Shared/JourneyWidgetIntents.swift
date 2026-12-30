import AppIntents
import Foundation

struct JourneyLockIntent: AppIntent {
    static var title: LocalizedStringResource = "قفل سيارة Sayarti IQ"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    @Parameter(title: "Vehicle") var deviceID: String
    init() { deviceID = "" }
    init(deviceID: String) { self.deviceID = deviceID }
    @MainActor func perform() async throws -> some IntentResult {
        if JourneyWidgetStore.read()?.demoMode == true {
            _ = JourneyWidgetStore.applyDemoLock(true)
        } else {
            #if JOURNEY_APP
            await JourneyWidgetActions.run("lock", deviceID: deviceID)
            #else
            // The extension must never send a physical vehicle command.
            // Live-car controls use a deep link to the enrolled host app.
            JourneyWidgetStore.setStatus(deviceID: deviceID, message: itr("افتح Sayarti IQ للتحكم بالسيارة الحقيقية", "Open Sayarti IQ to control the real car"))
            #endif
        }
        return .result()
    }
}
struct JourneyUnlockIntent: AppIntent {
    static var title: LocalizedStringResource = "فتح سيارة Sayarti IQ"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    @Parameter(title: "Vehicle") var deviceID: String
    init() { deviceID = "" }
    init(deviceID: String) { self.deviceID = deviceID }
    @MainActor func perform() async throws -> some IntentResult {
        if JourneyWidgetStore.read()?.demoMode == true {
            _ = JourneyWidgetStore.applyDemoLock(false)
        } else {
            #if JOURNEY_APP
            await JourneyWidgetActions.run("unlock", deviceID: deviceID)
            #else
            JourneyWidgetStore.setStatus(deviceID: deviceID, message: itr("افتح Sayarti IQ للتحكم بالسيارة الحقيقية", "Open Sayarti IQ to control the real car"))
            #endif
        }
        return .result()
    }
}
struct JourneyStartIntent: AppIntent {
    static var title: LocalizedStringResource = "تشغيل Sayarti IQ بعد Face ID"
    // Fresh biometric authorization requires the app's foreground authentication UI.
    static var openAppWhenRun = true
    static var isDiscoverable = false
    @Parameter(title: "Vehicle") var deviceID: String
    init() { deviceID = "" }
    init(deviceID: String) { self.deviceID = deviceID }
    @MainActor func perform() async throws -> some IntentResult {
        #if JOURNEY_APP
        await JourneyWidgetActions.run("remote_start", deviceID: deviceID)
        #endif
        return .result()
    }
}
struct JourneyRefreshIntent: AppIntent {
    static var title: LocalizedStringResource = "تحديث بيانات Sayarti IQ"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    @Parameter(title: "Vehicle") var deviceID: String
    init() { deviceID = "" }
    init(deviceID: String) { self.deviceID = deviceID }
    @MainActor func perform() async throws -> some IntentResult {
        #if JOURNEY_APP
        await JourneyWidgetActions.run("refresh", deviceID: deviceID)
        #else
        JourneyWidgetStore.setStatus(deviceID: deviceID, message: itr("تعذر التحديث بالخلفية؛ راجع توقيع التطبيق والويدجيت", "Background refresh failed; check app and widget signing"))
        #endif
        return .result()
    }
}
// ActivityKit buttons run in the containing JOURNEY app process, even while
// its UI is not foreground. This is important: the extension never has
// access to the enrolled BLE/MQTT transport or owner credentials.
struct JourneyActivityLockIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "قفل السيارة من شاشة القفل"
    static var openAppWhenRun = false
    static var isDiscoverable = false

    @Parameter(title: "Vehicle") var deviceID: String

    init() { deviceID = "" }
    init(deviceID: String) { self.deviceID = deviceID }

    @MainActor func perform() async throws -> some IntentResult {
        #if JOURNEY_APP
        await JourneyWidgetActions.run("lock", deviceID: deviceID)
        #endif
        return .result()
    }
}

struct JourneyActivityUnlockIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "فتح السيارة من شاشة القفل"
    static var openAppWhenRun = false
    static var isDiscoverable = false

    @Parameter(title: "Vehicle") var deviceID: String

    init() { deviceID = "" }
    init(deviceID: String) { self.deviceID = deviceID }

    @MainActor func perform() async throws -> some IntentResult {
        #if JOURNEY_APP
        await JourneyWidgetActions.run("unlock", deviceID: deviceID)
        #endif
        return .result()
    }
}

// Control Centre and the Action button. LiveActivityIntent makes iOS run these
// in the app's process, which holds the enrolled connection to the car.
struct JourneyControlLockIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "قفل السيارة (مركز التحكم)"
    static var openAppWhenRun = false
    static var isDiscoverable = false

    @MainActor func perform() async throws -> some IntentResult {
        #if JOURNEY_APP
        if let id = JourneyWidgetStore.read()?.deviceID { await JourneyWidgetActions.run("lock", deviceID: id) }
        #endif
        return .result()
    }
}

struct JourneyControlUnlockIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "فتح السيارة (مركز التحكم)"
    static var openAppWhenRun = false
    static var isDiscoverable = false
    // Opening the car asks for the phone to be unlocked first.
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        #if JOURNEY_APP
        if let id = JourneyWidgetStore.read()?.deviceID { await JourneyWidgetActions.run("unlock", deviceID: id) }
        #endif
        return .result()
    }
}

#if JOURNEY_APP
// App-process execution reuses the enrolled phone identity and its existing BLE connection.
extension JourneyLockIntent: ForegroundContinuableIntent {}
extension JourneyUnlockIntent: ForegroundContinuableIntent {}
extension JourneyRefreshIntent: ForegroundContinuableIntent {}
#endif

private func itr(_ ar: String, _ en: String) -> String {
    JourneyWidgetStore.languageCode == "ar" ? ar : JourneyI18n.tr(en, code: JourneyWidgetStore.languageCode)
}
