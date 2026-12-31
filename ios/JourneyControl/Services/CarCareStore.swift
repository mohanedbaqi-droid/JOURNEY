import Foundation

/// 2.4.130: fuel log (automatic refuel detection), car-battery history and
/// maintenance reminders. Everything is computed on the phone from the live
/// readings the ESP already sends; nothing new is asked of the car.
struct FuelEntry: Codable, Identifiable, Hashable {
    var id: TimeInterval { date.timeIntervalSince1970 }
    var date: Date
    var levelBefore: Double     // percent
    var levelAfter: Double      // percent
    var liters: Double
    var pricePerLiter: Double   // IQD
    var cost: Double { liters * pricePerLiter }
    /// 2.4.161: an entry added by hand has no tank levels (both 0).
    var isManual: Bool { levelBefore == 0 && levelAfter == 0 }
}

struct BatterySample: Codable, Hashable {
    let t: TimeInterval
    let v: Double
    let running: Bool
}

/// 2.4.140: one engine start, sent by the ESP: battery before the start and
/// its lowest point while cranking (0 = not caught).
struct StartLogEntry: Codable, Hashable {
    let t: TimeInterval
    let rest: Double
    let low: Double
}

struct LevelPoint: Codable, Hashable {
    let t: TimeInterval
    let v: Double
}

struct MaintenanceItem: Codable, Identifiable, Hashable {
    var id: String
    var everyKm: Double          // 0 = by time only
    var everyMonths: Int         // 0 = by distance only
    var lastKm: Double           // odometer at last service
    var lastDate: Date
}

@MainActor
final class CarCareStore: ObservableObject {
    static let shared = CarCareStore()

    @Published private(set) var revision = 0
    private let defaults = UserDefaults.standard

    // MARK: settings

    var pricePerLiter: Double {
        get { let v = defaults.double(forKey: "care.fuelPrice"); return v > 0 ? v : 450 }
        set { defaults.set(newValue, forKey: "care.fuelPrice"); revision &+= 1 }
    }
    var usesPremium: Bool {
        get { defaults.bool(forKey: "care.usesPremium") }
        set { defaults.set(newValue, forKey: "care.usesPremium"); revision &+= 1 }
    }
    /// The price estimates use: the grade of the last refuel the driver picked.
    var estimatePrice: Double { usesPremium ? Self.premiumPrice : pricePerLiter }
    /// Dodge Journey tank: 78 L (20.5 US gal).
    /// 2.4.142: the fuel level to show. Live when the car reports it now,
    /// otherwise the last saved reading with its age. nil only before the first one.
    /// `percent` is what the screen shows, `raw` what the car reported (for litres and range).
    func fuelShown(_ s: VehicleState, id: String? = nil) -> (percent: Int, age: TimeInterval?, raw: Int)? {
        let car = id ?? CarKey.selectedID
        if s.fuelLevelValid && s.fuelLevelPercent > 0 { return (Self.shownPercent(s.fuelLevelPercent), nil, s.fuelLevelPercent) }
        let at = defaults.double(forKey: CarKey.k("care.lastFuelAt", car))
        guard at > 0 else { return nil }
        let last = defaults.integer(forKey: CarKey.k("care.lastFuelPct", car))
        return (Self.shownPercent(last), max(0, Date().timeIntervalSince1970 - at), last)
    }
    /// The car's own gauge reads full from about 95 %, so the app does too.
    static func shownPercent(_ p: Int) -> Int { p >= 95 ? 100 : p }
    func fuelText(_ s: VehicleState) -> String? {
        guard let f = fuelShown(s) else { return nil }
        guard let age = f.age, age >= 60 else { return "\(f.percent)%" }
        let a = Int(age)
        let when: String
        if a < 3600 { when = JL("قبل \(a / 60) دقيقة", "\(a / 60) min ago") }
        else if a < 86400 { when = JL("قبل \(a / 3600) ساعة", "\(a / 3600) h ago") }
        else { when = JL("قبل \(a / 86400) يوم", "\(a / 86400) d ago") }
        return "\(f.percent)% • " + when
    }

    var tankLiters: Double {
        get { tank(CarKey.selectedID) }
        set { defaults.set(newValue, forKey: CarKey.sel("care.tankLiters")); revision &+= 1 }
    }
    func tank(_ id: String) -> Double {
        let v = defaults.double(forKey: CarKey.k("care.tankLiters", id)); return v > 0 ? v : 78
    }

    // MARK: storage

    private struct Book: Codable {
        var fuel: [FuelEntry] = []
        var battery: [BatterySample] = []
        var maintenance: [MaintenanceItem] = []
        var odometerKm: Double = 0          // user-entered reading
        var odometerSetAt: Date? = nil      // GPS distance is added after this
        var anchorLevel: Double? = nil      // last settled fuel level
        var anchorAt: TimeInterval = 0
        /// 2.4.161: when the user last added a refuel by hand. Optional so older books decode.
        var manualAt: TimeInterval? = nil
        // 2.4.135: settled tank level every ~10 min, for consumption from the
        // gauge going down. Optional so older saved books still decode.
        var levels: [LevelPoint]? = nil
    }
    private var books: [String: Book] = [:]
    private var saveScheduled = false

    private func url(_ id: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("care", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = id.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return dir.appendingPathComponent("\(safe).json")
    }
    private func book(_ id: String) -> Book {
        if let b = books[id] { return b }
        var b = (try? JSONDecoder().decode(Book.self, from: Data(contentsOf: url(id)))) ?? Book()
        if b.maintenance.isEmpty { b.maintenance = Self.defaultMaintenance() }
        books[id] = b
        return b
    }
    private func update(_ id: String, _ change: (inout Book) -> Void) {
        var b = book(id)
        change(&b)
        books[id] = b
        revision &+= 1
        guard !saveScheduled else { return }
        saveScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(15))
            self?.saveNow()
        }
    }
    /// 2.4.133: after a restore, drop the cached books so they load from disk.
    func reloadFromDisk() {
        books.removeAll()
        recentLevels.removeAll()
        revision &+= 1
    }
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("care", isDirectory: true)
    }

    func saveNow() {
        saveScheduled = false
        for (id, b) in books {
            if let data = try? JSONEncoder().encode(b) { try? data.write(to: url(id), options: .atomic) }
        }
    }

    // MARK: live input

    private var recentLevels: [String: [(t: TimeInterval, v: Double)]] = [:]
    private var refuelRise: [String: (t: TimeInterval, v: Double)] = [:]
    private var lastBatteryAt: [String: TimeInterval] = [:]
    private var lastFuelAt: [String: TimeInterval] = [:]
    // 2.4.161: a real refuel happens with the engine off.
    // 2.4.234: the engine-off time, the last time the car was seen and the refuel
    // window are saved, so a refuel is found even when the app was closed.
    private var riseSince: [String: TimeInterval] = [:]
    private func stamp(_ name: String, _ id: String) -> TimeInterval { defaults.double(forKey: CarKey.k("care.\(name)", id)) }
    private func setStamp(_ name: String, _ id: String, _ t: TimeInterval) { defaults.set(t, forKey: CarKey.k("care.\(name)", id)) }
    private var lastDueCheckAt: [String: TimeInterval] = [:]

    func ingest(deviceID id: String, state: VehicleState) {
        let now = Date().timeIntervalSince1970
        let running = state.simulatedEngineRunning
        let seen = stamp("seenAt", id)
        setStamp("seenAt", id, now)
        // Nothing heard for a minute or more counts as off since then.
        if seen > 0, now - seen >= 60, stamp("offSince", id) == 0 { setStamp("offSince", id, seen) }
        if running {
            let off = stamp("offSince", id)
            if off > 0 {
                if now - off >= 30 {
                    setStamp("windowUntil", id, now + 900)
                    // Compare with the level the car had before it stopped, not an older one.
                    let before = Double(defaults.integer(forKey: CarKey.k("care.lastFuelPct", id)))
                    if before > 0, let anchor = book(id).anchorLevel, before < anchor {
                        update(id) { $0.anchorLevel = before; $0.anchorAt = now }
                    }
                }
                setStamp("offSince", id, 0)
            }
        } else if stamp("offSince", id) == 0 {
            setStamp("offSince", id, now)
        }
        // Car battery: one sample every 5 minutes, kept 30 days.
        if state.obdConnected, state.batteryVoltage >= 6, state.batteryVoltage <= 18,
           now - (lastBatteryAt[id] ?? 0) >= 300 {
            lastBatteryAt[id] = now
            let sample = BatterySample(t: now, v: (state.batteryVoltage * 100).rounded() / 100, running: state.simulatedEngineRunning)
            update(id) { b in
                b.battery.append(sample)
                b.battery.removeAll { $0.t < now - 30 * 86400 }
            }
        }
        if now - (lastDueCheckAt[id] ?? 0) >= 6 * 3600 {
            lastDueCheckAt[id] = now
            checkMaintenanceDue(id)
        }
        guard state.fuelLevelValid, state.fuelLevelPercent > 0 else { return }
        // 2.4.142: keep the last reading, so the app shows it instead of a dash.
        if defaults.integer(forKey: CarKey.k("care.lastFuelPct", id)) != state.fuelLevelPercent { revision &+= 1 }
        defaults.set(state.fuelLevelPercent, forKey: CarKey.k("care.lastFuelPct", id))
        defaults.set(now, forKey: CarKey.k("care.lastFuelAt", id))
        if now - (lastFuelAt[id] ?? 0) < 2 { return }
        lastFuelAt[id] = now
        ingestFuel(id, level: Double(state.fuelLevelPercent), now: now, parked: state.speedKph == 0 && state.gpsSpeed < 3)
    }

    /// The gauge float sloshes while driving (braking, turns, slopes), so
    /// 2.4.161: a rise only counts as a refuel when ALL of these hold:
    ///  - the engine was off for 30+ s (or the car unheard for 60+ s) just before; the
    ///    refuel window then stays open for 15 minutes,
    ///  - the last 4 readings are more than 10 L above the level before the stop
    ///    and each at least 4 % above it,
    ///  - the rise holds for 6 s standing still, or 60 s if the car already moved,
    ///  - no refuel was added by hand in the last 3 hours.
    /// A refuel added by hand is never extended by the automatic detection.
    /// The float keeps climbing for a while after filling, and the car is only asked
    /// every 15 minutes: for 40 minutes a higher reading completes the same refuel.
    private func extendRefuel(_ id: String, level: Double, now: TimeInterval) {
        guard let last = book(id).fuel.last, !last.isManual,
              now - last.date.timeIntervalSince1970 < 2400,
              level > last.levelAfter + 0.9, level - last.levelAfter <= 12 else { refuelRise[id] = nil; return }
        // Two readings 6 s apart, so one slosh does not count.
        guard let seen = refuelRise[id] else { refuelRise[id] = (now, level); return }
        guard now - seen.t >= 6 else { return }
        refuelRise[id] = nil
        let after = min(seen.v, level)
        guard after > last.levelAfter else { return }
        update(id) { b in
            guard var e = b.fuel.last else { return }
            e.levelAfter = after
            e.liters = (after - e.levelBefore) / 100 * self.tankLiters
            b.fuel[b.fuel.count - 1] = e
            b.anchorLevel = after; b.anchorAt = now
        }
    }

    private func ingestFuel(_ id: String, level: Double, now: TimeInterval, parked: Bool) {
        extendRefuel(id, level: level, now: now)
        let inWindow = stamp("windowUntil", id) > now
        guard parked || inWindow else { recentLevels[id] = []; riseSince[id] = nil; return }
        var list = recentLevels[id] ?? []
        let gap = list.last.map { now - $0.t > 300 } ?? true
        if gap { list.removeAll() }
        list.append((now, level))
        if list.count > 12 { list.removeFirst(list.count - 12) }
        recentLevels[id] = list
        guard list.count >= 4, let first = list.first, now - first.t >= 6 else { return }
        let median = list.map(\.v).sorted()[list.count / 2]
        if let lastPoint = book(id).levels?.last, now - lastPoint.t < 600, abs(lastPoint.v - median) < 2 {
            // nothing new to record
        } else {
            update(id) { b in
                var l = b.levels ?? []
                l.append(LevelPoint(t: now, v: median))
                l.removeAll { $0.t < now - 90 * 86400 }
                b.levels = l
            }
        }
        let b = book(id)
        guard let anchor = b.anchorLevel else {
            update(id) { $0.anchorLevel = median; $0.anchorAt = now }
            return
        }
        let recent = Array(list.suffix(4))
        let rMedian = recent.map(\.v).sorted()[recent.count / 2]
        let rLowest = recent.map(\.v).min() ?? rMedian
        let rise = rMedian - anchor
        let manualHold = b.manualAt.map { now - $0 < 10800 } ?? false
        let risen = rise >= 7 && rise / 100 * tankLiters > 10 && rLowest - anchor >= 4 && inWindow && !manualHold
        if !risen { riseSince[id] = nil } else if riseSince[id] == nil { riseSince[id] = now }
        if risen, let since = riseSince[id], now - since >= (parked ? 0 : 60) {
            riseSince[id] = nil
            let liters = rise / 100 * tankLiters
            let price = estimatePrice
            update(id) { b in
                if let last = b.fuel.last, !last.isManual, now - last.date.timeIntervalSince1970 < 1200 {
                    var e = last
                    e.levelAfter = rMedian
                    e.liters = (rMedian - e.levelBefore) / 100 * self.tankLiters
                    b.fuel[b.fuel.count - 1] = e
                } else {
                    b.fuel.append(FuelEntry(date: Date(timeIntervalSince1970: now), levelBefore: anchor,
                                            levelAfter: rMedian, liters: liters, pricePerLiter: price))
                }
                b.anchorLevel = rMedian; b.anchorAt = now
            }
            if let last = book(id).fuel.last {
                VehicleNotificationService.shared.notifyRefuel(carID: id, entryDate: last.date.timeIntervalSince1970,
                                                               liters: last.liters, cost: last.cost)
            }
        } else if !risen && (parked && median < anchor || (now - b.anchorAt > 600 && (abs(rise) < 7 || !inWindow || manualHold) && (parked || !inWindow))) {
            // The gauge went down, or a rise that is not a refuel (sloshing, or a hand entry
            // already covers it): follow the gauge, so liters are never inflated later.
            update(id) { $0.anchorLevel = median; $0.anchorAt = now }
        }
    }

    // MARK: fuel queries

    func fuel(_ id: String) -> [FuelEntry] { _ = revision; return book(id).fuel.sorted { $0.date > $1.date } }

    func deleteFuel(_ id: String, entry: FuelEntry) {
        update(id) { $0.fuel.removeAll { $0.date == entry.date } }
    }
    /// 2.4.160: premium petrol price, used by the refuel notification's "premium" button.
    /// 2.4.227: editable in the fuel settings.
    static var premiumPrice: Double {
        get { let v = UserDefaults.standard.double(forKey: "care.premiumPrice"); return v > 0 ? v : 850 }
        set { UserDefaults.standard.set(newValue, forKey: "care.premiumPrice") }
    }
    static func isPremium(_ price: Double) -> Bool {
        let regular = UserDefaults.standard.double(forKey: "care.fuelPrice")
        return price >= ((regular > 0 ? regular : 450) + premiumPrice) / 2
    }
    /// Sets the price of one refuel (found by its time) from the notification.
    func setFuelPrice(_ id: String, ts: TimeInterval, price: Double) {
        update(id) { b in
            guard let i = b.fuel.firstIndex(where: { abs($0.date.timeIntervalSince1970 - ts) < 1 }) else { return }
            b.fuel[i].pricePerLiter = price
        }
        usesPremium = Self.isPremium(price)
    }
    /// "I did not refuel": removes the entry the app detected by mistake.
    func refuelTS(_ id: String, near date: Date) -> TimeInterval? {
        book(id).fuel.last(where: { abs($0.date.timeIntervalSince(date)) < 1800 })?.date.timeIntervalSince1970
    }
    func deleteFuel(_ id: String, ts: TimeInterval) {
        update(id) { $0.fuel.removeAll { abs($0.date.timeIntervalSince1970 - ts) < 1 } }
    }
    func editFuel(_ id: String, entry: FuelEntry, liters: Double, price: Double) {
        update(id) { b in
            guard let i = b.fuel.firstIndex(where: { $0.date == entry.date }) else { return }
            b.fuel[i].liters = liters
            b.fuel[i].pricePerLiter = price
        }
        usesPremium = Self.isPremium(price)
    }
    func addFuelManually(_ id: String, liters: Double, price: Double, date: Date) {
        update(id) { b in
            b.fuel.append(FuelEntry(date: date, levelBefore: 0, levelAfter: 0, liters: liters, pricePerLiter: price))
            b.manualAt = Date().timeIntervalSince1970
        }
        usesPremium = Self.isPremium(price)
    }

    /// Liters per 100 km over the last refuels, from the GPS distance driven
    /// between them. nil until two refuels with driving in between exist.
    func consumption(_ id: String) -> Double? {
        let list = book(id).fuel.sorted { $0.date < $1.date }
        guard list.count >= 2 else { return nil }
        var liters = 0.0, km = 0.0
        for (a, b) in zip(list, list.dropFirst()) {
            let d = TripStore.shared.distanceKm(id, from: a.date, to: b.date)
            if d > 20 { liters += b.liters; km += d }
        }
        return km > 50 ? liters / km * 100 : nil
    }

    /// 2.4.135: liters per 100 km from the tank level going down while driving.
    /// The level history is split at every refuel; each stretch that dropped
    /// 10 % or more counts, compared with the km driven over the same time.
    /// Needs about 80 km in total (last 60 days).
    func consumptionFromTank(_ id: String) -> Double? {
        _ = revision
        let since = Date().timeIntervalSince1970 - 60 * 86400
        let pts = (book(id).levels ?? []).filter { $0.t >= since }.sorted { $0.t < $1.t }
        guard pts.count >= 2 else { return nil }
        var liters = 0.0, km = 0.0
        var start = pts[0], prev = pts[0]
        func close(_ end: LevelPoint) {
            let drop = start.v - end.v
            guard drop >= 10 else { return }
            let d = TripStore.shared.distanceKm(id, from: Date(timeIntervalSince1970: start.t), to: Date(timeIntervalSince1970: end.t))
            guard d > 20 else { return }
            liters += drop / 100 * tankLiters
            km += d
        }
        for p in pts.dropFirst() {
            if p.v - prev.v >= 5 {          // refuel: end this stretch
                close(prev)
                start = p
            }
            prev = p
        }
        close(prev)
        guard km >= 80 else { return nil }
        let c = liters / km * 100
        return (3...40).contains(c) ? c : nil
    }

    /// Measured figure: from refuels if there are enough, otherwise from the tank.
    func measuredConsumption(_ id: String) -> Double? { consumption(id) ?? consumptionFromTank(id) }

    /// 2.4.134: the user's own figure (L/100 km). 0 = automatic.
    var manualConsumption: Double {
        get { defaults.double(forKey: CarKey.sel("care.manualConsumption")) }
        set { defaults.set(newValue, forKey: CarKey.sel("care.manualConsumption")); revision &+= 1 }
    }

    /// The figure used for every estimate: the user's own if set, otherwise
    /// the one measured from the refuel log, otherwise a typical 11.5.
    /// 2.4.148: km left before the dashboard reaches 0. The car keeps about
    /// 3.5 L in reserve that its distance-to-empty does not count (measured: 95 km shown at 17.9 L, 15.4 L/100).
    static let reserveLiters = 3.5
    func rangeKm(_ id: String, liters: Double) -> Double {
        max(liters - Self.reserveLiters, 0) / max(consumptionOrDefault(id), 1) * 100
    }

    func consumptionOrDefault(_ id: String) -> Double {
        _ = revision
        let manual = defaults.double(forKey: CarKey.k("care.manualConsumption", id))
        if manual > 0 { return manual }
        return measuredConsumption(id) ?? 11.5
    }

    // MARK: idling

    /// Litres an hour with the car standing and the engine on.
    var idleRate: Double {
        get { let v = defaults.double(forKey: CarKey.sel("care.idleRate")); return v > 0 ? v : 1.2 }
        set { defaults.set(newValue, forKey: CarKey.sel("care.idleRate")); revision &+= 1 }
    }
    private func idleRate(_ id: String) -> Double {
        let v = defaults.double(forKey: CarKey.k("care.idleRate", id)); return v > 0 ? v : 1.2
    }
    /// Litres burnt standing. A figure measured from the tank or refuels already
    /// holds the idling, so it is only added to a typed or typical one.
    func idleLiters(_ id: String, seconds: TimeInterval) -> Double {
        let typed = defaults.double(forKey: CarKey.k("care.manualConsumption", id)) > 0
        if !typed && measuredConsumption(id) != nil { return 0 }
        return seconds / 3600 * idleRate(id)
    }
    func tripLiters(_ id: String, _ trip: Trip) -> Double {
        let idle = TripStore.shared.idleSeconds(id, from: trip.points.first?.t ?? 0, to: trip.points.last?.t ?? 0)
        return trip.distance / 1000 * consumptionOrDefault(id) / 100 + idleLiters(id, seconds: idle)
    }

    // MARK: battery

    func battery(_ id: String) -> [BatterySample] { _ = revision; return book(id).battery }

    // MARK: start log (2.4.140)

    private var startLogKey: String { CarKey.sel("journey.care.startlog") }
    func startLog() -> [StartLogEntry] {
        _ = revision
        guard let d = defaults.data(forKey: startLogKey),
              let list = try? JSONDecoder().decode([StartLogEntry].self, from: d) else { return [] }
        return list
    }
    func addStart(rest: Double, low: Double) {
        var list = startLog()
        let now = Date().timeIntervalSince1970
        // BLE and the server can both deliver the same start.
        if let last = list.last, now - last.t < 120 { return }
        list.append(StartLogEntry(t: now, rest: rest, low: low))
        if list.count > 90 { list.removeFirst(list.count - 90) }
        if let d = try? JSONEncoder().encode(list) { defaults.set(d, forKey: startLogKey) }
        revision += 1
    }

    // MARK: maintenance

    static func defaultMaintenance() -> [MaintenanceItem] {
        let now = Date()
        return [
            MaintenanceItem(id: "oil", everyKm: 5000, everyMonths: 6, lastKm: 0, lastDate: now),
            MaintenanceItem(id: "oil_filter", everyKm: 5000, everyMonths: 6, lastKm: 0, lastDate: now),
            MaintenanceItem(id: "air_filter", everyKm: 15000, everyMonths: 12, lastKm: 0, lastDate: now),
            MaintenanceItem(id: "ac_filter", everyKm: 15000, everyMonths: 12, lastKm: 0, lastDate: now),
            MaintenanceItem(id: "spark_plugs", everyKm: 50000, everyMonths: 0, lastKm: 0, lastDate: now),
            MaintenanceItem(id: "brakes", everyKm: 20000, everyMonths: 0, lastKm: 0, lastDate: now),
            MaintenanceItem(id: "transmission", everyKm: 60000, everyMonths: 0, lastKm: 0, lastDate: now),
            MaintenanceItem(id: "coolant", everyKm: 0, everyMonths: 24, lastKm: 0, lastDate: now),
            MaintenanceItem(id: "battery", everyKm: 0, everyMonths: 36, lastKm: 0, lastDate: now),
        ]
    }

    static func maintenanceTitle(_ id: String) -> String {
        switch id {
        case "oil": return JL("دهن المحرك", "Engine oil")
        case "oil_filter": return JL("فلتر الدهن", "Oil filter")
        case "air_filter": return JL("فلتر الهواء", "Air filter")
        case "ac_filter": return JL("فلتر المبردة", "Cabin (A/C) filter")
        case "spark_plugs": return JL("البلكات", "Spark plugs")
        case "brakes": return JL("فحص الفرامل والصفايح", "Brakes and pads")
        case "transmission": return JL("زيت الگير", "Transmission fluid")
        case "coolant": return JL("ماي الراديتر (كولنت)", "Coolant")
        case "battery": return JL("بطارية السيارة", "Car battery")
        default: return id
        }
    }

    /// Odometer now = the user's reading + GPS distance driven since then.
    func odometer(_ id: String) -> Double? {
        let b = book(id)
        guard let at = b.odometerSetAt, b.odometerKm > 0 else { return nil }
        return b.odometerKm + TripStore.shared.distanceKm(id, from: at, to: Date())
    }
    func setOdometer(_ id: String, km: Double) {
        update(id) { b in
            // Items never serviced in the app start counting from this reading.
            for i in b.maintenance.indices where b.maintenance[i].lastKm == 0 { b.maintenance[i].lastKm = km }
            b.odometerKm = km; b.odometerSetAt = Date()
        }
    }
    func maintenance(_ id: String) -> [MaintenanceItem] { _ = revision; return book(id).maintenance }
    func markServiced(_ id: String, itemID: String) {
        let km = odometer(id) ?? 0
        update(id) { b in
            guard let i = b.maintenance.firstIndex(where: { $0.id == itemID }) else { return }
            b.maintenance[i].lastKm = km
            b.maintenance[i].lastDate = Date()
        }
    }
    func setInterval(_ id: String, itemID: String, km: Double, months: Int, lastKm: Double? = nil, lastDate: Date? = nil) {
        update(id) { b in
            guard let i = b.maintenance.firstIndex(where: { $0.id == itemID }) else { return }
            b.maintenance[i].everyKm = km
            b.maintenance[i].everyMonths = months
            // 2.4.150: when the last service was done (odometer and date).
            if let lastKm, lastKm > 0 { b.maintenance[i].lastKm = lastKm }
            if let lastDate { b.maintenance[i].lastDate = lastDate }
        }
    }

    /// 0...1+ : how much of the interval is used (1 = due).
    func usage(_ id: String, _ item: MaintenanceItem) -> (fraction: Double, kmLeft: Double?, daysLeft: Int?) {
        var fraction = 0.0
        var kmLeft: Double? = nil, daysLeft: Int? = nil
        if item.everyKm > 0, let odo = odometer(id), item.lastKm > 0 {
            let used = odo - item.lastKm
            kmLeft = item.everyKm - used
            fraction = max(fraction, used / item.everyKm)
        }
        if item.everyMonths > 0, let due = Calendar.current.date(byAdding: .month, value: item.everyMonths, to: item.lastDate) {
            let total = due.timeIntervalSince(item.lastDate)
            let used = Date().timeIntervalSince(item.lastDate)
            daysLeft = Int(due.timeIntervalSinceNow / 86400)
            fraction = max(fraction, used / total)
        }
        return (fraction, kmLeft, daysLeft)
    }

    /// Daily check: one notification per item when it becomes due.
    func checkMaintenanceDue(_ id: String) {
        for item in book(id).maintenance {
            let u = usage(id, item)
            let key = "care.dueNotified.\(id).\(item.id).\(Int(item.lastDate.timeIntervalSince1970))"
            if u.fraction >= 1, !defaults.bool(forKey: key) {
                defaults.set(true, forKey: key)
                VehicleNotificationService.shared.notifyMaintenance(Self.maintenanceTitle(item.id), carID: id)
            }
        }
    }
}

// MARK: - 2.4.239: the shared car book (see CareSync)

extension CarCareStore {
    private func r2(_ x: Double) -> Double { (x * 100).rounded() / 100 }

    /// Everything this phone knows about the car, plus the keys that are still
    /// factory values (they never override real data).
    func careRecords(_ id: String) -> (records: [String: [String: Any]], defaults: Set<String>) {
        var out: [String: [String: Any]] = [:]
        var factory: Set<String> = []
        let b = book(id)
        let d = UserDefaults.standard
        for e in b.fuel {
            let t = Int(e.date.timeIntervalSince1970)
            out["f:\(t)"] = ["t": t, "b": r2(e.levelBefore), "a": r2(e.levelAfter), "l": r2(e.liters), "p": r2(e.pricePerLiter)]
        }
        let standard = Self.defaultMaintenance()
        for m in b.maintenance {
            out["m:\(m.id)"] = ["km": r2(m.everyKm), "mo": m.everyMonths, "lk": r2(m.lastKm), "ld": Int(m.lastDate.timeIntervalSince1970)]
            if m.lastKm == 0, standard.contains(where: { $0.id == m.id && $0.everyKm == m.everyKm && $0.everyMonths == m.everyMonths }) {
                factory.insert("m:\(m.id)")
            }
        }
        if let at = b.odometerSetAt, b.odometerKm > 0 {
            out["o"] = ["km": r2(b.odometerKm), "at": Int(at.timeIntervalSince1970)]
        }
        for (name, key) in [("price", "care.fuelPrice"), ("premium", "care.premiumPrice"),
                            ("tank", CarKey.k("care.tankLiters", id)), ("manual", CarKey.k("care.manualConsumption", id))]
        where d.object(forKey: key) != nil {
            out["s:\(name)"] = ["x": r2(d.double(forKey: key))]
        }
        if let car = CarProfiles.all.first(where: { $0.deviceID == id }) {
            out["c"] = ["name": car.name, "plate": car.plate, "color": car.color, "make": car.make,
                        "model": car.model, "year": car.year, "shape": car.shape]
        }
        for p in SavedPlace.load(id) {
            out["p:" + p.id] = ["n": p.name, "la": p.lat, "lo": p.lon, "r": r2(p.radius)]
        }
        for s in b.battery {
            let key = "b:\(Int(s.t) / 3600 * 3600)"
            if out[key] == nil { out[key] = ["v": r2(s.v), "r": s.running ? 1 : 0] }
        }
        if let data = d.data(forKey: CarKey.k("journey.care.startlog", id)),
           let starts = try? JSONDecoder().decode([StartLogEntry].self, from: data) {
            for s in starts { out["st:\(Int(s.t))"] = ["r": r2(s.rest), "l": r2(s.low)] }
        }
        return (out, factory)
    }

    /// Writes one record that came from the board.
    func careApply(_ id: String, key: String, value v: [String: Any], deleted: Bool) {
        func n(_ name: String) -> Double { (v[name] as? NSNumber)?.doubleValue ?? 0 }
        func s(_ name: String) -> String { v[name] as? String ?? "" }
        let d = UserDefaults.standard
        let tail = String(key.drop(while: { $0 != ":" }).dropFirst())
        switch String(key.prefix(while: { $0 != ":" })) {
        case "f":
            guard let t = Int(tail) else { return }
            update(id) { b in
                let i = b.fuel.firstIndex { Int($0.date.timeIntervalSince1970) == t }
                if deleted { if let i { b.fuel.remove(at: i) }; return }
                let entry = FuelEntry(date: i.map { b.fuel[$0].date } ?? Date(timeIntervalSince1970: Double(t)),
                                      levelBefore: n("b"), levelAfter: n("a"), liters: n("l"), pricePerLiter: n("p"))
                if let i { b.fuel[i] = entry } else { b.fuel.append(entry) }
            }
        case "m":
            guard !deleted else { return }
            update(id) { b in
                let item = MaintenanceItem(id: tail, everyKm: n("km"), everyMonths: Int(n("mo")), lastKm: n("lk"),
                                           lastDate: Date(timeIntervalSince1970: n("ld")))
                if let i = b.maintenance.firstIndex(where: { $0.id == tail }) { b.maintenance[i] = item }
                else { b.maintenance.append(item) }
            }
        case "o":
            guard !deleted, n("km") > 0 else { return }
            update(id) { b in b.odometerKm = n("km"); b.odometerSetAt = Date(timeIntervalSince1970: n("at")) }
        case "s":
            let keys = ["price": "care.fuelPrice", "premium": "care.premiumPrice",
                        "tank": CarKey.k("care.tankLiters", id), "manual": CarKey.k("care.manualConsumption", id)]
            guard !deleted, let k = keys[tail] else { return }
            d.set(n("x"), forKey: k)
        case "c":
            var cars = CarProfiles.all
            guard !deleted, let i = cars.firstIndex(where: { $0.deviceID == id }) else { return }
            if !s("name").isEmpty { cars[i].name = s("name") }
            if v["plate"] != nil { cars[i].plate = s("plate") }
            if v["color"] != nil { cars[i].color = s("color") }
            if v["make"] != nil { cars[i].make = s("make"); cars[i].model = s("model") }
            if v["year"] != nil { cars[i].year = Int(n("year")) }
            if v["shape"] != nil { cars[i].shape = s("shape") }
            guard cars != CarProfiles.all, let data = try? JSONEncoder().encode(cars) else { return }
            d.set(data, forKey: "journey.devices.v1")
            NotificationCenter.default.post(name: .journeyCarsChanged, object: nil)
        case "p":
            var places = SavedPlace.load(id)
            let i = places.firstIndex { $0.id == tail }
            if deleted {
                if let i { places.remove(at: i) }
            } else {
                let place = SavedPlace(id: tail, name: s("n"), lat: n("la"), lon: n("lo"), radius: n("r"))
                if let i { places[i] = place } else { places.append(place) }
            }
            SavedPlace.save(places, id)
        case "b":
            guard !deleted, let t = Double(tail), t > Date().timeIntervalSince1970 - 30 * 86400 else { return }
            update(id) { b in
                if b.battery.contains(where: { Int($0.t) / 3600 * 3600 == Int(t) }) { return }
                b.battery.append(BatterySample(t: t, v: n("v"), running: n("r") == 1))
                b.battery.sort { $0.t < $1.t }
            }
        case "st":
            guard !deleted, let t = Double(tail) else { return }
            let k = CarKey.k("journey.care.startlog", id)
            var starts = d.data(forKey: k).flatMap { try? JSONDecoder().decode([StartLogEntry].self, from: $0) } ?? []
            if starts.contains(where: { abs($0.t - t) < 120 }) { return }
            starts.append(StartLogEntry(t: t, rest: n("r"), low: n("l")))
            starts.sort { $0.t < $1.t }
            if starts.count > 90 { starts.removeFirst(starts.count - 90) }
            if let data = try? JSONEncoder().encode(starts) { d.set(data, forKey: k) }
        default: break
        }
    }

    /// Two phones can detect the same refuel: keep one of them.
    func careFinishApply(_ id: String) {
        update(id) { b in
            var kept: [FuelEntry] = []
            for e in b.fuel.sorted(by: { $0.date < $1.date }) {
                if !e.isManual, let i = kept.lastIndex(where: { !$0.isManual }),
                   e.date.timeIntervalSince(kept[i].date) < 1800 {
                    // Keep a price the driver chose on either phone.
                    if kept[i].pricePerLiter == pricePerLiter { kept[i].pricePerLiter = e.pricePerLiter }
                    // The fuller of the two readings is the complete refuel.
                    if e.liters > kept[i].liters { kept[i].liters = e.liters; kept[i].levelAfter = e.levelAfter }
                    continue
                }
                kept.append(e)
            }
            b.fuel = kept
        }
        saveNow()
    }
}

extension Notification.Name {
    static let journeyCarsChanged = Notification.Name("journey.cars.changed")
}

enum CarCareFormat {
    static func money(_ iqd: Double) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 0
        f.locale = Locale(identifier: "en_US")
        return (f.string(from: NSNumber(value: (iqd / 250).rounded() * 250)) ?? "\(Int(iqd))") + JL(" دينار", " IQD")
    }
    static func liters(_ l: Double) -> String { String(format: JL("%.1f لتر", "%.1f L"), l) }
}
