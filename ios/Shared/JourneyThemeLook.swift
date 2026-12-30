import SwiftUI

/// The app's theme as the widget and the Live Activity draw it.
struct JourneyThemeLook {
    let accent: Color
    let top: Color
    let bottom: Color
    let light: Bool
    /// Lettering: dark on the two light themes.
    var ink: Color { light ? Color(red: 0.07, green: 0.14, blue: 0.18) : .white }

    /// nil for the classic look, which keeps its own colours.
    static func named(_ name: String?) -> JourneyThemeLook? {
        switch name {
        case "calm": return .init(accent: Color(red: 0.55, green: 0.72, blue: 0.95), top: Color(red: 0.06, green: 0.09, blue: 0.16), bottom: Color(red: 0, green: 0, blue: 0), light: false)
        case "light": return .init(accent: Color(red: 0.15, green: 0.39, blue: 0.92), top: Color(red: 0.97, green: 0.98, blue: 1.0), bottom: Color(red: 0.87, green: 0.91, blue: 0.96), light: true)
        case "sport": return .init(accent: Color(red: 0.13, green: 0.8, blue: 0.93), top: Color(red: 0.04, green: 0.08, blue: 0.15), bottom: Color(red: 0.01, green: 0.02, blue: 0.05), light: false)
        case "gold": return .init(accent: Color(red: 0.85, green: 0.68, blue: 0.3), top: Color(red: 0.13, green: 0.1, blue: 0.06), bottom: Color(red: 0.04, green: 0.03, blue: 0.02), light: false)
        case "carbon": return .init(accent: Color(red: 0.93, green: 0.2, blue: 0.24), top: Color(red: 0.12, green: 0.12, blue: 0.13), bottom: Color(red: 0.04, green: 0.04, blue: 0.05), light: false)
        case "glass": return .init(accent: Color(red: 0.5, green: 0.7, blue: 1.0), top: Color(red: 0.26, green: 0.16, blue: 0.52), bottom: Color(red: 0.08, green: 0.07, blue: 0.22), light: false)
        case "map": return .init(accent: Color(red: 0.13, green: 0.8, blue: 0.93), top: Color(red: 0.06, green: 0.09, blue: 0.15), bottom: Color(red: 0.02, green: 0.04, blue: 0.07), light: false)
        case "silver": return .init(accent: Color(red: 0.62, green: 0.7, blue: 0.82), top: Color(red: 0.22, green: 0.24, blue: 0.28), bottom: Color(red: 0.08, green: 0.09, blue: 0.11), light: false)
        case "ocean": return .init(accent: Color(red: 0.2, green: 0.7, blue: 0.9), top: Color(red: 0.0, green: 0.32, blue: 0.48), bottom: Color(red: 0.0, green: 0.08, blue: 0.16), light: false)
        case "sunset": return .init(accent: Color(red: 0.98, green: 0.52, blue: 0.28), top: Color(red: 0.55, green: 0.2, blue: 0.14), bottom: Color(red: 0.12, green: 0.05, blue: 0.12), light: false)
        case "forest": return .init(accent: Color(red: 0.22, green: 0.72, blue: 0.46), top: Color(red: 0.04, green: 0.24, blue: 0.17), bottom: Color(red: 0.01, green: 0.07, blue: 0.05), light: false)
        case "cluster": return .init(accent: Color(red: 0.95, green: 0.22, blue: 0.18), top: Color(red: 0.1, green: 0.1, blue: 0.12), bottom: Color(red: 0, green: 0, blue: 0), light: false)
        case "uconnect": return .init(accent: Color(red: 0.87, green: 0.12, blue: 0.16), top: Color(red: 0.12, green: 0.13, blue: 0.17), bottom: Color(red: 0.02, green: 0.02, blue: 0.03), light: false)
        case "neon": return .init(accent: Color(red: 1.0, green: 0.18, blue: 0.75), top: Color(red: 0.05, green: 0, blue: 0.1), bottom: Color(red: 0.14, green: 0, blue: 0.2), light: false)
        case "desert": return .init(accent: Color(red: 0.68, green: 0.38, blue: 0.12), top: Color(red: 0.98, green: 0.93, blue: 0.82), bottom: Color(red: 0.91, green: 0.8, blue: 0.62), light: true)
        case "violet": return .init(accent: Color(red: 0.7, green: 0.52, blue: 1.0), top: Color(red: 0.28, green: 0.1, blue: 0.48), bottom: Color(red: 0.07, green: 0.03, blue: 0.18), light: false)
        default: return nil
        }
    }
}
