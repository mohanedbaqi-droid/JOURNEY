import SwiftUI
import UIKit
import MapLibre

/// 2.4.282: the map takes the theme's colours. Names are always drawn with a
/// halo around them so they can be read on any of them. Classic keeps the
/// map's own colours.
enum MapPaint {
    static func apply(_ style: MLNStyle, theme: HomeTheme) {
        // Added last, so the painting below leaves its colours alone.
        defer { ExtraPlaces.add(to: style, theme: theme) }
        guard theme != .classic, let surface = theme.surfaceColor, let accent = theme.accentColor else { return }
        let dark = theme.scheme != .light
        let base = UIColor(surface)
        let tint = UIColor(accent)
        // A dark theme's land stays a step above black, or the map looks dim.
        let land = dark ? mix(mix(base, .black, 0.2), .white, 0.11) : mix(base, .black, 0.03)
        let water = mix(land, UIColor(red: 0.16, green: 0.55, blue: 0.95, alpha: 1), dark ? 0.42 : 0.38)
        let green = mix(land, UIColor(red: 0.16, green: 0.70, blue: 0.36, alpha: 1), dark ? 0.24 : 0.28)
        let building = mix(land, dark ? .white : .black, 0.08)
        let minor = dark ? mix(land, .white, 0.30) : .white
        let major = dark ? mix(minor, tint, 0.65) : mix(.white, tint, 0.55)
        let casing = mix(land, .black, dark ? 0.35 : 0.18)
        let faint = mix(land, dark ? .white : .black, 0.18)
        let text = dark ? UIColor.white : UIColor(white: 0.12, alpha: 1)
        let halo = dark ? mix(land, .black, 0.5) : UIColor.white

        func value(_ color: UIColor) -> NSExpression { NSExpression(forConstantValue: color) }
        for layer in style.layers {
            let id = layer.identifier
            // 2.4.292: the trip and route lines are layers too; painting them
            // turned them street grey.
            if id.contains("annotations") { continue }
            func has(_ words: String...) -> Bool { words.contains { id.contains($0) } }
            if let back = layer as? MLNBackgroundStyleLayer {
                back.backgroundColor = value(land)
            } else if layer is MLNRasterStyleLayer || has("wetland", "road_area_pattern") {
                layer.isVisible = false
            } else if let fill = layer as? MLNFillStyleLayer {
                let color = has("water") ? water
                    : has("park", "wood", "grass", "pitch", "track", "cemetery") ? green
                    : has("building") ? building : mix(land, dark ? .white : .black, 0.025)
                fill.fillColor = value(color)
                fill.fillOutlineColor = value(color)
            } else if let block = layer as? MLNFillExtrusionStyleLayer {
                block.fillExtrusionColor = value(building)
            } else if let line = layer as? MLNLineStyleLayer {
                let color = has("water") ? water
                    : has("boundary", "rail", "path", "park") ? faint
                    : has("casing") ? casing
                    : has("motorway", "trunk", "primary", "secondary") ? major : minor
                line.lineColor = value(color)
            } else if let label = layer as? MLNSymbolStyleLayer, !has("shield", "one_way") {
                label.textColor = value(text)
                label.textHaloColor = value(halo)
                label.textHaloWidth = NSExpression(forConstantValue: 1.4)
            }
        }
    }

    private static func mix(_ a: UIColor, _ b: UIColor, _ part: CGFloat) -> UIColor {
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * part, green: g1 + (g2 - g1) * part, blue: b1 + (b2 - b1) * part, alpha: 1)
    }
}
