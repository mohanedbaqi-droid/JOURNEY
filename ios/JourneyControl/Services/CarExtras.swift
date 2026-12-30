import Foundation
import CoreLocation
import UserNotifications

// 2.4.133: backup/restore, monthly report, share the car's location and the
// "you left something on" reminder. All on the phone; nothing new from the car.

private func journeyNotify(_ id: String, _ title: String, _ body: String, category: String? = nil) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    // 2.4.152: with more than one car, say which car.
    let cars = CarProfiles.all
    if cars.count > 1, let car = cars.first(where: { id.hasSuffix($0.deviceID) }) { content.subtitle = car.name }
    content.sound = .default
    content.threadIdentifier = "journey.care"
    if let category { content.categoryIdentifier = category }
    UNUserNotificationCenter.current().addLogged(UNNotificationRequest(identifier: id, content: content, trigger: nil))
}

private func settingOn(_ key: String) -> Bool {
    UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
}

// MARK: - Backup

/// One JSON file with the fuel log, battery history, maintenance and all trips.
/// A copy is written every day to the app's Documents folder (visible in the
/// Files app, under "On My iPhone › JOURNEY", and included in the iPhone's
/// iCloud backup). The user can also export it anywhere (iCloud Drive, etc.)
/// and restore from it on a new phone.
@MainActor
enum JourneyBackup {
    private struct Archive: Codable {
        var version = 1
        var created = Date()
        var fuelPrice: Double
        var tankLiters: Double
        var care: [String: Data]
        var tracks: [String: Data]
        var premiumPrice: Double?
        var usesPremium: Bool?
    }

    static var backupFolder: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Backups", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func read(_ folder: URL) -> [String: Data] {
        var out: [String: Data] = [:]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for f in files where f.pathExtension == "json" {
            if let d = try? Data(contentsOf: f) { out[f.lastPathComponent] = d }
        }
        return out
    }

    /// Writes a backup file and returns its URL.
    @discardableResult
    static func makeBackup(into folder: URL? = nil) -> URL? {
        CarCareStore.shared.saveNow()
        TripStore.shared.saveNow()
        let care = CarCareStore.shared
        var archive = Archive(fuelPrice: care.pricePerLiter, tankLiters: care.tankLiters,
                              care: read(CarCareStore.folder), tracks: read(TripStore.folder))
        archive.premiumPrice = CarCareStore.premiumPrice
        archive.usesPremium = care.usesPremium
        guard let data = try? JSONEncoder().encode(archive) else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        let url = (folder ?? backupFolder).appendingPathComponent("Sayarti-IQ-backup-\(f.string(from: Date())).json")
        do { try data.write(to: url, options: .atomic) } catch { return nil }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "journey.backup.lastAt")
        return url
    }

    /// Daily automatic copy; keeps the newest 7.
    static func autoBackupIfDue() {
        let last = UserDefaults.standard.double(forKey: "journey.backup.lastAt")
        guard Date().timeIntervalSince1970 - last > 20 * 3600 else { return }
        guard makeBackup() != nil else { return }
        let files = ((try? FileManager.default.contentsOfDirectory(at: backupFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("JOURNEY-backup-") || $0.lastPathComponent.hasPrefix("Sayarti-IQ-backup-") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in files.dropFirst(7) { try? FileManager.default.removeItem(at: old) }
    }

    static var lastBackupAt: Date? {
        let t = UserDefaults.standard.double(forKey: "journey.backup.lastAt")
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    /// Restores everything from a backup file. Returns a short result text.
    static func restore(from url: URL) -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let archive = try? JSONDecoder().decode(Archive.self, from: data) else {
            return JL("الملف مو نسخة Sayarti IQ صالحة.", "That file isn't a valid Sayarti IQ backup.")
        }
        // Keep a copy of the current data first, in case the restore was a mistake.
        makeBackup()
        let fm = FileManager.default
        try? fm.createDirectory(at: CarCareStore.folder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: TripStore.folder, withIntermediateDirectories: true)
        for (name, d) in archive.care where name.hasSuffix(".json") && !name.contains("/") {
            try? d.write(to: CarCareStore.folder.appendingPathComponent(name), options: .atomic)
        }
        for (name, d) in archive.tracks where name.hasSuffix(".json") && !name.contains("/") {
            try? d.write(to: TripStore.folder.appendingPathComponent(name), options: .atomic)
        }
        CarCareStore.shared.pricePerLiter = archive.fuelPrice
        CarCareStore.shared.tankLiters = archive.tankLiters
        if let p = archive.premiumPrice { CarCareStore.premiumPrice = p }
        if let u = archive.usesPremium { CarCareStore.shared.usesPremium = u }
        CarCareStore.shared.reloadFromDisk()
        CareSync.shared.reset()
        TripStore.shared.reloadFromDisk()
        let f = DateFormatter(); f.dateStyle = .medium
        return JL("رجعت البيانات من نسخة \(f.string(from: archive.created)).", "Restored the backup from \(f.string(from: archive.created)).")
    }
}

// MARK: - Monthly report

@MainActor
enum MonthlyReport {
    struct Summary {
        let month: Date
        let km: Double
        let trips: Int
        let drivingHours: Double
        let topSpeed: Double
        let fuelLiters: Double
        let fuelCost: Double
        let fuelEstimated: Bool
        let refuels: Int
        let restingLow: Double?
        let serviceDue: [String]
    }

    static func monthStart(_ d: Date, offset: Int = 0) -> Date {
        let cal = Calendar.current
        let start = cal.date(from: cal.dateComponents([.year, .month], from: d)) ?? d
        return cal.date(byAdding: .month, value: offset, to: start) ?? start
    }

    static func build(_ id: String, month: Date) -> Summary {
        let from = monthStart(month), to = monthStart(month, offset: 1)
        let trips = TripStore.shared
        let pts = trips.allPoints(id).filter { $0.t >= from.timeIntervalSince1970 && $0.t < to.timeIntervalSince1970 }
        let list = trips.analyse(pts).trips
        let km = list.reduce(0) { $0 + $1.distance } / 1000
        let hours = list.reduce(0) { $0 + $1.duration } / 3600
        let care = CarCareStore.shared
        let fills = care.fuel(id).filter { $0.date >= from && $0.date < to }
        var liters = fills.reduce(0) { $0 + $1.liters }
        var cost = fills.reduce(0) { $0 + $1.cost }
        var estimated = false
        if fills.isEmpty && km > 0 {
            liters = km * care.consumptionOrDefault(id) / 100
            cost = liters * care.estimatePrice
            estimated = true
        }
        let rest = care.battery(id).filter { !$0.running && $0.v > 9 && $0.t >= from.timeIntervalSince1970 && $0.t < to.timeIntervalSince1970 }
        let due = care.maintenance(id).filter { care.usage(id, $0).fraction >= 1 }.map { CarCareStore.maintenanceTitle($0.id) }
        return Summary(month: from, km: km, trips: list.count, drivingHours: hours,
                    topSpeed: list.map(\.maxSpeed).max() ?? 0, fuelLiters: liters, fuelCost: cost,
                    fuelEstimated: estimated, refuels: fills.count, restingLow: rest.map(\.v).min(), serviceDue: due)
    }

    static func monthName(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: JL("ar", "en"))
        f.dateFormat = "LLLL yyyy"
        return f.string(from: d)
    }

    /// On the first wake-up of a new month, send last month's summary once.
    static func sendIfDue(_ id: String) {
        guard settingOn("journey.settings.monthlyReport") else { return }
        let last = monthStart(Date(), offset: -1)
        let key = "journey.report.sent.\(id)"
        let stamp = Int(last.timeIntervalSince1970)
        guard UserDefaults.standard.integer(forKey: key) != stamp else { return }
        let r = build(id, month: last)
        UserDefaults.standard.set(stamp, forKey: key)
        guard r.km > 1 || r.refuels > 0 else { return }
        var body = String(format: JL("%.0f كم بـ %d مشوار • بانزين %@", "%.0f km in %d trips • fuel %@"), r.km, r.trips, CarCareFormat.money(r.fuelCost))
        if r.fuelEstimated { body += JL(" (تقديري)", " (est.)") }
        if let low = r.restingLow { body += String(format: JL(" • أقل بطارية %.1fV", " • lowest battery %.1fV"), low) }
        if !r.serviceDue.isEmpty { body += JL(" • صيانة: ", " • service: ") + r.serviceDue.joined(separator: JL("، ", ", ")) }
        journeyNotify("journey.report.\(id).\(stamp)", JL("تقرير \(monthName(last))", "\(monthName(last)) report"), body)
    }
}

// MARK: - Share the car's location

enum CarLocationShare {
    static func text(name: String, latitude: Double, longitude: Double, at: Date?) -> String {
        let lat = String(format: "%.6f", latitude), lon = String(format: "%.6f", longitude)
        var t = JL("موقع \(name):", "\(name) location:")
        t += "\nhttps://maps.apple.com/?ll=\(lat),\(lon)&q=\(name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "Sayarti IQ")"
        t += "\nhttps://www.google.com/maps/search/?api=1&query=\(lat),\(lon)"
        if let at {
            let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short
            t += JL("\nآخر تحديث: ", "\nUpdated: ") + f.string(from: at)
        }
        return t
    }
}

// MARK: - 2.4.140: "the car stopped reporting" and the night lock reminder

@MainActor
final class CarWatch {
    static let shared = CarWatch()
    private var serverUpSince: Date?
    private var lastTickAt: Date?
    private var staleSent: Set<String> = []
    private let nightKey = "journey.carwatch.nightDay"

    /// Called by the 15 s server watchdog, in the foreground and background.
    func tick() {
        let s = MQTTService.shared
        let now = Date()
        // The watchdog runs every 15 s. A longer gap means iOS had the app
        // asleep: the old connection still says "connected" and every last
        // report looks old, so start counting the 5 minutes again.
        if let last = lastTickAt, now.timeIntervalSince(last) > 45 { serverUpSince = nil }
        lastTickAt = now
        if s.connection == .connected {
            if serverUpSince == nil { serverUpSince = now }
        } else {
            serverUpSince = nil
        }
        for (id, at) in s.lastStateAt {
            let age = now.timeIntervalSince(at)
            // Only when the phone itself has been online for 5 minutes, so a
            // phone without Internet never blames the car.
            if let up = serverUpSince, now.timeIntervalSince(up) >= 300, age >= 900 {
                if settingOn("journey.settings.notifyOffline"), !staleSent.contains(id) {
                    staleSent.insert(id)
                    journeyNotify("journey.offline.\(id)", JL("📡 السيارة ما ترد", "📡 Car not responding"),
                                  JL("القطعة ما ترسل من \(Int(age / 60)) دقيقة. ممكن انقطعت الكهرباء عنها أو الشبكة.", "The car unit has not reported for \(Int(age / 60)) minutes. It may have lost power or signal."))
                }
            } else if age < 120, staleSent.contains(id) {
                staleSent.remove(id)
                journeyNotify("journey.offline.\(id)", JL("✅ السيارة رجعت ترد", "✅ Car is back online"),
                              JL("القطعة رجعت ترسل طبيعي.", "The car unit is reporting again."))
            }
            nightCheck(id: id, age: age, now: now)
            if age < 120 { CarAlerts.shared.check(id: id, state: s.state(for: id), now: now) }
        }
    }

    /// Once a night, from 11 pm: the car is off and not locked.
    private func nightCheck(id: String, age: TimeInterval, now: Date) {
        let cal = Calendar.current
        guard cal.component(.hour, from: now) == 23, age < 900 else { return }
        let day = cal.ordinality(of: .day, in: .era, for: now) ?? 0
        let d = UserDefaults.standard
        guard d.integer(forKey: CarKey.k(nightKey, id)) != day else { return }
        d.set(day, forKey: CarKey.k(nightKey, id))
        guard settingOn("journey.settings.notifyLeave") else { return }
        let st = MQTTService.shared.state(for: id)
        let locked = st.canLockValid ? st.canLocked : st.simulatedLocked
        if !locked && !st.simulatedEngineRunning {
            journeyNotify("journey.night.unlocked.\(id)", JL("🔓 السيارة مو مقفولة", "🔓 Car not locked"),
                          JL("صارت الساعة 11 بالليل والسيارة بعدها مو مقفولة.", "It is 11 pm and the car is still unlocked."), category: "JOURNEY_LOCK")
        }
    }
}

// MARK: - "You left something on" reminder

@MainActor
final class LeaveReminder {
    static let shared = LeaveReminder()

    private struct Park {
        var offSince: TimeInterval
        var sentLights = false
        var sentDoor = false
        var sentUnlocked = false
    }
    private var parks: [String: Park] = [:]
    private var wasRunning: [String: Bool] = [:]

    func ingest(deviceID id: String, state s: VehicleState) {
        guard settingOn("journey.settings.notifyLeave") else { return }
        let now = Date().timeIntervalSince1970
        let running = s.simulatedEngineRunning || (s.rpmValid && s.rpm > 300)
        defer { wasRunning[id] = running }
        if running { parks[id] = nil; return }
        // Start counting only from a real engine-off seen by the app.
        if wasRunning[id] == true && parks[id] == nil { parks[id] = Park(offSince: now) }
        guard var p = parks[id] else { return }
        let off = now - p.offSince
        if !p.sentLights, off >= 60, s.lowBeamOn {
            p.sentLights = true
            journeyNotify("journey.leave.lights.\(id)", JL("💡 الضوء شغال", "💡 Lights left on"),
                          JL("السيارة طافية من دقيقة والضوء بعده شغال. ممكن يخلص البطارية.", "The engine has been off for a minute and the lights are still on. This can drain the battery."))
        }
        if !p.sentDoor, off >= 120, s.doorsValid, s.simulatedDoorsOpen {
            p.sentDoor = true
            journeyNotify("journey.leave.door.\(id)", JL("🚪 باب مفتوح", "🚪 Door open"),
                          JL("السيارة طافية وبعده اكو باب مفتوح.", "The engine is off and a door is still open."))
        }
        if !p.sentUnlocked, off >= 600, !s.simulatedLocked, !s.simulatedDoorsOpen {
            p.sentUnlocked = true
            journeyNotify("journey.leave.unlocked.\(id)", JL("🔓 السيارة مو مقفولة", "🔓 Car not locked"),
                          JL("صار 10 دقايق السيارة طافية ومو مقفولة.", "The car has been off and unlocked for 10 minutes."), category: "JOURNEY_LOCK")
        }
        // Stop watching after an hour parked.
        parks[id] = off > 3600 ? nil : p
    }
}

/// 2.4.237: several saved places per car (home, work, office...).
struct SavedPlace: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var lat: Double
    var lon: Double
    var radius: Double = 300

    static func load(_ carID: String) -> [SavedPlace] {
        let d = UserDefaults.standard
        if let data = d.data(forKey: CarKey.k("journey.alert.places", carID)) {
            return (try? JSONDecoder().decode([SavedPlace].self, from: data)) ?? []
        }
        // The single place saved by earlier versions becomes the first one.
        let latKey = CarKey.k("journey.alert.zoneLat", carID)
        guard d.object(forKey: latKey) != nil else { return [] }
        let radius = d.double(forKey: CarKey.k("journey.alert.zoneRadius", carID))
        return [SavedPlace(id: "old", name: JL("المكان المحفوظ", "Saved place"), lat: d.double(forKey: latKey),
                           lon: d.double(forKey: CarKey.k("journey.alert.zoneLon", carID)), radius: radius > 0 ? radius : 300)]
    }

    static func save(_ list: [SavedPlace], _ carID: String) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: CarKey.k("journey.alert.places", carID))
    }
}

// MARK: - 2.4.147: low fuel, speed, home zone and hot cabin alerts

/// Phone-side alerts, checked every 15 s with the server watchdog.
/// Settings (UserDefaults):
///  journey.alert.lowFuel      Bool, default on (15 %)
///  journey.alert.speedLimit   Int km/h, 0 = off
///  journey.alert.places       saved places (SavedPlace list, JSON)
///  journey.alert.cabinHot     Int °C, 0 = off (default 45)
@MainActor
final class CarAlerts {
    static let shared = CarAlerts()
    private let d = UserDefaults.standard
    private var lowFuelSent: Set<String> = []
    private var speedSentAt: [String: Date] = [:]
    private var inZone: [String: Bool] = [:]
    private var cabinSentAt: [String: Date] = [:]

    func check(id: String, state s: VehicleState, now: Date) {
        lowFuel(id: id, s)
        speed(id: id, s, now: now)
        zone(id: id, s)
        cabin(id: id, s, now: now)
        schedule(id: id, s, now: now)
        CarGuard.shared.check(id: id, state: s, now: now)
    }

    /// Scheduled start, run by the app (settings saved in the My car page).
    private var schedDone: Set<String> = []
    private func schedule(id: String, _ s: VehicleState, now: Date) {
        guard d.bool(forKey: CarKey.k("journey.sched.enabled", id)) else { return }
        let cal = Calendar.current
        let days = d.object(forKey: CarKey.k("journey.sched.days", id)) == nil ? 0x1F : d.integer(forKey: CarKey.k("journey.sched.days", id))
        let hour = d.object(forKey: CarKey.k("journey.sched.hour", id)) == nil ? 7 : d.integer(forKey: CarKey.k("journey.sched.hour", id))
        let minute = d.integer(forKey: CarKey.k("journey.sched.minute", id))
        let wd = cal.component(.weekday, from: now) - 1   // 0 = Sunday
        guard days & (1 << wd) != 0, cal.component(.hour, from: now) == hour, cal.component(.minute, from: now) == minute else { return }
        let key = "\(id).\(cal.ordinality(of: .day, in: .era, for: now) ?? 0)"
        guard !schedDone.contains(key) else { return }
        schedDone.insert(key)
        let running = s.simulatedEngineRunning || (s.rpmValid && s.rpm > 300)
        let moving = (s.speedValid && s.speedKph > 0) || s.gpsSpeed > 3
        let locked = s.canLockValid ? s.canLocked : s.simulatedLocked
        let reason: String? = running ? JL("السيارة شغالة أصلاً", "the car is already running")
            : moving ? JL("السيارة ماشية", "the car is moving")
            : !locked ? JL("السيارة مو مقفولة", "the car is not locked") : nil
        if let reason {
            journeyNotify("journey.sched.\(id)", JL("⏰ التشغيل المجدول ما صار", "⏰ Scheduled start skipped"), reason,
                          category: !locked && !running && !moving ? "JOURNEY_LOCK" : nil)
            return
        }
        let ok = MQTTService.shared.sendESPCommand(VehicleCommand(action: .start), to: id)
        journeyNotify("journey.sched.\(id)", JL("⏰ التشغيل المجدول", "⏰ Scheduled start"),
                      ok ? JL("انرسل أمر تشغيل السيارة.", "The start command was sent.")
                         : JL("ما كدرت أرسل أمر التشغيل، القطعة مو متصلة.", "Could not send the start command: the car unit is not connected."))
    }

    private func lowFuel(id: String, _ s: VehicleState) {
        guard settingOn(CarKey.k("journey.alert.lowFuel", id)), let f = CarCareStore.shared.fuelShown(s, id: id) else { return }
        if f.percent > 20 { lowFuelSent.remove(id); return }
        guard f.percent <= 15, !lowFuelSent.contains(id) else { return }
        lowFuelSent.insert(id)
        let care = CarCareStore.shared
        let liters = Double(f.percent) / 100 * care.tank(id)
        let km = Int(care.rangeKm(id, liters: liters).rounded())
        journeyNotify("journey.alert.fuel.\(id)", JL("⛽️ البانزين قليل", "⛽️ Low fuel"),
                      JL("باقي \(f.percent)% (حوالي \(Int(liters.rounded())) لتر)، تكفي تقريباً \(km) كم.",
                         "\(f.percent)% left (about \(Int(liters.rounded())) L), roughly \(km) km."))
    }

    private func speed(id: String, _ s: VehicleState, now: Date) {
        // On a road with a recorded limit the board raises the alert itself.
        if VehicleNotificationService.shared.roadLimitOn(id), s.roadLimit > 0 { return }
        let limit = d.integer(forKey: CarKey.k("journey.alert.speedLimit", id))
        guard limit > 0 else { return }
        let v = s.speedValid ? s.speedKph : Int(s.gpsSpeed.rounded())
        guard v >= limit else { return }
        if let last = speedSentAt[id], now.timeIntervalSince(last) < 600 { return }
        speedSentAt[id] = now
        journeyNotify("journey.alert.speed.\(id)", JL("🏎️ سرعة عالية", "🏎️ Speeding"),
                      JL("السيارة ماشية \(v) كم/س، أكثر من الحد اللي حطيته (\(limit)).",
                         "The car is doing \(v) km/h, above your limit of \(limit)."))
    }

    private func zone(id: String, _ s: VehicleState) {
        guard s.gpsValid, s.latitude != 0 else { return }
        let here = CLLocation(latitude: s.latitude, longitude: s.longitude)
        for place in SavedPlace.load(id) {
            let key = "\(id).\(place.id)"
            let r = max(place.radius, 100)
            let dist = here.distance(from: CLLocation(latitude: place.lat, longitude: place.lon))
            // 20 % hysteresis so GPS drift at the edge does not flip it.
            let now: Bool
            if dist < r * 0.8 { now = true } else if dist > r * 1.2 { now = false } else { continue }
            let was = inZone[key]
            inZone[key] = now
            guard let was, was != now else { continue }
            journeyNotify("journey.alert.zone.\(key)", now ? JL("🏠 السيارة وصلت", "🏠 Car arrived") : JL("🚗 السيارة طلعت", "🚗 Car left"),
                          now ? JL("السيارة وصلت إلى: \(place.name)", "The car reached: \(place.name)")
                              : JL("السيارة طلعت من: \(place.name)", "The car left: \(place.name)"))
        }
    }

    private func cabin(id: String, _ s: VehicleState, now: Date) {
        let hot = d.object(forKey: CarKey.k("journey.alert.cabinHot", id)) == nil ? 45 : d.integer(forKey: CarKey.k("journey.alert.cabinHot", id))
        guard hot > 0, let t = s.cabinTempC, !s.simulatedEngineRunning else { return }
        guard t >= Double(hot) else { return }
        if let last = cabinSentAt[id], now.timeIntervalSince(last) < 3600 { return }
        cabinSentAt[id] = now
        journeyNotify("journey.alert.cabin.\(id)", JL("🔥 السيارة حارة من جوه", "🔥 Hot cabin"),
                      JL("حرارة داخل السيارة \(Int(t.rounded()))°. تكدر تشغلها عن بعد حتى تبرد قبل ما تطلع.",
                         "Inside the car it is \(Int(t.rounded()))°. You can start it remotely to cool it down first."), category: "JOURNEY_START")
    }
}
