import SwiftUI

// 2.4.253: a theme is more than a colour. Each one has its own corners, card
// edges, list rows, lettering and backdrop, used by every page of the app.

extension HomeTheme {
    var cornerRadius: CGFloat {
        switch self {
        case .classic, .auto: return 24
        case .calm, .violet: return 26
        case .light, .desert: return 18
        case .sport: return 14
        case .gold, .silver: return 8
        case .carbon: return 5
        case .glass, .ocean: return 28
        case .sunset: return 30
        case .forest: return 20
        case .map: return 16
        case .cluster: return 34
        case .uconnect: return 10
        case .neon: return 4
        }
    }

    var fontDesign: Font.Design {
        switch self {
        case .gold, .desert, .forest: return .serif
        case .calm, .glass, .ocean, .sunset, .violet, .light: return .rounded
        default: return .default
        }
    }

    /// The edge drawn around cards.
    var edge: LinearGradient {
        func line(_ colors: [Color]) -> LinearGradient {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        let accent = accentColor ?? .cyan
        switch self {
        case .classic, .auto: return line([JourneyTheme.ink.opacity(0.42), accent.opacity(0.12), JourneyTheme.ink.opacity(0.05)])
        case .gold, .silver: return line([accent, accent.opacity(0.25), accent])
        case .carbon: return line([.white.opacity(0.18), .clear, accent.opacity(0.8)])
        case .sport, .map, .neon: return line([accent, accent.opacity(0.15), accent.opacity(0.7)])
        case .cluster: return line([.white.opacity(0.55), .white.opacity(0.05), .white.opacity(0.30)])
        case .uconnect: return line([.white.opacity(0.22), .black.opacity(0.4), accent.opacity(0.5)])
        case .light, .desert: return line([.black.opacity(0.08), .black.opacity(0.04)])
        default: return line([.white.opacity(0.45), .white.opacity(0.06)])
        }
    }

    var edgeWidth: CGFloat {
        switch self {
        case .cluster: return 2
        case .neon: return 1.5
        default: return 1
        }
    }

    /// Glow around cards.
    var glow: Color {
        switch self {
        case .neon: return (accentColor ?? .pink).opacity(0.65)
        case .sport: return (accentColor ?? .cyan).opacity(0.30)
        default: return .clear
        }
    }

    /// What a row of a list or a form is painted with.
    var rowFill: AnyShapeStyle {
        func down(_ a: Color, _ b: Color) -> AnyShapeStyle {
            AnyShapeStyle(LinearGradient(colors: [a, b], startPoint: .top, endPoint: .bottom))
        }
        func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
        switch self {
        case .classic, .auto: return AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground))
        case .light: return AnyShapeStyle(Color.white)
        case .desert: return AnyShapeStyle(rgb(1.0, 0.97, 0.91))
        case .calm: return AnyShapeStyle(Color.white.opacity(0.07))
        case .sport: return down(rgb(0.07, 0.13, 0.22), rgb(0.03, 0.06, 0.12))
        case .gold: return down(rgb(0.17, 0.13, 0.08), rgb(0.10, 0.08, 0.05))
        case .silver: return down(rgb(0.29, 0.32, 0.37), rgb(0.19, 0.21, 0.25))
        case .carbon: return down(rgb(0.15, 0.16, 0.17), rgb(0.10, 0.11, 0.12))
        case .cluster: return down(rgb(0.13, 0.14, 0.17), rgb(0.04, 0.05, 0.07))
        case .uconnect: return down(rgb(0.20, 0.22, 0.26), rgb(0.08, 0.09, 0.11))
        case .neon: return AnyShapeStyle(rgb(0.09, 0.02, 0.15).opacity(0.85))
        case .map: return AnyShapeStyle(rgb(0.11, 0.16, 0.26))
        case .glass, .violet: return AnyShapeStyle(Color.white.opacity(0.13))
        case .ocean: return AnyShapeStyle(rgb(0.45, 0.80, 0.95).opacity(0.14))
        case .sunset: return AnyShapeStyle(rgb(1.0, 0.62, 0.45).opacity(0.15))
        case .forest: return AnyShapeStyle(rgb(0.50, 0.90, 0.65).opacity(0.10))
        }
    }

    /// The mark on the side of a row.
    var rowMark: Color {
        switch self {
        case .carbon, .uconnect, .cluster, .neon, .sport, .gold: return accentColor ?? .clear
        default: return .clear
        }
    }
}

/// The background of one list row. It reads the theme itself, so it changes as
/// soon as the picker does.
struct JourneyRowBackground: View {
    @AppStorage(HomeTheme.key) private var name = HomeTheme.classic.rawValue

    var body: some View {
        let theme = (HomeTheme(rawValue: name) ?? .classic).resolved
        ZStack(alignment: .leading) {
            Rectangle().fill(theme.rowFill)
            Rectangle().fill(theme.rowMark).frame(width: 3)
        }
        .overlay(alignment: .bottom) {
            if theme == .gold || theme == .silver || theme == .neon {
                Rectangle().fill((theme.accentColor ?? .clear).opacity(0.45)).frame(height: 1)
            }
        }
    }
}

struct ThemedHomeBackground: View {
    let theme: HomeTheme

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
    private func down(_ colors: [Color]) -> LinearGradient {
        LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        ZStack {
            base
            pattern.allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder private var base: some View {
        switch theme {
        case .light: Self.rgb(0.93, 0.95, 0.97)
        case .desert: down([Self.rgb(0.98, 0.93, 0.82), Self.rgb(0.93, 0.83, 0.66)])
        case .sport:
            RadialGradient(colors: [Self.rgb(0.07, 0.14, 0.25), Self.rgb(0.01, 0.02, 0.05)], center: .center, startRadius: 20, endRadius: 520)
        case .gold: down([Self.rgb(0.09, 0.075, 0.06), Self.rgb(0.04, 0.03, 0.025)])
        case .carbon: Self.rgb(0.075, 0.078, 0.086)
        case .glass:
            ZStack {
                Self.rgb(0.12, 0.11, 0.29)
                RadialGradient(colors: [.purple, .clear], center: .topLeading, startRadius: 0, endRadius: 420)
                RadialGradient(colors: [.cyan.opacity(0.8), .clear], center: .trailing, startRadius: 0, endRadius: 360)
                RadialGradient(colors: [.pink.opacity(0.8), .clear], center: .bottomLeading, startRadius: 0, endRadius: 420)
            }
        case .violet: down([Self.rgb(0.28, 0.10, 0.48), Self.rgb(0.07, 0.03, 0.18)])
        case .map: Self.rgb(0.06, 0.09, 0.15)
        case .silver: down([Self.rgb(0.17, 0.19, 0.22), Self.rgb(0.05, 0.06, 0.07)])
        case .ocean: down([Self.rgb(0.0, 0.30, 0.45), Self.rgb(0.01, 0.07, 0.16)])
        case .sunset: down([Self.rgb(0.62, 0.25, 0.12), Self.rgb(0.36, 0.08, 0.27), Self.rgb(0.09, 0.04, 0.16)])
        case .forest: down([Self.rgb(0.04, 0.24, 0.17), Self.rgb(0.01, 0.07, 0.05)])
        case .cluster:
            RadialGradient(colors: [Self.rgb(0.09, 0.10, 0.13), .black], center: .top, startRadius: 10, endRadius: 600)
        case .uconnect: down([Self.rgb(0.10, 0.11, 0.14), Self.rgb(0.02, 0.02, 0.03)])
        case .neon: down([Self.rgb(0.05, 0.0, 0.10), Self.rgb(0.12, 0.0, 0.18)])
        default: down([.black, Self.rgb(0.08, 0.09, 0.11)])
        }
    }

    /// The drawing over the colour that tells one theme from another.
    private var pattern: some View {
        Canvas { g, size in
            let context = g
            let w = size.width, h = size.height
            func line(_ from: CGPoint, _ to: CGPoint, _ color: Color, _ width: CGFloat = 1) {
                var p = Path(); p.move(to: from); p.addLine(to: to)
                context.stroke(p, with: .color(color), lineWidth: width)
            }
            func ring(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color, _ width: CGFloat = 1) {
                context.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(color), lineWidth: width)
            }
            func hill(_ top: CGFloat, _ lift: CGFloat, _ color: Color) {
                var p = Path()
                p.move(to: CGPoint(x: 0, y: top))
                p.addCurve(to: CGPoint(x: w, y: top), control1: CGPoint(x: w * 0.3, y: top - lift), control2: CGPoint(x: w * 0.7, y: top + lift))
                p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.closeSubpath()
                context.fill(p, with: .color(color))
            }
            switch theme {
            case .carbon:
                // Woven squares, and a red line at the top.
                var y: CGFloat = 0, row = 0
                while y < h {
                    var x: CGFloat = row % 2 == 0 ? 0 : 7
                    while x < w {
                        context.fill(Path(CGRect(x: x, y: y, width: 7, height: 7)), with: .color(.white.opacity(0.035)))
                        x += 14
                    }
                    y += 7; row += 1
                }
                context.fill(Path(CGRect(x: 0, y: 0, width: w, height: 6)), with: .color(.red))
            case .sport, .map:
                var x: CGFloat = 0
                while x < w { line(CGPoint(x: x, y: 0), CGPoint(x: x, y: h), .cyan.opacity(0.06)); x += 34 }
                var y: CGFloat = 0
                while y < h { line(CGPoint(x: 0, y: y), CGPoint(x: w, y: y), .cyan.opacity(0.06)); y += 34 }
            case .gold, .silver:
                let c = (theme.accentColor ?? .yellow).opacity(0.35)
                context.stroke(Path(CGRect(x: 7, y: 7, width: w - 14, height: h - 14)), with: .color(c), lineWidth: 1)
                context.stroke(Path(CGRect(x: 12, y: 12, width: w - 24, height: h - 24)), with: .color(c.opacity(0.4)), lineWidth: 1)
            case .cluster:
                // Two large dial faces behind the page.
                for centre in [CGPoint(x: 0, y: h * 0.28), CGPoint(x: w, y: h * 0.72)] {
                    ring(centre.x, centre.y, w * 0.55, .white.opacity(0.07), 2)
                    for i in 0..<60 {
                        let a = Double(i) * .pi / 30
                        let long: CGFloat = i % 5 == 0 ? 16 : 7
                        line(CGPoint(x: centre.x + cos(a) * (w * 0.52), y: centre.y + sin(a) * (w * 0.52)),
                             CGPoint(x: centre.x + cos(a) * (w * 0.52 - long), y: centre.y + sin(a) * (w * 0.52 - long)),
                             .white.opacity(i % 5 == 0 ? 0.16 : 0.08), 2)
                    }
                }
            case .uconnect:
                context.fill(Path(CGRect(x: 0, y: h - 3, width: w, height: 3)), with: .color(.red.opacity(0.8)))
                var y: CGFloat = 0
                while y < h { line(CGPoint(x: 0, y: y), CGPoint(x: w, y: y), .white.opacity(0.018)); y += 4 }
            case .neon:
                // A floor of light running to the horizon.
                let horizon = h * 0.62
                for i in -8...8 {
                    line(CGPoint(x: w / 2 + CGFloat(i) * 16, y: horizon), CGPoint(x: w / 2 + CGFloat(i) * 110, y: h), .pink.opacity(0.28))
                }
                var gap: CGFloat = 6, y = horizon
                while y < h { line(CGPoint(x: 0, y: y), CGPoint(x: w, y: y), .cyan.opacity(0.25)); y += gap; gap *= 1.35 }
            case .desert:
                hill(h * 0.78, 60, Self.rgb(0.86, 0.70, 0.45).opacity(0.55))
                hill(h * 0.87, -50, Self.rgb(0.75, 0.56, 0.32).opacity(0.55))
            case .ocean:
                for i in 0..<4 { hill(h * (0.66 + 0.09 * CGFloat(i)), i % 2 == 0 ? 36 : -36, .cyan.opacity(0.07)) }
            case .forest:
                var x: CGFloat = 0, i = 0
                while x < w + 40 {
                    let tall: CGFloat = i % 3 == 0 ? 120 : 80
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: h - tall)); p.addLine(to: CGPoint(x: x + 26, y: h)); p.addLine(to: CGPoint(x: x - 26, y: h)); p.closeSubpath()
                    context.fill(p, with: .color(.black.opacity(0.35)))
                    x += 30; i += 1
                }
            case .sunset:
                let r = w * 0.32
                context.fill(Path(ellipseIn: CGRect(x: w / 2 - r, y: h * 0.14 - r, width: r * 2, height: r * 2)),
                             with: .color(.orange.opacity(0.22)))
                hill(h * 0.84, 40, .black.opacity(0.28))
            case .violet:
                for i in 0..<60 {
                    let x = CGFloat((i * 73) % 101) / 101 * w, y = CGFloat((i * 37) % 97) / 97 * h
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2, height: 2)), with: .color(.white.opacity(0.35)))
                }
            case .calm:
                ring(w / 2, -w * 0.55, w, .white.opacity(0.06), 1)
                ring(w / 2, -w * 0.55, w * 1.12, .white.opacity(0.04), 1)
            case .light:
                context.fill(Path(ellipseIn: CGRect(x: w * 0.45, y: -w * 0.45, width: w, height: w)), with: .color(.blue.opacity(0.07)))
            default:
                break
            }
        }
    }
}
