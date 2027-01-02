import CoreLocation
import Foundation
import Network

/// 2.4.288: maps of Iraq kept on the phone, one download per governorate or the
/// whole country: the map itself, the names to search and the roads to route.
/// The files are built by maps/build.py and published on GitHub; the fonts and
/// icons come from OpenFreeMap, whose terms ask the app to name itself.
@MainActor
final class OfflineMaps: ObservableObject {
    static let shared = OfflineMaps()

    struct Region: Codable, Identifiable, Equatable {
        let code: String
        let ar: String
        let en: String
        let bbox: [Double]
        let map: Int
        let graph: Int
        let places: Int
        var id: String { code }
        var bytes: Int { map + graph + places }
        var title: String { JL(ar, en) }
        func holds(_ p: CLLocationCoordinate2D) -> Bool {
            bbox.count == 4 && p.longitude >= bbox[0] && p.latitude >= bbox[1] && p.longitude <= bbox[2] && p.latitude <= bbox[3]
        }
        var area: Double { bbox.count == 4 ? (bbox[2] - bbox[0]) * (bbox[3] - bbox[1]) : 0 }
    }

    @Published private(set) var regions: [Region] = []
    @Published private(set) var installed: [Region] = []
    @Published private(set) var busy: String?
    @Published private(set) var progress = 0.0
    @Published private(set) var error = ""
    @Published private(set) var online = true

    private static let release = "https://github.com/mohanedbaqi-droid/JOURNEY/releases/download/offline-maps/"
    private static let tileHost = "https://tiles.openfreemap.org/"
    private let monitor = NWPathMonitor()
    private var download: Task<Void, Never>?
    private var router: (code: String, router: OfflineRouter)?
    private var names: [String: [(name: String, key: String, lat: Double, lon: Double)]] = [:]

    nonisolated static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("OfflineMaps", isDirectory: true)
    }

    private init() {
        readInstalled()
        if let data = try? Data(contentsOf: Self.folder.appendingPathComponent("index.json")),
           let list = try? JSONDecoder().decode([Region].self, from: data) { regions = list }
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in self?.online = up }
        }
        monitor.start(queue: DispatchQueue(label: "journey.offline.network"))
    }

    private func readInstalled() {
        let found = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        installed = found.compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("region.json")) else { return nil }
            return try? JSONDecoder().decode(Region.self, from: data)
        }.sorted { $0.area < $1.area }
    }

    // MARK: - Download

    private static func request(_ address: String) -> URLRequest {
        var request = URLRequest(url: URL(string: address)!)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        request.setValue("SayartiIQ/\(version) (offline map)", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func fetch(_ address: String) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request(address))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    func refresh() async {
        do {
            let data = try await Self.fetch(Self.release + "index.json")
            regions = try JSONDecoder().decode([Region].self, from: data).sorted { a, b in
                a.code == "IQ" || (b.code != "IQ" && a.title < b.title)
            }
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try data.write(to: Self.folder.appendingPathComponent("index.json"))
            error = ""
        } catch {
            if regions.isEmpty { self.error = JL("ما كدر يجيب قائمة الخرائط، تأكد من النت.", "Could not get the list of maps; check the network.") }
        }
    }

    func start(_ region: Region) {
        guard busy == nil else { return }
        busy = region.code
        progress = 0
        error = ""
        download = Task {
            do {
                try await fetchStyle()
                try await fetchRegion(region)
            } catch {
                if !Task.isCancelled { self.error = JL("ما كمل التحميل، جرب مرة ثانية.", "The download did not finish; try again.") }
            }
            busy = nil
            readInstalled()
        }
    }

    func cancel() {
        download?.cancel()
    }

    func delete(_ code: String) {
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(code))
        router = nil
        names = [:]
        readInstalled()
    }

    private func fetchRegion(_ region: Region) async throws {
        let part = Self.folder.appendingPathComponent(region.code + ".part", isDirectory: true)
        try? FileManager.default.removeItem(at: part)
        try FileManager.default.createDirectory(at: part, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: part) }
        var before = 0
        for (suffix, name, size) in [(".places.json", "places.json", region.places), (".graph", "graph", region.graph),
                                     (".mbtiles", "map.mbtiles", region.map)] {
            let done = before
            try await save(Self.release + region.code + suffix, to: part.appendingPathComponent(name)) { bytes in
                self.progress = Double(done + bytes) / Double(max(1, region.bytes))
            }
            before += size
        }
        try JSONEncoder().encode(region).write(to: part.appendingPathComponent("region.json"))
        let home = Self.folder.appendingPathComponent(region.code, isDirectory: true)
        try? FileManager.default.removeItem(at: home)
        try FileManager.default.moveItem(at: part, to: home)
        var kept = home
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? kept.setResourceValues(values)
        router = nil
        names = [:]
    }

    private func save(_ address: String, to: URL, bytes: @escaping @MainActor (Int) -> Void) async throws {
        let box = DownloadBox()
        var watch: Task<Void, Never>?
        defer { watch?.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
                let task = URLSession.shared.downloadTask(with: Self.request(address)) { file, response, failure in
                    guard let file, (response as? HTTPURLResponse)?.statusCode == 200 else {
                        done.resume(throwing: failure ?? URLError(.badServerResponse))
                        return
                    }
                    do {
                        try FileManager.default.moveItem(at: file, to: to)
                        done.resume()
                    } catch {
                        done.resume(throwing: error)
                    }
                }
                box.task = task
                watch = Task { @MainActor in
                    while !Task.isCancelled {
                        bytes(Int(task.countOfBytesReceived))
                        try? await Task.sleep(for: .milliseconds(400))
                    }
                }
                task.resume()
            }
        } onCancel: {
            box.task?.cancel()
        }
    }

    private final class DownloadBox: @unchecked Sendable {
        var task: URLSessionDownloadTask?
    }

    /// The map's style, letters and icons, kept once for all governorates.
    private func fetchStyle() async throws {
        let home = Self.folder.appendingPathComponent("style", isDirectory: true)
        let ready = home.appendingPathComponent("liberty.json")
        if FileManager.default.fileExists(atPath: ready.path) { return }
        let ranges = ["0-255", "256-511", "512-767", "768-1023", "1024-1279", "1536-1791", "1792-2047", "2048-2303",
                      "8192-8447", "64256-64511", "64512-64767", "64768-65023", "65024-65279"]
        for font in ["Noto Sans Regular", "Noto Sans Bold", "Noto Sans Italic"] {
            let dir = home.appendingPathComponent("glyphs/" + font, isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoded = font.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? font
            for range in ranges {
                let data = try await Self.fetch(Self.tileHost + "fonts/\(encoded)/\(range).pbf")
                try data.write(to: dir.appendingPathComponent(range + ".pbf"))
            }
        }
        let style = try await Self.fetch(Self.tileHost + "styles/liberty")
        guard let json = try JSONSerialization.jsonObject(with: style) as? [String: Any],
              let sprite = json["sprite"] as? String else { throw URLError(.cannotParseResponse) }
        for suffix in [".json", ".png", "@2x.json", "@2x.png"] {
            try await Self.fetch(sprite + suffix).write(to: home.appendingPathComponent("sprite" + suffix))
        }
        try style.write(to: ready)
    }

    // MARK: - Map

    /// The style that draws from the phone, for a place inside a downloaded
    /// map; used when there is no internet. The app's folder moves with each
    /// update, so the file is written again with today's path.
    func styleURL(near: CLLocationCoordinate2D?) -> URL? {
        guard let region = installed.first(where: { near != nil && $0.holds(near!) }) ?? installed.first else { return nil }
        let home = Self.folder.appendingPathComponent("style", isDirectory: true)
        guard let data = try? Data(contentsOf: home.appendingPathComponent("liberty.json")),
              var style = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var sources = style["sources"] as? [String: Any],
              let layers = style["layers"] as? [[String: Any]] else { return nil }
        let tiles = Self.folder.appendingPathComponent(region.code + "/map.mbtiles")
        sources["openmaptiles"] = ["type": "vector", "url": "mbtiles://" + tiles.path]
        sources["ne2_shaded"] = nil
        style["sources"] = sources
        style["layers"] = layers.filter { $0["source"] as? String != "ne2_shaded" }
        style["glyphs"] = home.appendingPathComponent("glyphs").absoluteString + "{fontstack}/{range}.pbf"
        style["sprite"] = home.appendingPathComponent("sprite").absoluteString
        let out = home.appendingPathComponent("offline-\(region.code).json")
        guard let written = try? JSONSerialization.data(withJSONObject: style),
              (try? written.write(to: out, options: .atomic)) != nil else { return nil }
        return out
    }

    // MARK: - Search and routes

    private static func plain(_ text: String) -> String {
        var s = text.lowercased()
        for (a, b) in [("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ة", "ه"), ("ى", "ي"), ("ـ", "")] { s = s.replacingOccurrences(of: a, with: b) }
        return s
    }

    private func places(_ region: Region) -> [(name: String, key: String, lat: Double, lon: Double)] {
        if let list = names[region.code] { return list }
        let file = Self.folder.appendingPathComponent(region.code + "/places.json")
        let raw = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[Any]] ?? []
        let list: [(name: String, key: String, lat: Double, lon: Double)] = raw.compactMap { row in
            guard row.count >= 3, let name = row[0] as? String,
                  let lat = (row[1] as? NSNumber)?.doubleValue, let lon = (row[2] as? NSNumber)?.doubleValue else { return nil }
            return (name, Self.plain(name), lat, lon)
        }
        names[region.code] = list
        return list
    }

    /// Every downloaded governorate, nearest first; all of Iraq holds the rest.
    func search(_ text: String, near: CLLocationCoordinate2D?) -> [MapPlace] {
        let words = Self.plain(text).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        let whole = installed.filter { $0.code == "IQ" }
        let here = near.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        var found: [(place: MapPlace, meters: Double)] = []
        var seen = Set<String>()
        for region in whole.isEmpty ? installed : whole {
            for p in places(region) where words.allSatisfy({ p.key.contains($0) }) {
                guard seen.insert("\(p.key) \(p.lat) \(p.lon)").inserted else { continue }
                let meters = here?.distance(from: CLLocation(latitude: p.lat, longitude: p.lon)) ?? 0
                let far = here == nil ? "" : " • " + PlaceService.distanceText(meters)
                found.append((MapPlace(name: p.name, detail: region.title + far, lat: p.lat, lon: p.lon), meters))
            }
        }
        return found.sorted { $0.meters < $1.meters }.prefix(10).map(\.place)
    }

    /// What to say when a search without internet finds nothing.
    var nothingFound: String {
        if installed.isEmpty {
            return JL("ماكو نت وما منزّل أي خريطة. نزّلها من «خرائط بدون نت».", "No internet and no map downloaded. Get one in Offline maps.")
        }
        return JL("ماكو نتائج بالخرائط المنزّلة: ", "Nothing in the downloaded maps: ") + installed.map(\.title).joined(separator: "، ")
            + JL(". إذا المكان بمحافظة ثانية نزّلها.", ". If the place is in another governorate, download it.")
    }

    /// The smallest downloaded map holding both ends.
    func route(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, walking: Bool) async -> NavRoute? {
        for region in installed where region.holds(from) && region.holds(to) {
            if router?.code != region.code {
                let file = Self.folder.appendingPathComponent(region.code + "/graph")
                guard let made = await Task.detached(operation: { OfflineRouter(url: file) }).value else { continue }
                router = (region.code, made)
            }
            guard let engine = router?.router else { continue }
            if let found = await Task.detached(operation: { engine.route(from: from, to: to, walking: walking) }).value { return found }
        }
        return nil
    }
}
