import Foundation

// 2.4.239: the shared "car book". The main board (firmware 13.70+) keeps refuels,
// maintenance, odometer, fuel settings, car details, saved places and battery
// history, so every phone of the same car shows the same data. The Android app
// follows the same record format (JourneyCareSync.kt).
//
// A record is (key, edit time u, deleted, value). The newest edit wins.
//   f:<sec>  refuel      {t,b,a,l,p}
//   m:<id>   maintenance {km,mo,lk,ld}
//   o        odometer    {km,at}
//   s:<name> fuel setting {x}
//   c        car details {name,plate,color,make,model,year,shape}
//   p:<id>   saved place {n,la,lo,r}
//   b:<sec>  car battery, one per hour {v,r}
//   st:<sec> engine start {r,l}

@MainActor
final class CareSync {
    static let shared = CareSync()

    private struct Rec: Codable {
        var u: Int64
        var d: Bool
        var v: Data
        var dirty: Bool
    }
    private struct State: Codable {
        var epoch = ""
        var since = 0
        var synced = false
        var base: [String: Rec] = [:]
    }
    private struct Flight {
        let id: String
        let device: String
        let at: Date
        var sent: [String: Int64]
        var items: [[String: Any]] = []
    }

    private var flight: Flight?
    private var lastSyncAt = Date.distantPast
    private var lastRevision = -1
    private var watched = ""
    private var pullAgain = false

    /// 2.4.241: looks for changes every 3 s so they reach the board at once.
    private init() {
        Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self else { return }
                if !self.watched.isEmpty { self.tick(self.watched) }
            }
        }
    }

    // MARK: storage

    private static var folder: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("care-sync", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private func url(_ id: String) -> URL {
        Self.folder.appendingPathComponent(id.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } + ".json")
    }
    private func load(_ id: String) -> State {
        (try? JSONDecoder().decode(State.self, from: Data(contentsOf: url(id)))) ?? State()
    }
    private func save(_ state: State, _ id: String) {
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: url(id), options: .atomic) }
    }
    /// After restoring a backup: merge with the board again instead of treating
    /// entries missing from the old file as deleted.
    func reset() {
        flight = nil
        try? FileManager.default.removeItem(at: Self.folder)
    }

    // MARK: triggers

    /// Syncs at once after an edit, within a minute for the odometer and battery, else every 10 min.
    func tick(_ id: String) {
        watched = id
        let revision = CarCareStore.shared.revision
        let age = Date().timeIntervalSince(lastSyncAt)
        if age >= 600 || (revision != lastRevision && age >= 60) || (age >= 3 && (pullAgain || hasEdits(id))) { sync(id) }
    }

    /// A refuel, maintenance, setting, car detail or place was changed here.
    private func hasEdits(_ id: String) -> Bool {
        var state = load(id)
        guard state.synced else { return false }
        stamp(&state, id)
        return state.base.contains { key, rec in
            rec.dirty && (key.hasPrefix("f:") || key.hasPrefix("m:") || key.hasPrefix("s:") || key.hasPrefix("p:") || key == "c")
        }
    }

    /// On connect and when the app comes to the front.
    func syncIfStale(_ id: String) {
        if Date().timeIntervalSince(lastSyncAt) >= 30 { sync(id) }
    }

    func sync(_ id: String) {
        guard !id.isEmpty, !UserDefaults.standard.bool(forKey: "journey.demo.enabled") else { return }
        watched = id
        if let f = flight, Date().timeIntervalSince(f.at) < 15 { return }
        var state = load(id)
        stamp(&state, id)
        save(state, id)

        let requestID = UUID().uuidString
        var put: [[String: Any]] = []
        var sent: [String: Int64] = [:]
        var size = 0
        // The first exchange only reads, so a second phone takes the car's data first.
        if state.synced {
            for (key, rec) in state.base.sorted(by: { $0.key < $1.key }) where rec.dirty {
                let item: [String: Any] = ["k": key, "u": rec.u, "d": rec.d ? 1 : 0, "v": Self.object(rec.v)]
                let bytes = (try? JSONSerialization.data(withJSONObject: item))?.count ?? 0
                if !put.isEmpty && (size + bytes > 2400 || put.count >= 40) { break }
                size += bytes
                put.append(item)
                sent[key] = rec.u
            }
        }
        let packet: [String: Any] = ["schema": 1, "action": "care_sync", "id": requestID,
                                     "phoneID": AppConfig.phoneID, "since": state.since,
                                     "e": state.epoch, "put": put]
        guard MQTTService.shared.publishCarePacket(packet, to: id) else { return }
        pullAgain = false
        flight = Flight(id: requestID, device: id, at: Date(), sent: sent)
        lastSyncAt = Date()
        lastRevision = CarCareStore.shared.revision
    }

    func receive(_ payload: String, deviceID: String) {
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        // Another phone saved something in the car book: fetch it now.
        if json["id"] as? String != flight?.id, json["done"] as? Bool == true,
           (json["ack"] as? NSNumber)?.intValue ?? 0 > 0, deviceID == watched {
            pullAgain = true
            if flight == nil { sync(deviceID) }
            return
        }
        guard var f = flight, f.device == deviceID, json["id"] as? String == f.id else { return }
        if let items = json["items"] as? [[String: Any]] {
            f.items.append(contentsOf: items)
            flight = f
            return
        }
        guard json["done"] as? Bool == true else { return }
        flight = nil
        // A lost message: keep the old mark and ask again later.
        guard f.items.count >= (json["n"] as? NSNumber)?.intValue ?? 0,
              let epoch = json["e"] as? String else { return }

        var state = load(deviceID)
        if state.epoch != epoch {
            state = State()
            state.epoch = epoch
            f.sent = [:]
        }
        apply(f.items, &state, deviceID)
        for (key, u) in f.sent where state.base[key]?.u == u { state.base[key]?.dirty = false }
        state.since = (json["s"] as? NSNumber)?.intValue ?? state.since
        let firstTime = !state.synced
        state.synced = true
        stamp(&state, deviceID)
        save(state, deviceID)
        lastRevision = CarCareStore.shared.revision

        let more = state.base.values.contains { $0.dirty }
        let progressed = firstTime || (json["ack"] as? NSNumber)?.intValue ?? 0 > 0
        if (more && progressed) || pullAgain { sync(deviceID) }
    }

    // MARK: merge

    private func apply(_ items: [[String: Any]], _ state: inout State, _ id: String) {
        guard !items.isEmpty else { return }
        let local = CarCareStore.shared.careRecords(id)
        var changed = false
        for item in items {
            guard let key = item["k"] as? String, let u = (item["u"] as? NSNumber)?.int64Value,
                  let v = item["v"] as? [String: Any] else { continue }
            let deleted = (item["d"] as? NSNumber)?.intValue == 1
            if let mine = state.base[key], mine.dirty, mine.u > u { continue }
            // First exchange: untouched defaults on the board lose to real data here.
            if !state.synced, u <= 1, local.records[key] != nil, !local.defaults.contains(key) { continue }
            CarCareStore.shared.careApply(id, key: key, value: v, deleted: deleted)
            changed = true
            state.base[key] = Rec(u: u, d: deleted, v: Self.data(v), dirty: false)
        }
        if changed { CarCareStore.shared.careFinishApply(id) }
    }

    /// Marks what was edited on this phone since the last look.
    private func stamp(_ state: inout State, _ id: String) {
        guard state.synced else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let local = CarCareStore.shared.careRecords(id)
        for (key, value) in local.records {
            if let old = state.base[key] {
                if key.hasPrefix("b:") || key.hasPrefix("st:") { continue }
                let stored = Self.object(old.v)
                if !old.d && !Self.differs(value, stored) { continue }
                let merged = stored.merging(value) { _, new in new }
                state.base[key] = Rec(u: now, d: false, v: Self.data(merged), dirty: true)
            } else {
                state.base[key] = Rec(u: local.defaults.contains(key) ? 1 : now, d: false, v: Self.data(value), dirty: true)
            }
        }
        let gone = state.base.filter { ($0.key.hasPrefix("f:") || $0.key.hasPrefix("p:")) && !$0.value.d && local.records[$0.key] == nil }
        if gone.count > 5 {
            // Many at once is lost data, not the driver deleting: put them back.
            for (key, rec) in gone { CarCareStore.shared.careApply(id, key: key, value: Self.object(rec.v), deleted: false) }
            CarCareStore.shared.careFinishApply(id)
        } else {
            for (key, rec) in gone { state.base[key] = Rec(u: now, d: true, v: rec.v, dirty: true) }
        }
    }

    private static func differs(_ mine: [String: Any], _ theirs: [String: Any]) -> Bool {
        for (name, value) in mine {
            if let a = value as? NSNumber {
                guard let b = theirs[name] as? NSNumber else { return true }
                if abs(a.doubleValue - b.doubleValue) > (name == "la" || name == "lo" ? 0.000001 : 0.006) { return true }
            } else if let a = value as? String {
                if a != (theirs[name] as? String ?? "") { return true }
            }
        }
        return false
    }
    private static func data(_ v: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys])) ?? Data()
    }
    private static func object(_ d: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
    }
}
