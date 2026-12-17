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
    private var saveScheduled = false
    private let keepDays: Double = 90
    static let stopMinimum: TimeInterval = 180

    // MARK: storage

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

    // MARK: input

    /// Live position from the ESP (about once a second). Thinned like the
    /// firmware does: every 3 s / 20 m while moving, once a minute standing.
    func ingestLive(deviceID: String, state: VehicleState) {
        guard state.gpsValid, abs(state.latitude) > 0.0001 || abs(state.longitude) > 0.0001 else { return }
        let t = state.gpsTime > 1_700_000_000 ? TimeInterval(state.gpsTime) : Date().timeIntervalSince1970
        let p = TrackPoint(t: t, lat: state.latitude, lon: state.longitude, kph: state.gpsSpeed, course: state.gpsCourse)
        var list = allPoints(deviceID)
        if let last = list.last {
            if p.t <= last.t { return }
            let moving = p.kph >= 5
            let wasMoving = last.kph >= 5
            let dt = p.t - last.t
            let far = p.location.distance(from: last.location) >= 20
            guard moving != wasMoving || (moving && (dt >= 3 || far)) || (!moving && dt >= 60) else { return }
        }
        list.append(p)
        points[deviceID] = list
        dirty.insert(deviceID)
        revision &+= 1
        scheduleSave()
    }

    /// Points recorded by the ESP while the app was not listening.
    func merge(deviceID: String, history: [TrackPoint]) {
        guard !history.isEmpty else { return }
        var byTime = Dictionary(allPoints(deviceID).map { ($0.t, $0) }, uniquingKeysWith: { a, _ in a })
        for p in history where byTime[p.t] == nil { byTime[p.t] = p }
        points[deviceID] = byTime.values.sorted { $0.t < $1.t }
        dirty.insert(deviceID)
        revision &+= 1
        saveNow()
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
                    out.append(TrackPoint(t: TimeInterval(t), lat: Double(lat) / 1e6, lon: Double(lon) / 1e6,
                                          kph: Double(kph), course: Double(crs) * 2))
                }
                i += 16
            }
        }
        return out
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

    /// Splits a day into trips and stops. A stop is standing (or no new
    /// position) for 3 minutes or more within ~150 m.
    func analyse(_ list: [TrackPoint]) -> (trips: [Trip], stops: [TripStop]) {
        guard list.count > 1 else { return ([], []) }
        var trips: [Trip] = []
        var stops: [TripStop] = []
        var current: [TrackPoint] = [list[0]]
        var standStart: TrackPoint? = list[0].kph < 5 ? list[0] : nil

        func closeTrip() {
            if current.count >= 2 {
                let trip = Trip(id: current[0].t, points: current)
                if trip.distance >= 200 { trips.append(trip) }
            }
        }

        for p in list.dropFirst() {
            let prev = current.last!
            let gap = p.t - prev.t
            if gap >= Self.stopMinimum && p.location.distance(from: prev.location) < 300 {
                // No position for a while and the car is still where it was: parked.
                closeTrip()
                let s = standStart ?? prev
                stops.append(TripStop(id: s.t, start: Date(timeIntervalSince1970: s.t),
                                      end: Date(timeIntervalSince1970: p.t), coordinate: prev.coordinate))
                current = [p]
                standStart = p.kph < 5 ? p : nil
                continue
            }
            if gap >= 900 { closeTrip(); current = [p]; standStart = p.kph < 5 ? p : nil; continue }
            if p.kph < 5 {
                if standStart == nil { standStart = p }
            } else if let s = standStart {
                if p.t - s.t >= Self.stopMinimum && p.location.distance(from: s.location) < 150 {
                    closeTrip()
                    stops.append(TripStop(id: s.t, start: Date(timeIntervalSince1970: s.t),
                                          end: Date(timeIntervalSince1970: prev.t), coordinate: s.coordinate))
                    current = [prev]
                }
                standStart = nil
            }
            current.append(p)
        }
        closeTrip()
        if let s = standStart, let last = list.last, last.t - s.t >= Self.stopMinimum {
            stops.append(TripStop(id: s.t, start: Date(timeIntervalSince1970: s.t),
                                  end: Date(timeIntervalSince1970: last.t), coordinate: s.coordinate))
        }
        return (trips, stops)
    }
}
