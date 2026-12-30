import Foundation
import UserNotifications

/// Sends one concise local notification for meaningful vehicle-state changes.
/// MQTT remains the source of truth: a command is only announced after the ESP
/// publishes the updated state back to the app.
@MainActor
final class VehicleNotificationService {
    static let shared = VehicleNotificationService()

    private let defaults = UserDefaults.standard
    private let proximityNearKey = "journey.notification.proximity.near"

    private init() {}

    private func settingEnabled(_ key: String, default defaultValue: Bool) -> Bool {
        if defaults.object(forKey: key) == nil { return defaultValue }
        return defaults.bool(forKey: key)
    }

    private var engineNotificationsEnabled: Bool { settingEnabled("journey.settings.notifyEngine", default: true) }
    private var keylessNotificationsEnabled: Bool { settingEnabled("journey.settings.notifyKeyless", default: true) }
    private var lockNotificationsEnabled: Bool { settingEnabled("journey.settings.notifyLocks", default: true) }
    private var obdNotificationsEnabled: Bool { settingEnabled("journey.settings.notifyOBD", default: false) }
    private var theftNotificationsEnabled: Bool { settingEnabled("journey.settings.notifyTheft", default: true) }

    /// On unless the owner switches it off.
    private func harshOn(_ base: String, _ deviceID: String) -> Bool {
        defaults.object(forKey: CarKey.k(base, deviceID)) == nil || defaults.bool(forKey: CarKey.k(base, deviceID))
    }

    private func eventAllowed(_ type: String) -> Bool {
        if type.hasPrefix("engine_") { return engineNotificationsEnabled }
        if type.hasPrefix("keyless_presence") { return keylessNotificationsEnabled }
        if type.hasPrefix("keyless_lock") || type == "keyless_unlock" { return lockNotificationsEnabled }
        if type.hasPrefix("obd_") { return obdNotificationsEnabled }
        if type.hasPrefix("theft_") { return theftNotificationsEnabled }
        return true
    }

    @discardableResult
    func notifyVehicleEvent(id: String, type: String, text: String, vehicleName: String,
                            date: Date? = nil, coolantC: Int? = nil,
                            deviceID: String, currentCoolantC: Int? = nil) -> Bool {
        guard !id.isEmpty else { return false }
        // Disabled notification categories still ACK their event to stop ESP replay.
        guard eventAllowed(type) else { return true }
        let key = "journey.vehicle.event.delivered.\(id)"
        if defaults.bool(forKey: key) { return true }

        // 2.4.215: follow this phone's limits, and one alert per five minutes.
        if type == "coolant_high" || type == "rpm_high" {
            let value = reading(in: text) ?? Double(coolantC ?? 0)
            let limit = type == "rpm_high" ? rpmLimit(deviceID) : coolantLimit(deviceID)
            if limit == 0 || (value > 0 && Int(value) < limit) || !claimAlert(type, vehicleName, at: date ?? Date()) {
                defaults.set(true, forKey: key)
                return true
            }
        }

        // 13.68: hard braking / hard acceleration, each with its own switch.
        if type == "harsh_brake" && !harshOn("journey.alert.harshBrake", deviceID)
            || type == "harsh_accel" && !harshOn("journey.alert.harshAccel", deviceID) {
            defaults.set(true, forKey: key)
            return true
        }

        if type == "road_limit", !roadLimitOn(deviceID) {
            defaults.set(true, forKey: key)
            return true
        }

        // 2.4.140: the start log is recorded silently; only a weak start alerts.
        if type == "battery_start" {
            let nums = text.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }.filter { $0 > 5 && $0 < 20 }
            let rest = nums.first ?? 0
            let low = nums.count > 1 ? nums[1] : 0
            if rest > 0 { CarCareStore.shared.addStart(rest: rest, low: low) }
            if !(low > 0 && low < 9.6) {
                defaults.set(true, forKey: key)
                return true
            }
        }
        if type == "keyless_presence_near" {
            if defaults.bool(forKey: proximityNearKey) {
                defaults.set(true, forKey: key)
                return true
            }
            defaults.set(true, forKey: proximityNearKey)
        } else if type == "keyless_presence_far" {
            if !defaults.bool(forKey: proximityNearKey) {
                defaults.set(true, forKey: key)
                return true
            }
            defaults.set(false, forKey: proximityNearKey)
        }

        let content = UNMutableNotificationContent()
        content.title = vehicleName
        content.body = body(type: type, text: text, coolantC: coolantC, date: date, currentCoolantC: currentCoolantC)
        content.sound = .default
        if type.hasPrefix("theft_") {
            content.title = "🚨 " + vehicleName
            content.interruptionLevel = .active
            content.relevanceScore = 1
        }
        content.threadIdentifier = "journey.vehicle.events"
        content.categoryIdentifier = "JOURNEY_VEHICLE"
        let request = UNNotificationRequest(identifier: "journey.event.\(id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().addLogged(request)
        defaults.set(true, forKey: key)
        return true
    }

    /// The notification text, with the reading and the time of the event when known.
    func coolantLimit(_ id: String) -> Int {
        defaults.object(forKey: CarKey.k("journey.alert.coolantLimit", id)) as? Int ?? 105
    }

    func roadLimitOn(_ id: String) -> Bool {
        defaults.object(forKey: CarKey.k("journey.alert.roadLimit", id)) as? Bool ?? true
    }

    func rpmLimit(_ id: String) -> Int {
        defaults.object(forKey: CarKey.k("journey.alert.rpmLimit", id)) as? Int ?? 0
    }

    private func claimAlert(_ type: String, _ vehicle: String, at date: Date) -> Bool {
        let key = "journey.alert.last.\(type).\(vehicle)"
        if abs(date.timeIntervalSince1970 - defaults.double(forKey: key)) < 300 { return false }
        defaults.set(date.timeIntervalSince1970, forKey: key)
        return true
    }

    // The board writes the reading inside its own text.
    private func reading(in text: String) -> Double? {
        text.split(whereSeparator: { !"0123456789.".contains($0) }).last.flatMap { Double($0) }
    }

    /// Keeps a number with its unit in one piece inside right-to-left text.
    private func isolated(_ line: String, _ part: String) -> String {
        line.replacingOccurrences(of: part, with: "\u{2066}" + part + "\u{2069}")
    }

    private func body(type: String, text: String, coolantC: Int?, date: Date?, currentCoolantC: Int?) -> String {
        let reading = reading(in: text)
        var line = type.hasPrefix("esp_temperature_") || text.isEmpty ? eventText(for: type) : text
        if type == "coolant_high" {
            line = eventText(for: type)
            if let value = reading.map({ Int($0) }) ?? coolantC, value > 0 {
                line = coolantLine(value)
            }
        } else if type == "road_limit" {
            // The board's text carries two numbers: the limit, then the speed.
            let n = text.split(whereSeparator: { !"0123456789".contains($0) }).compactMap { Int($0) }
            if n.count == 2 {
                line = isolated(JL("عبرت سرعة الشارع (\(n[0])): سرعتك \(n[1]) كم/س", "Over the road limit (\(n[0])): you are doing \(n[1]) km/h"), "\(n[1])")
            }
        } else if type == "harsh_brake" || type == "harsh_accel" {
            // The board's text carries two speeds: before, then after.
            let n = text.split(whereSeparator: { !"0123456789".contains($0) }).compactMap { Int($0) }
            if n.count == 2 {
                line = type == "harsh_brake"
                    ? isolated(JL("بريك قوي: من \(n[0]) إلى \(n[1]) كم/س", "Hard braking: \(n[0]) to \(n[1]) km/h"), "\(n[1])")
                    : isolated(JL("تسارع عالي: من \(n[0]) إلى \(n[1]) كم/س", "Hard acceleration: \(n[0]) to \(n[1]) km/h"), "\(n[1])")
            }
        } else if type == "rpm_high", let rpm = reading {
            line = rpmLine(Int(rpm))
        } else if type == "battery_low", let volts = reading {
            let shown = String(format: "%.1f", volts)
            line = isolated(JL("فولت بطارية السيارة واطي: \(shown) V", "Low vehicle battery voltage: \(shown) V"), "\(shown) V")
        }
        guard let date else { return rightToLeft(line) }
        line += " — \u{2068}" + timeText(date) + "\u{2069}"
        // An alert that arrives late also says what the engine reads now.
        if type == "coolant_high", Date().timeIntervalSince(date) > 120, let now = currentCoolantC, now > 0 {
            line += " — " + isolated(JL("وهسه \(now)°C", "now \(now)°C"), "\(now)°C")
        }
        return rightToLeft(line)
    }

    private func coolantLine(_ value: Int) -> String {
        isolated(JL("حرارة المحرك ارتفعت: \(value)°C", "Engine temperature is high: \(value)°C"), "\(value)°C")
    }

    private func rpmLine(_ value: Int) -> String {
        isolated(JL("الرون تجاوز الحد: \(value) RPM", "RPM above the limit: \(value) RPM"), "\(value) RPM")
    }

    private func rightToLeft(_ line: String) -> String {
        ["ar", "ckb", "fa"].contains(JourneyI18n.code) ? "\u{200F}" + line : line
    }

    private func timeText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: JourneyI18n.code)
        formatter.dateStyle = Calendar.current.isDateInToday(date) ? .none : .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }

    /// 2.4.130: automatic fuel log.
    func notifyRefuel(carID: String, entryDate: TimeInterval, liters: Double, cost: Double) {
        let content = UNMutableNotificationContent()
        content.title = JL("تعبئة بانزين", "Refuel")
        content.body = JL("انضاف تقريباً \(Int(liters.rounded())) لتر. شنو نوع البانزين؟ اسحب الإشعار واختار: عادي \(Int(CarCareStore.shared.pricePerLiter))، محسن \(Int(CarCareStore.premiumPrice))، أو ما فولت.",
                          "About \(Int(liters.rounded())) L added. Which petrol? Pull down this notification: regular \(Int(CarCareStore.shared.pricePerLiter)), premium \(Int(CarCareStore.premiumPrice)), or I did not refuel.")
        content.sound = .default
        content.categoryIdentifier = "JOURNEY_REFUEL"
        content.userInfo = ["journey.refuel.car": carID, "journey.refuel.ts": entryDate]
        content.threadIdentifier = "journey.care"
        UNUserNotificationCenter.current().addLogged(UNNotificationRequest(identifier: "journey.refuel.\(Int(Date().timeIntervalSince1970 / 1200))", content: content, trigger: nil))
    }

    func notifyMaintenance(_ title: String, carID: String) {
        let content = UNMutableNotificationContent()
        content.userInfo = ["journey.car": carID]
        content.title = JL("موعد صيانة", "Maintenance due")
        content.body = JL("صار وقت: \(title)", "Due now: \(title)")
        content.sound = .default
        content.threadIdentifier = "journey.care"
        UNUserNotificationCenter.current().addLogged(UNNotificationRequest(identifier: "journey.maint.\(carID).\(title)", content: content, trigger: nil))
    }

    private func eventText(for type: String) -> String {
        switch type {
        case "engine_started_obd": return JL("تم تشغيل السيارة", "Engine started")
        case "engine_stopped_obd": return JL("تم إطفاء السيارة", "Engine stopped")
        case "esp_temperature_high": return JL("تنبيه: حرارة شريحة البورد مرتفعة — افحص التهوية", "Warning: high board chip temperature — check ventilation")
        case "esp_temperature_critical": return JL("تحذير: حرارة شريحة البورد مرتفعة جداً — افحص التهوية والتغذية", "Warning: very high board chip temperature — check ventilation and power")
        case "coolant_high": return JL("تحذير: حرارة المحرك مرتفعة", "Warning: high engine temperature")
        case "harsh_brake": return JL("بريك قوي", "Hard braking")
        case "harsh_accel": return JL("تسارع عالي", "Hard acceleration")
        case "battery_start": return JL("التشغيل كان ضعيف، افحص البطارية", "Weak engine start, check the battery")
        case "battery_low": return JL("تحذير: فولت بطارية السيارة منخفض", "Warning: low vehicle battery voltage")
        case "theft_door_open": return JL("تنبيه: انفتح باب والسيارة مقفولة", "Alert: a door opened while the car is locked")
        case "theft_engine_start": return JL("تنبيه: السيارة اشتغلت وتلفونك مو قريب", "Alert: the engine started without your phone nearby")
        case "theft_moved": return JL("تنبيه: السيارة تحركت وهي طافية", "Alert: the car moved while switched off")
        case "keyless_presence_near": return JL("اقتربت من السيارة — تم اكتشاف الهاتف", "Approaching vehicle — phone detected")
        case "keyless_presence_far": return JL("ابتعدت عن السيارة — خرج الهاتف من نطاق القرب", "Leaving vehicle — phone outside proximity range")
        case "keyless_unlock": return JL("اقتربت من السيارة — تم فتح السيارة", "Approaching vehicle — vehicle unlocked")
        case "keyless_lock", "keyless_lock_departure": return JL("ابتعدت عن السيارة — تم قفل السيارة", "Leaving vehicle — vehicle locked")
        default: return JL("يوجد تحديث جديد من السيارة", "New vehicle update")
        }
    }

    func notifyChanges(from old: VehicleState?, to new: VehicleState, vehicleName: String, deviceID: String) {
        // The first packet only establishes the baseline; it is not an event.
        guard let old else { return }

        var changes: [String] = []
        // KR20: keyless notifications come ONLY from ESP events with stable IDs.
        // Never derive lock/unlock from simulatedLocked, BLE reconnects, or
        // repeated lastEvent telemetry. CAN lock state is displayed separately.
        if old.simulatedDoorsOpen != new.simulatedDoorsOpen {
            changes.append(new.simulatedDoorsOpen ? JL("الباب مفتوح", "Door open") : JL("الأبواب مغلقة", "Doors closed"))
        }
        // Engine start/stop notifications come only from explicit OBD events.
        // Transient OBD timeouts must not generate false shutdown/start alerts.
        // Remote power pulses are diagnostic data, not push notifications.
        if old.headlightsOn != new.headlightsOn {
            changes.append(new.headlightsOn ? JL("اللايت اشتغل", "Lights on") : JL("اللايت انطفأ", "Lights off"))
        }
        if old.leftSignalOn != new.leftSignalOn || old.rightSignalOn != new.rightSignalOn {
            changes.append(signalText(left: new.leftSignalOn, right: new.rightSignalOn))
        }
        if old.hornActive != new.hornActive, new.hornActive {
            changes.append(JL("الإنذار يعمل", "Alarm active"))
        }
        if obdNotificationsEnabled && old.obdConnected != new.obdConnected {
            changes.append(new.obdConnected ? JL("OBD متصل", "OBD connected") : JL("OBD انقطع", "OBD disconnected"))
        }
        // Online is derived from BLE/MQTT heartbeat and may flap on reconnects.
        // Never issue local push notifications for online/offline transitions:
        // keep connectivity visible in the UI, but avoid repetitive "Vehicle online".
        // Important vehicle events still use notifyVehicleEvent with stable IDs.
        if old.diagnosticCodes != new.diagnosticCodes, !new.diagnosticCodes.isEmpty {
            changes.append(JL("ظهر كود فحص جديد", "New diagnostic code detected"))
        }
        let hot = coolantLimit(deviceID)
        if hot > 0, old.coolantC < hot, new.coolantC >= hot, claimAlert("coolant_high", vehicleName, at: Date()) {
            changes.append(rightToLeft(coolantLine(new.coolantC) + " — \u{2068}" + timeText(Date()) + "\u{2069}"))
        }
        let revs = rpmLimit(deviceID)
        if revs > 0, old.rpm < revs, new.rpm >= revs, claimAlert("rpm_high", vehicleName, at: Date()) {
            changes.append(rightToLeft(rpmLine(new.rpm) + " — \u{2068}" + timeText(Date()) + "\u{2069}"))
        }

        guard !changes.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = vehicleName
        content.body = changes.prefix(3).joined(separator: " • ")
        content.sound = .default
        content.threadIdentifier = "journey.vehicle"
        content.categoryIdentifier = "JOURNEY_VEHICLE"

        let request = UNNotificationRequest(
            identifier: "journey.vehicle.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().addLogged(request)
    }


    func notifyKeylessDeparture(vehicleName: String, lockDelaySeconds: Int) {
        guard keylessNotificationsEnabled else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["journey.keyless.departure"])
        let content = UNMutableNotificationContent()
        content.title = vehicleName
        content.body = JL("ابتعد الهاتف أو انقطع BLE. سيقفل البورد السيارة بعد \(lockDelaySeconds) ثانية إذا لم يرجع اتصال القرب.", "The phone moved away or BLE disconnected. The board will lock the vehicle after \(lockDelaySeconds) seconds unless proximity returns.")
        content.sound = .default
        content.threadIdentifier = "journey.keyless"
        let request = UNNotificationRequest(identifier: "journey.keyless.departure", content: content, trigger: nil)
        center.addLogged(request)
    }

    func clearKeylessDepartureNotice() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["journey.keyless.departure"])
        center.removeDeliveredNotifications(withIdentifiers: ["journey.keyless.departure"])
    }
    private func signalText(left: Bool, right: Bool) -> String {
        switch (left, right) {
        case (true, true): return JL("الإشارتان تعملان", "Both turn signals active")
        case (true, false): return JL("إشارة اليسار تعمل", "Left turn signal active")
        case (false, true): return JL("إشارة اليمين تعمل", "Right turn signal active")
        case (false, false): return JL("الإشارات انطفأت", "Turn signals off")
        }
    }
}
