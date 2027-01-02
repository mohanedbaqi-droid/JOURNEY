import CoreLocation
import Foundation

/// 2.4.278: place search and driving routes from Geoapify, on OpenStreetMap
/// data, the same service the Android app uses.
struct MapPlace: Codable, Identifiable, Equatable {
    var name: String
    var detail: String
    var lat: Double
    var lon: Double
    var id: String { "\(lat),\(lon)" }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
}

struct RouteStep: Equatable {
    let text: String
    let from: Int
}

struct NavRoute: Equatable {
    let points: [CLLocationCoordinate2D]
    let meters: Double
    let seconds: Double
    let steps: [RouteStep]

    static func == (a: NavRoute, b: NavRoute) -> Bool { a.meters == b.meters && a.seconds == b.seconds && a.points.count == b.points.count }

    /// The nearest point of the route to [here] and how far away it is.
    func nearest(_ here: CLLocationCoordinate2D) -> (index: Int, meters: Double) {
        let me = CLLocation(latitude: here.latitude, longitude: here.longitude)
        var best = (index: 0, meters: Double.greatestFiniteMagnitude)
        for (i, p) in points.enumerated() {
            let d = me.distance(from: CLLocation(latitude: p.latitude, longitude: p.longitude))
            if d < best.meters { best = (i, d) }
        }
        return best
    }

    /// The next turn ahead of [here] and the road distance to it.
    func next(_ here: CLLocationCoordinate2D) -> (text: String, meters: Double, step: Int)? {
        let at = nearest(here).index
        guard let step = steps.first(where: { $0.from > at }) else { return nil }
        var length = 0.0
        var i = at
        while i < min(step.from, points.count - 1) {
            length += CLLocation(latitude: points[i].latitude, longitude: points[i].longitude)
                .distance(from: CLLocation(latitude: points[i + 1].latitude, longitude: points[i + 1].longitude))
            i += 1
        }
        return (step.text, length, step.from)
    }

    /// The compass direction of the route where the driver is.
    func heading(_ here: CLLocationCoordinate2D) -> Double {
        guard points.count > 1 else { return 0 }
        let i = min(nearest(here).index, points.count - 2)
        let a = points[i], b = points[i + 1]
        let east = (b.longitude - a.longitude) * cos(a.latitude * .pi / 180)
        let degrees = atan2(east, b.latitude - a.latitude) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }
}

enum PlaceService {
    static let keyName = "journey.geoapify.key"
    private static let savedName = "journey.places.saved"

    /// Written into Info.plist by the build from the GEOAPIFY_KEY secret, or
    /// pasted by the owner in the search sheet.
    static var key: String {
        let built = Bundle.main.object(forInfoDictionaryKey: "GeoapifyKey") as? String ?? ""
        return built.isEmpty ? (UserDefaults.standard.string(forKey: keyName) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : built
    }

    static var saved: [MapPlace] {
        get { (try? JSONDecoder().decode([MapPlace].self, from: UserDefaults.standard.data(forKey: savedName) ?? Data())) ?? [] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: savedName) }
    }

    private static func json(_ path: String, _ query: [String: String]) async -> [String: Any]? {
        var url = URLComponents(string: "https://api.geoapify.com/v1/" + path)!
        url.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } + [URLQueryItem(name: "apiKey", value: key)]
        guard let address = url.url,
              let (data, response) = try? await URLSession.shared.data(from: address),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// Every source in one list, closest first, each with its distance; the same
    /// place from two sources shows once.
    static func nearestFirst(_ found: [MapPlace], near: CLLocationCoordinate2D?) -> [MapPlace] {
        var kept: [MapPlace] = []
        for place in found {
            let at = CLLocation(latitude: place.lat, longitude: place.lon)
            if !kept.contains(where: { $0.name.lowercased() == place.name.lowercased()
                && at.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lon)) < 50 }) { kept.append(place) }
        }
        guard let near else { return kept }
        let me = CLLocation(latitude: near.latitude, longitude: near.longitude)
        return kept.map { place in (place, me.distance(from: CLLocation(latitude: place.lat, longitude: place.lon))) }
            .sorted { $0.1 < $1.1 }
            .map { place, meters in
                var shown = place
                if !shown.detail.contains(" • ") { shown.detail += " • " + distanceText(meters) }
                return shown
            }
    }

    /// Nil when the service could not be reached or refused the key.
    static func search(_ text: String, near: CLLocationCoordinate2D?) async -> [MapPlace]? {
        var query = ["text": text, "limit": "10", "filter": "countrycode:iq", "lang": "ar"]
        if let near { query["bias"] = "proximity:\(near.longitude),\(near.latitude)" }
        guard let answer = await json("geocode/autocomplete", query),
              let features = answer["features"] as? [[String: Any]] else { return nil }
        return features.compactMap { feature in
            guard let p = feature["properties"] as? [String: Any],
                  let lat = (p["lat"] as? NSNumber)?.doubleValue, let lon = (p["lon"] as? NSNumber)?.doubleValue else { return nil }
            let full = p["formatted"] as? String ?? ""
            return MapPlace(name: p["address_line1"] as? String ?? full, detail: p["address_line2"] as? String ?? full, lat: lat, lon: lon)
        }
    }

    /// The service when it answers, otherwise the downloaded map.
    @MainActor
    static func route(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, walking: Bool = false) async -> NavRoute? {
        if OfflineMaps.shared.online, !key.isEmpty, let found = await onlineRoute(from: from, to: to, walking: walking) { return found }
        return await OfflineMaps.shared.route(from: from, to: to, walking: walking)
    }

    private static func onlineRoute(from: CLLocationCoordinate2D, to: CLLocationCoordinate2D, walking: Bool) async -> NavRoute? {
        let query = ["waypoints": "\(from.latitude),\(from.longitude)|\(to.latitude),\(to.longitude)",
                     "mode": walking ? "walk" : "drive", "details": "instruction_details"]
        let answer = await json("routing", query)
        guard let feature = (answer?["features"] as? [[String: Any]])?.first,
              let properties = feature["properties"] as? [String: Any],
              let lines = (feature["geometry"] as? [String: Any])?["coordinates"] as? [[[Double]]] else { return nil }
        var points: [CLLocationCoordinate2D] = []
        var steps: [RouteStep] = []
        let legs = properties["legs"] as? [[String: Any]] ?? []
        for (number, line) in lines.enumerated() {
            let offset = points.count
            points.append(contentsOf: line.compactMap { $0.count >= 2 ? CLLocationCoordinate2D(latitude: $0[1], longitude: $0[0]) : nil })
            guard number < legs.count else { continue }
            for step in legs[number]["steps"] as? [[String: Any]] ?? [] {
                guard let info = step["instruction"] as? [String: Any],
                      let from = (step["from_index"] as? NSNumber)?.intValue else { continue }
                let kind = info["type"] as? String ?? ""
                if kind.hasPrefix("StartAt") { continue }
                let exit = (info["roundabout_exit"] as? NSNumber)?.intValue
                let text = kind.isEmpty ? (info["text"] as? String ?? "") : NavigationVoice.words(kind, exit: exit)
                steps.append(RouteStep(text: text, from: offset + from))
            }
        }
        guard points.count > 1 else { return nil }
        return NavRoute(points: points, meters: (properties["distance"] as? NSNumber)?.doubleValue ?? 0,
                        seconds: (properties["time"] as? NSNumber)?.doubleValue ?? 0, steps: steps)
    }

    static func distanceText(_ meters: Double) -> String {
        meters >= 1000 ? String(format: JL("%.1f كم", "%.1f km"), meters / 1000) : String(format: JL("%.0f م", "%.0f m"), meters)
    }
    static func summary(_ route: NavRoute) -> String {
        "\(distanceText(route.meters)) • \(max(1, Int((route.seconds / 60).rounded()))) \(JL("دقيقة", "min"))"
    }
}
