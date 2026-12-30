import SwiftUI
import UserNotifications
import CoreLocation

// 2.4.254: the car's papers, the report for the mechanic, and three alerts:
// what a trip cost, a weak battery, and a car left with someone else.

private func moreNotify(_ id: String, _ title: String, _ body: String, trigger: UNNotificationTrigger? = nil) {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    content.sound = .default
    let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
    // A booked reminder is not in the in-app list until it has happened.
    if trigger == nil { UNUserNotificationCenter.current().addLogged(request) }
    else { UNUserNotificationCenter.current().add(CarTag.stamp(request)) }
}

// MARK: - Papers

enum CarPaper: String, CaseIterable, Identifiable {
    case annual, licence, insurance
    var id: String { rawValue }

    var title: String {
        switch self {
        case .annual: return JL("السنوية", "Registration")
        case .licence: return JL("إجازة السوق", "Driving licence")
        case .insurance: return JL("التأمين", "Insurance")
        }
    }

    private func key(_ car: String) -> String { CarKey.k("journey.papers." + rawValue, car) }

    func date(_ car: String) -> Date? {
        let t = UserDefaults.standard.double(forKey: key(car))
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    /// Saves the day it runs out and books a reminder a month before and on the day.
    func set(_ car: String, _ date: Date?) {
        UserDefaults.standard.set(date?.timeIntervalSince1970 ?? 0, forKey: key(car))
        let center = UNUserNotificationCenter.current()
        let ids = ["journey.paper.\(car).\(rawValue).30", "journey.paper.\(car).\(rawValue).0"]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard let date else { return }
        for (id, before) in zip(ids, [30, 0]) {
            guard let day = Calendar.current.date(byAdding: .day, value: -before, to: date) else { continue }
            var parts = Calendar.current.dateComponents([.year, .month, .day], from: day)
            parts.hour = 9
            guard let at = Calendar.current.date(from: parts), at > Date() else { continue }
            moreNotify(id, "📄 " + title,
                       before > 0 ? JL("تخلص بعد شهر.", "Runs out in a month.") : JL("تخلص اليوم.", "Runs out today."),
                       trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        }
    }
}

struct CarPapersSection: View {
    let deviceID: String
    @State var revision = 0

    var body: some View {
        Section {
            ForEach(CarPaper.allCases) { paper in
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(paper.title, isOn: Binding(
                        get: { _ = revision; return paper.date(deviceID) != nil },
                        set: { on in
                            paper.set(deviceID, on ? Calendar.current.date(byAdding: .year, value: 1, to: Date()) : nil)
                            revision += 1
                        }))
                    if let date = paper.date(deviceID) {
                        DatePicker(JL("تخلص بتاريخ", "Runs out on"), selection: Binding(
                            get: { date },
                            set: { paper.set(deviceID, $0); revision += 1 }), displayedComponents: .date)
                        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: date).day ?? 0
                        Text(days >= 0 ? JL("باقي \(days) يوم", "\(days) days left") : JL("خلصت من \(-days) يوم", "Ran out \(-days) days ago"))
                            .font(.caption.bold())
                            .foregroundStyle(days < 0 ? Color.red : (days <= 30 ? Color.orange : Color.green))
                    }
                }
            }
        } header: {
            Label(JL("أوراق السيارة", "Car papers"), systemImage: "doc.text.fill")
        } footer: {
            Text(JL("يوصلك تذكير قبل شهر وبيوم الانتهاء.", "You are reminded a month before and on the day."))
        }
    }
}

// MARK: - Report for the mechanic

@MainActor
enum WorkshopReport {
    static func text(_ car: String) -> String {
        let care = CarCareStore.shared
        let s = MQTTService.shared.state(for: car)
        let day = DateFormatter(); day.dateFormat = "d/M/yyyy"
        var lines = [JL("تقرير السيارة — Sayarti IQ", "Car report — Sayarti IQ"), day.string(from: Date())]
        if let km = care.odometer(car) { lines.append(JL("العداد: ", "Odometer: ") + String(format: "%.0f", km) + JL(" كم", " km")) }
        if s.batteryVoltage > 6 { lines.append(JL("فولت البطارية: ", "Battery: ") + String(format: "%.1f V", s.batteryVoltage)) }

        var seen = Set<String>()
        let codes = (s.diagnosticCodes + s.pendingCodes + s.permanentCodes).filter { seen.insert($0).inserted }
        lines.append("")
        lines.append(JL("الأعطال:", "Fault codes:"))
        if codes.isEmpty { lines.append(JL("ماكو أعطال مقروءة", "None read")) }
        for code in codes {
            let e = TroubleCodeDictionary.describe(code)
            var kinds: [String] = []
            if s.diagnosticCodes.contains(code) { kinds.append(JL("مخزن", "stored")) }
            if s.pendingCodes.contains(code) { kinds.append(JL("معلق", "pending")) }
            if s.permanentCodes.contains(code) { kinds.append(JL("دائم", "permanent")) }
            lines.append("• \(e.code) (\(kinds.joined(separator: JL("، ", ", ")))) — \(e.title)")
        }

        let history = s.dtcHist.split(separator: ";")
            .map { $0.split(separator: "|", omittingEmptySubsequences: false).map(String.init) }
            .filter { $0.count >= 4 }
        if !history.isEmpty {
            func date(_ epoch: String) -> String? {
                guard let seconds = TimeInterval(epoch), seconds > 0 else { return nil }
                return day.string(from: Date(timeIntervalSince1970: seconds))
            }
            lines.append("")
            lines.append(JL("سجل الأخطاء:", "Fault history:"))
            var listed = Set<String>()
            for entry in history where listed.insert(entry[1]).inserted {
                let e = TroubleCodeDictionary.describe(entry[1])
                let times = history.filter { $0[1] == entry[1] }
                var line = "• \(e.code) — \(e.title)"
                if times.count > 1 { line += JL(" (تكرر \(times.count) مرات)", " (\(times.count) times)") }
                lines.append(line)
                for one in times {
                    var parts: [String] = []
                    if let since = date(one[2]) { parts.append(JL("ظهر ", "seen ") + since) }
                    parts.append((one[3] == "c" ? JL("انمسح ", "cleared ") : JL("راح وحده ", "gone by itself ")) + (date(one[0]) ?? ""))
                    lines.append("   " + parts.joined(separator: JL("، ", ", ")))
                }
            }
        }

        let done = care.maintenance(car)
        if !done.isEmpty {
            lines.append("")
            lines.append(JL("آخر الصيانات:", "Last services:"))
            for item in done {
                var line = "• " + CarCareStore.maintenanceTitle(item.id) + ": " + day.string(from: item.lastDate)
                if item.lastKm > 0 { line += " — " + String(format: "%.0f", item.lastKm) + JL(" كم", " km") }
                lines.append(line)
            }
        }
        return lines.joined(separator: "\n")
    }
}

struct WorkshopReportButton: View {
    let deviceID: String

    var body: some View {
        ShareLink(item: WorkshopReport.text(deviceID)) {
            Label(JL("دز تقرير للمصلّح", "Send a report to the mechanic"), systemImage: "square.and.arrow.up")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

// MARK: - Alerts

@MainActor
final class CarGuard {
    static let shared = CarGuard()
    private let d = UserDefaults.standard
    private var tripsCheckedAt: [String: Date] = [:]

    private func on(_ key: String, default value: Bool) -> Bool {
        d.object(forKey: key) == nil ? value : d.bool(forKey: key)
    }

    /// Called with every other car alert while the car is reporting.
    func check(id: String, state s: VehicleState, now: Date) {
        let running = s.simulatedEngineRunning || (s.rpmValid && s.rpm > 300)
        battery(id, s, running: running, now: now)
        valet(id, s, now: now)
        if !running { trip(id, now: now) }
    }

    private func battery(_ id: String, _ s: VehicleState, running: Bool, now: Date) {
        guard on(CarKey.k("journey.guard.battery", id), default: true), !running,
              s.batteryVoltage > 6, s.batteryVoltage < 12.0 else { return }
        let key = CarKey.k("journey.guard.batteryAt", id)
        guard now.timeIntervalSince1970 - d.double(forKey: key) > 12 * 3600 else { return }
        d.set(now.timeIntervalSince1970, forKey: key)
        moreNotify("journey.guard.battery.\(id)", JL("🔋 البطارية ضعيفة", "🔋 Weak battery"),
                   String(format: JL("الفولت %.1f والسيارة طافية. شغّلها أو افحص البطارية قبل لا تگعد.",
                                     "%.1f V with the engine off. Start the car or check the battery before it goes flat."), s.batteryVoltage))
    }

    private func valet(_ id: String, _ s: VehicleState, now: Date) {
        guard d.bool(forKey: CarKey.k("journey.guard.valet", id)), s.gpsValid, s.latitude != 0 else { return }
        let latKey = CarKey.k("journey.guard.valetLat", id), lonKey = CarKey.k("journey.guard.valetLon", id)
        if d.double(forKey: latKey) == 0 {
            d.set(s.latitude, forKey: latKey); d.set(s.longitude, forKey: lonKey)
            return
        }
        let away = CLLocation(latitude: s.latitude, longitude: s.longitude)
            .distance(from: CLLocation(latitude: d.double(forKey: latKey), longitude: d.double(forKey: lonKey)))
        let speed = s.speedValid ? s.speedKph : Int(s.gpsSpeed.rounded())
        guard away > 300 || speed > 60 else { return }
        let key = CarKey.k("journey.guard.valetAt", id)
        guard now.timeIntervalSince1970 - d.double(forKey: key) > 600 else { return }
        d.set(now.timeIntervalSince1970, forKey: key)
        moreNotify("journey.guard.valet.\(id)", JL("🅿️ السيارة تحركت", "🅿️ The car is being driven"),
                   JL("وضع الصف شغال: السيارة بعيدة \(Int(away)) م وسرعتها \(speed) كم/س.",
                      "Valet mode: the car is \(Int(away)) m away, at \(speed) km/h."))
    }

    /// Tells what the last trip cost, a couple of minutes after it ends.
    private func trip(_ id: String, now: Date) {
        guard on(CarKey.k("journey.guard.tripCost", id), default: true) else { return }
        if let last = tripsCheckedAt[id], now.timeIntervalSince(last) < 60 { return }
        tripsCheckedAt[id] = now
        let store = TripStore.shared
        guard let trip = store.analyse(store.points(id, on: now)).trips.last,
              now.timeIntervalSince(trip.end) > 120, now.timeIntervalSince(trip.end) < 1800,
              trip.distance > 1000 else { return }
        let key = CarKey.k("journey.guard.tripSent", id)
        guard d.double(forKey: key) != trip.id else { return }
        d.set(trip.id, forKey: key)
        let care = CarCareStore.shared
        let cost = care.tripLiters(id, trip) * care.estimatePrice
        moreNotify("journey.guard.trip.\(id)", JL("⛽️ كلفة المشوار", "⛽️ Trip cost"),
                   String(format: JL("%.1f كم كلفك تقريباً ", "%.1f km cost about "), trip.distance / 1000) + CarCareFormat.money(cost))
    }
}

struct CarGuardSection: View {
    let deviceID: String
    @AppStorage private var valet: Bool
    @AppStorage private var battery: Bool
    @AppStorage private var tripCost: Bool

    init(deviceID: String) {
        self.deviceID = deviceID
        _valet = AppStorage(wrappedValue: false, CarKey.k("journey.guard.valet", deviceID))
        _battery = AppStorage(wrappedValue: true, CarKey.k("journey.guard.battery", deviceID))
        _tripCost = AppStorage(wrappedValue: true, CarKey.k("journey.guard.tripCost", deviceID))
    }

    var body: some View {
        Section {
            Toggle(JL("وضع الصف (غسل أو مصلّح)", "Valet mode (wash or mechanic)"), isOn: $valet)
                .onChange(of: valet) { _, _ in
                    // The next report from the car becomes the starting place.
                    UserDefaults.standard.removeObject(forKey: CarKey.k("journey.guard.valetLat", deviceID))
                    UserDefaults.standard.removeObject(forKey: CarKey.k("journey.guard.valetLon", deviceID))
                }
            Toggle(JL("تنبيه البطارية الضعيفة", "Weak battery alert"), isOn: $battery)
            Toggle(JL("كلفة كل مشوار", "Cost of each trip"), isOn: $tripCost)
        } header: {
            Label(JL("حماية ومتابعة", "Watch over the car"), systemImage: "shield.lefthalf.filled")
        } footer: {
            Text(JL("وضع الصف ينبهك إذا ابتعدت السيارة أكثر من 300 متر أو عبرت 60 كم/س. التنبيهات تشتغل والتطبيق بالخلفية.",
                    "Valet mode warns you if the car goes more than 300 m away or passes 60 km/h. Alerts work while the app runs in the background."))
        }
    }
}
