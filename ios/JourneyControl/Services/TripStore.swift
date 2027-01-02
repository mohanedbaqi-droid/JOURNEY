import Foundation
import CoreLocation

/// 2.4.122: where the car went and where it stopped.
/// Points come from two places:
///  - live GPS while the app is open (1 s over Bluetooth or the server)
///  - the main board's own recording (firmware 13.36+), pulled over the server
///    with "track_get", so drives made while the app was closed show up too.
struct TrackPoint: Codable, Hashable {
    let t: TimeInterval   // UTC seconds
    let lat: Double
    let lon: Double
    let kph: Double
    let course: Double
    /// Engine coolant °C, only known for points received while the app was connected.
    var temp: Int? = nil
    /// Highest engine RPM since the previous stored point.
    var rpm: Int? = nil
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    var location: CLLocation { CLLocation(latitude: lat, longitude: lon) }
}

struct TripStop: Identifiable, Hashable {
    let id: TimeInterval
    let start: Date
    let end: Date
    let coordinate: CLLocationCoordinate2D
    var duration: TimeInterval { end.timeIntervalSince(start) }
    static func == (a: TripStop, b: TripStop) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Trip: Identifiable, Hashable {
    let id: TimeInterval
    let points: [TrackPoint]
    var start: Date { Date(timeIntervalSince1970: points.first?.t ?? 0) }
    var end: Date { Date(timeIntervalSince1970: points.last?.t ?? 0) }
    var duration: TimeInterval { end.timeIntervalSince(start) }
    var distance: CLLocationDistance {
        zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.location.distance(from: $1.1.location) }
    }
    var maxSpeed: Double { points.map(\.kph).max() ?? 0 }
    var maxTemp: Int? { points.compactMap(\.temp).max() }
    var maxRpm: Int? { points.compactMap(\.rpm).max() }
    static func == (a: Trip, b: Trip) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

@MainActor
final class TripStore: ObservableObject {
    static let shared = TripStore()

    @Published private(set) var revision = 0
    @Published var syncStatus = ""
    private var points: [String: [TrackPoint]] = [:]
    private var dirty: Set<String> = []
    /// RPM peaks between stored points would be lost by the thinning below.
    private var rpmPeak: [String: Int] = [:]
    private var saveScheduled = false
    private let keepDays: Double = 90
    static let stopMinimum: TimeInterval = 180

    // MARK: storage

    /// 2.4.133: after a restore, drop cached tracks so they load from disk.
    func reloadFromDisk() {
        points.removeAll()
        dirty.removeAll()
        revision &+= 1
    }
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tracks", isDirectory: true)
    }

    private func fileURL(_ deviceID: String) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("tracks", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = deviceID.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return dir.appendingPathComponent("\(safe).json")
    }

    func allPoints(_ deviceID: String) -> [TrackPoint] {
        if let cached = points[deviceID] { return cached }
        let loaded = (try? JSONDecoder().decode([TrackPoint].self, from: Data(contentsOf: fileURL(deviceID)))) ?? []
        points[deviceID] = loaded
        return loaded
    }

    private func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(20))
            self?.saveNow()
        }
    }

    func saveNow() {
        saveScheduled = false
        let cutoff = Date().timeIntervalSince1970 - keepDays * 86400
        for id in dirty {
            var list = points[id] ?? []
            list.removeAll { $0.t < cutoff }
            points[id] = list
            if let data = try? JSONEncoder().encode(list) { try? data.write(to: fileURL(id), options: .atomic) }
        }
        dirty.removeAll()
    }

    /// Seconds the car stood with the engine on, from the recorded points: two
    /// points standing still in a row, the later one with engine revs.
    func idleSeconds(_ deviceID: String, from: TimeInterval, to: TimeInterval) -> TimeInterval {
        let list = allPoints(deviceID)
        var total: TimeInterval = 0
        for (a, b) in zip(list, list.dropFirst()) where a.t >= from && b.t <= to {
            let dt = b.t - a.t
            if dt > 0 && dt <= 150 && a.kph < 5 && b.kph < 5 && (b.rpm ?? 0) > 0 { total += dt }
        }
        return total
    }

    // MARK: input

    /// Live position from the ESP (about once a second). Thinned like the
    /// firmware does: every 3 s / 20 m while moving, once a minute standing.
    /// 2.4.270: returns the time of the last point before a hole (positions
    /// missed on the way), so the board can be asked for them at once.
    @discardableResult
    func ingestLive(deviceID: String, state: VehicleState) -> TimeInterval? {
        guard state.gpsValid, abs(state.latitude) > 0.0001 || abs(state.longitude) > 0.0001 else { return nil }
        let t = state.gpsTime > 1_700_000_000 ? TimeInterval(state.gpsTime) : Date().timeIntervalSince1970
        let p = TrackPoint(t: t, lat: state.latitude, lon: state.longitude, kph: state.gpsSpeed, course: state.gpsCourse,
                           temp: state.coolantValid && state.coolantC > 0 ? state.coolantC : nil)
        if state.rpmValid && state.rpm > 0 { rpmPeak[deviceID] = max(rpmPeak[deviceID] ?? 0, state.rpm) }
        var list = allPoints(deviceID)
        var holeFrom: TimeInterval? = nil
        if let last = list.last {
            if p.t <= last.t { return nil }
            let moving = p.kph >= 5
            let wasMoving = last.kph >= 5
            let dt = p.t - last.t
            let far = p.location.distance(from: last.location) >= 20
            guard moving != wasMoving || (moving && (dt >= 3 || far)) || (!moving && dt >= 60) else { return nil }
            if dt > 10 && p.location.distance(from: last.location) > 80 { holeFrom = last.t }
        }
        var stored = p
        stored.rpm = rpmPeak.removeValue(forKey: deviceID)
        list.append(stored)
        points[deviceID] = list
        dirty.insert(deviceID)
        revision &+= 1
        scheduleSave()
        return holeFrom
    }

    /// Points recorded by the ESP while the app was not listening.
    func merge(deviceID: String, history: [TrackPoint], save: Bool = true) {
        guard !history.isEmpty else { return }
        var byTime = Dictionary(allPoints(deviceID).map { ($0.t, $0) }, uniquingKeysWith: { a, _ in a })
        for p in history {
            guard var old = byTime[p.t] else { byTime[p.t] = p; continue }
            // A live point may miss the engine readings the board recorded.
            old.temp = old.temp ?? p.temp
            if let r = p.rpm { old.rpm = max(old.rpm ?? 0, r) }
            byTime[p.t] = old
        }
        points[deviceID] = byTime.values.sorted { $0.t < $1.t }
        dirty.insert(deviceID)
        revision &+= 1
        if save { saveNow() } else { scheduleSave() }
    }

    func lastSynced(_ deviceID: String) -> UInt32 {
        UInt32(UserDefaults.standard.integer(forKey: "track.synced.\(deviceID)"))
    }
    func setLastSynced(_ deviceID: String, _ t: UInt32) {
        UserDefaults.standard.set(Int(t), forKey: "track.synced.\(deviceID)")
    }

    /// Decodes one firmware batch: base64 of 16-byte records
    /// (u32 t, i32 lat*1e6, i32 lon*1e6, u8 kph, u8 course/2, u16 flags).
    static func decodeBatch(_ b64: String) -> [TrackPoint] {
        guard let data = Data(base64Encoded: b64) else { return [] }
        var out: [TrackPoint] = []
        data.withUnsafeBytes { raw in
            var i = 0
            while i + 16 <= raw.count {
                let t = raw.loadUnaligned(fromByteOffset: i, as: UInt32.self).littleEndian
                let lat = raw.loadUnaligned(fromByteOffset: i + 4, as: Int32.self).littleEndian
                let lon = raw.loadUnaligned(fromByteOffset: i + 8, as: Int32.self).littleEndian
                let kph = raw[i + 12]
                let crs = raw[i + 13]
                if t > 1_700_000_000, lat != 0 || lon != 0 {
                    // 13.41-MAIN: flags bits1-7 = peak rpm/100, bits8-15 = coolant + 40 (0 = unknown).
                    let flags = UInt16(raw[i + 14]) | UInt16(raw[i + 15]) << 8
                    let rpm = Int(flags >> 1 & 0x7F) * 100
                    let temp = Int(flags >> 8)
                    out.append(TrackPoint(t: TimeInterval(t), lat: Double(lat) / 1e6, lon: Double(lon) / 1e6,
                                          kph: Double(kph), course: Double(crs) * 2,
                                          temp: temp > 0 ? temp - 40 : nil, rpm: rpm > 0 ? rpm : nil))
                }
                i += 16
            }
        }
        return out
    }

    /// 2.4.130: km really driven (trips only, parked GPS drift excluded).
    func distanceKm(_ deviceID: String, from: Date, to: Date) -> Double {
        let a = from.timeIntervalSince1970, b = to.timeIntervalSince1970
        guard b > a else { return 0 }
        let list = allPoints(deviceID).filter { $0.t >= a && $0.t <= b }
        return analyse(list).trips.reduce(0) { $0 + $1.distance } / 1000
    }

    // MARK: analysis

    func days(_ deviceID: String) -> [Date] {
        let cal = Calendar.current
        let set = Set(allPoints(deviceID).map { cal.startOfDay(for: Date(timeIntervalSince1970: $0.t)) })
        return set.sorted(by: >)
    }

    func points(_ deviceID: String, on day: Date) -> [TrackPoint] {
        let start = Calendar.current.startOfDay(for: day).timeIntervalSince1970
        let end = start + 86400
        return allPoints(deviceID).filter { $0.t >= start && $0.t < end }
    }

    /// Splits a day into trips and stops.
    /// 2.4.126: a parked car's GPS wanders (up to ~100 m and 5-8 km/h), which
    /// used to show up as short "trips". Now a point counts as driving only at
    /// 10 km/h or more, short slow spells (lights, traffic) stay inside a trip,
    /// and a trip must really go somewhere (>= 300 m, >= 250 m from its start,
    /// top speed >= 15 km/h). Everything else is part of a stop.
    static let movingKph = 10.0

    func analyse(_ list: [TrackPoint]) -> (trips: [Trip], stops: [TripStop]) {
        guard list.count > 1 else { return ([], []) }
        // 1. candidate trips: runs of driving points, allowing short pauses
        var candidates: [[TrackPoint]] = []
        var run: [TrackPoint] = []
        var slowSince: TimeInterval? = nil
        for (i, p) in list.enumerated() {
            let moving = p.kph >= Self.movingKph
            if run.isEmpty {
                if moving { run = i > 0 ? [list[i - 1], p] : [p] }
                continue
            }
            let gap = p.t - run.last!.t
            if gap >= Self.stopMinimum { candidates.append(run); run = moving ? [p] : []; slowSince = nil; continue }
            if moving {
                slowSince = nil
                run.append(p)
            } else {
                if slowSince == nil { slowSince = p.t }
                if p.t - slowSince! >= Self.stopMinimum {
                    // parked: end the trip at the last driving point
                    while let last = run.last, last.kph < Self.movingKph, run.count > 2 { run.removeLast() }
                    candidates.append(run); run = []; slowSince = nil
                } else {
                    run.append(p)
                }
            }
        }
        if !run.isEmpty {
            while let last = run.last, last.kph < Self.movingKph, run.count > 2,
                  let s = slowSince, last.t >= s { run.removeLast() }
            candidates.append(run)
        }

        // 2. keep only real trips
        let trips: [Trip] = candidates.compactMap { pts in
            guard pts.count >= 2, let first = pts.first else { return nil }
            let trip = Trip(id: first.t, points: pts)
            let reach = pts.map { $0.location.distance(from: first.location) }.max() ?? 0
            guard trip.distance >= 300, reach >= 250, trip.maxSpeed >= 15 else { return nil }
            return trip
        }

        // 3. stops are the time between trips (and before the first / after the last)
        var stops: [TripStop] = []
        func addStop(from: TimeInterval, to: TimeInterval) {
            guard to - from >= Self.stopMinimum else { return }
            let inside = list.filter { $0.t >= from && $0.t <= to }
            guard !inside.isEmpty else { return }
            let lats = inside.map(\.lat).sorted(), lons = inside.map(\.lon).sorted()
            let c = CLLocationCoordinate2D(latitude: lats[lats.count / 2], longitude: lons[lons.count / 2])
            stops.append(TripStop(id: from, start: Date(timeIntervalSince1970: from),
                                  end: Date(timeIntervalSince1970: to), coordinate: c))
        }
        var cursor = list.first!.t
        for trip in trips {
            addStop(from: cursor, to: trip.points.first!.t)
            cursor = trip.points.last!.t
        }
        addStop(from: cursor, to: list.last!.t)
        return (trips, stops)
    }
}
