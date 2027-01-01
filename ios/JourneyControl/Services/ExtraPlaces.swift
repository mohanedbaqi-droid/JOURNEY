import UIKit
import CoreLocation
import MapLibre

/// 2.4.283: places the base map does not have, taken from Overture Maps
/// (overturemaps.org) for Basra. Drawn over the map and found by the search.
enum ExtraPlaces {
    private static let file = Bundle.main.url(forResource: "places", withExtension: "json")

    private static let all: [(name: String, key: String, lat: Double, lon: Double)] = {
        guard let file, let data = try? Data(contentsOf: file),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let features = json["features"] as? [[String: Any]] else { return [] }
        return features.compactMap { f in
            guard let name = (f["properties"] as? [String: Any])?["name"] as? String,
                  let c = (f["geometry"] as? [String: Any])?["coordinates"] as? [Double], c.count == 2 else { return nil }
            return (name, plain(name), c[1], c[0])
        }
    }()

    /// Arabic letters that people type either way.
    private static func plain(_ text: String) -> String {
        var s = text.lowercased()
        for (a, b) in [("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ة", "ه"), ("ى", "ي"), ("ـ", "")] { s = s.replacingOccurrences(of: a, with: b) }
        return s
    }

    static func search(_ text: String, near: CLLocationCoordinate2D?) -> [MapPlace] {
        let words = plain(text).split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        var found = all.filter { p in words.allSatisfy { p.key.contains($0) } }
        var from: CLLocation?
        if let near {
            let me = CLLocation(latitude: near.latitude, longitude: near.longitude)
            from = me
            found.sort { me.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lon)) < me.distance(from: CLLocation(latitude: $1.lat, longitude: $1.lon)) }
        }
        return found.prefix(6).map { p in
            let away = from.map { " • " + PlaceService.distanceText($0.distance(from: CLLocation(latitude: p.lat, longitude: p.lon))) } ?? ""
            return MapPlace(name: p.name, detail: "Overture" + away, lat: p.lat, lon: p.lon)
        }
    }

    static func add(to style: MLNStyle, theme: HomeTheme) {
        guard let file, style.source(withIdentifier: "extra-places") == nil else { return }
        let source = MLNShapeSource(identifier: "extra-places", url: file, options: nil)
        style.addSource(source)
        let dark = theme != .classic && theme.scheme != .light
        let layer = MLNSymbolStyleLayer(identifier: "extra-places", source: source)
        layer.minimumZoomLevel = 15
        layer.text = NSExpression(forKeyPath: "name")
        layer.textFontNames = NSExpression(forConstantValue: ["Noto Sans Regular"])
        layer.textFontSize = NSExpression(forConstantValue: 11.5)
        layer.textColor = NSExpression(forConstantValue: dark ? UIColor.white : UIColor(white: 0.18, alpha: 1))
        layer.textHaloColor = NSExpression(forConstantValue: dark ? UIColor.black : UIColor.white)
        layer.textHaloWidth = NSExpression(forConstantValue: 1.4)
        style.addLayer(layer)
    }
}
