import AppIntents
import Foundation

/// 2.4.130: Siri and Shortcuts. "Hey Siri, lock JOURNEY", "car status", ...
/// The commands reuse the widget path (JourneyWidgetActions), so they go over
/// Bluetooth when near and the server when away, exactly like the app.
@MainActor
private func siriDeviceID() -> String? { DeviceStore().selectedDevice?.deviceID }

@MainActor
private func siriText(_ ar: String, _ en: String) -> String {
    UserDefaults.standard.string(forKey: "journey.settings.language") == "en" ? en : ar
}

@MainActor
private func siriRun(_ action: String) async -> String {
    guard let id = siriDeviceID() else { return siriText("ما اكو سيارة مضافة بالتطبيق.", "No car is set up in the app.") }
    await JourneyWidgetActions.run(action, deviceID: id)
    return JourneyWidgetStore.status(deviceID: id, at: Date()) ?? siriText("تم.", "Done.")
}

struct SiriLockCarIntent: AppIntent {
    static var title: LocalizedStringResource = "قفل السيارة"
    static var description = IntentDescription("يقفل سيارة Sayarti IQ.")
    static var openAppWhenRun = false
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await siriRun("lock")))
    }
}

struct SiriUnlockCarIntent: AppIntent {
    static var title: LocalizedStringResource = "فتح السيارة"
    static var description = IntentDescription("يفتح أقفال سيارة Sayarti IQ.")
    static var openAppWhenRun = false
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await siriRun("unlock")))
    }
}

struct SiriStartCarIntent: AppIntent {
    static var title: LocalizedStringResource = "تشغيل السيارة"
    static var description = IntentDescription("يشغّل السيارة بعد تأكيد Face ID.")
    // Face ID needs the app on screen.
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: await siriRun("remote_start")))
    }
}

struct SiriCarStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "حالة السيارة"
    static var description = IntentDescription("يكلك القفل والبانزين والبطارية والمحرك.")
    static var openAppWhenRun = false
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let id = siriDeviceID() else {
            return .result(dialog: IntentDialog(stringLiteral: siriText("ما اكو سيارة مضافة بالتطبيق.", "No car is set up in the app.")))
        }
        await JourneyWidgetActions.run("refresh", deviceID: id)
        let v = MQTTService.shared.state(for: id)
        var parts: [String] = []
        if v.canLockValid || v.doorsValid {
            let locked = v.canLockValid ? v.canLocked : v.simulatedLocked
            parts.append(locked ? siriText("السيارة مقفولة", "The car is locked") : siriText("السيارة مفتوحة", "The car is unlocked"))
        }
        if v.rpmValid {
            parts.append(v.simulatedEngineRunning ? siriText("المحرك شغال", "the engine is running") : siriText("المحرك طافي", "the engine is off"))
        }
        if v.fuelLevelValid { parts.append(siriText("البانزين \(v.fuelLevelPercent) بالمية", "fuel \(v.fuelLevelPercent) percent")) }
        if v.batteryVoltage > 0 { parts.append(siriText(String(format: "البطارية %.1f فولت", v.batteryVoltage), String(format: "battery %.1f volts", v.batteryVoltage))) }
        if v.doorsValid && v.doorOpenMask & v.doorKnownMask != 0 { parts.append(siriText("وأكو باب مفتوح", "and a door is open")) }
        let text = parts.isEmpty ? siriText("ما وصلت قراءة من السيارة هسه.", "No reading from the car right now.") : parts.joined(separator: siriText("، ", ", ")) + "."
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct SiriMessageError: Error, CustomLocalizedStringResourceConvertible {
    let text: String
    var localizedStringResource: LocalizedStringResource { LocalizedStringResource(stringLiteral: text) }
}

struct SiriFindCarIntent: AppIntent {
    static var title: LocalizedStringResource = "وين سيارتي"
    static var description = IntentDescription("يفتح موقع السيارة بالخرائط.")
    static var openAppWhenRun = false
    @MainActor func perform() async throws -> some IntentResult & OpensIntent {
        guard let id = siriDeviceID() else {
            throw SiriMessageError(text: siriText("ما اكو سيارة مضافة بالتطبيق.", "No car is set up in the app."))
        }
        let v = MQTTService.shared.state(for: id)
        var lat = v.latitude, lon = v.longitude
        if abs(lat) < 0.0001 && abs(lon) < 0.0001, let last = TripStore.shared.allPoints(id).last { lat = last.lat; lon = last.lon }
        guard abs(lat) > 0.0001 || abs(lon) > 0.0001,
              let url = URL(string: "https://maps.apple.com/?ll=\(lat),\(lon)&q=Sayarti IQ") else {
            throw SiriMessageError(text: siriText("ما عندي موقع للسيارة بعد.", "I don't have the car's location yet."))
        }
        return .result(opensIntent: OpenURLIntent(url))
    }
}

struct JourneySiriShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SiriLockCarIntent(),
                    phrases: ["اقفل \(.applicationName)", "قفل سيارة \(.applicationName)", "Lock \(.applicationName)", "Lock my car with \(.applicationName)"],
                    shortTitle: "قفل السيارة", systemImageName: "lock.fill")
        AppShortcut(intent: SiriUnlockCarIntent(),
                    phrases: ["افتح \(.applicationName)", "فتح سيارة \(.applicationName)", "Unlock \(.applicationName)", "Unlock my car with \(.applicationName)"],
                    shortTitle: "فتح السيارة", systemImageName: "lock.open.fill")
        AppShortcut(intent: SiriStartCarIntent(),
                    phrases: ["شغل \(.applicationName)", "تشغيل سيارة \(.applicationName)", "Start \(.applicationName)", "Start my car with \(.applicationName)"],
                    shortTitle: "تشغيل السيارة", systemImageName: "engine.combustion.fill")
        AppShortcut(intent: SiriCarStatusIntent(),
                    phrases: ["حالة \(.applicationName)", "شلون سيارة \(.applicationName)", "\(.applicationName) status", "How is my car in \(.applicationName)"],
                    shortTitle: "حالة السيارة", systemImageName: "car.fill")
        AppShortcut(intent: SiriFindCarIntent(),
                    phrases: ["وين \(.applicationName)", "وين سيارتي ب\(.applicationName)", "Where is my car in \(.applicationName)", "Find \(.applicationName)"],
                    shortTitle: "وين سيارتي", systemImageName: "location.fill")
    }
}
