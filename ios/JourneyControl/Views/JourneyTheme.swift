import SwiftUI
import UIKit

enum JourneyTheme {
    static let ink = Color(uiColor: .label)
    // 2.4.249: these follow the theme picked in Settings; classic is as before.
    static var surface: Color { HomeTheme.current.surfaceColor ?? Color(uiColor: .systemBackground) }
    static var accent: Color { HomeTheme.current.accentColor ?? classicAccent }
    /// Where the app used plain cyan.
    static var highlight: Color { HomeTheme.current.accentColor ?? .cyan }
    /// An icon's own colour in the classic look, the theme's colour in the others.
    static func icon(_ own: Color) -> Color { HomeTheme.current.accentColor ?? own }
    static var card: Color { HomeTheme.current.cardColor ?? ink.opacity(0.06) }

    private static let classicAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .light
            ? UIColor(red: 0, green: 0.36, blue: 0.48, alpha: 1)
            : UIColor.systemCyan
    })
}

/// Uses Apple's native Liquid Glass on SDKs that provide it, and falls back
/// to system material when building with an older Xcode/SwiftUI SDK.
extension View {
    @ViewBuilder
    func journeyLiquidGlass<S: Shape>(in shape: S) -> some View {
if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
        }
    }
}

/// The moving "drop of water" under the selected tab, modelled on the
/// iOS 26 system tab bar (WhatsApp, Phone, …):
///  - at rest it is a soft glass pill inside the bar under the selected tab;
///  - while dragged it turns into a clear magnifying lens that is larger
///    than the bar, sticking out above and below it.
/// Native Liquid Glass on iOS 26; frosted material on iOS 18. When Home is
/// selected the centre circle is the indicator, so nothing is drawn unless
/// the user is dragging.
struct LiquidTabDroplet: View {
    var highlighted: Bool
    var dragging: Bool = false

    var body: some View {
        if highlighted {
            lens
                .transition(.opacity.combined(with: .scale(scale: 0.85)))
        }
    }

    @ViewBuilder
    private var lens: some View {
        if #available(iOS 26.0, *) {
            if dragging {
                Capsule()
                    .fill(Color.clear)
                    .glassEffect(.clear.interactive(), in: Capsule())
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
            } else {
                Capsule()
                    .fill(Color.clear)
                    .glassEffect(.regular.tint(Color.white.opacity(0.10)).interactive(), in: Capsule())
            }
        } else {
            Capsule()
                .fill(dragging ? AnyShapeStyle(.thinMaterial) : AnyShapeStyle(.ultraThinMaterial))
                .overlay(Capsule().fill(Color.white.opacity(dragging ? 0.06 : 0.10)))
                .overlay(
                    Capsule().stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.70), Color.white.opacity(0.10)],
                            startPoint: .top, endPoint: .bottom
                        ),
                        lineWidth: dragging ? 1.4 : 1
                    )
                )
                .shadow(color: .black.opacity(dragging ? 0.30 : 0.15), radius: dragging ? 10 : 6, y: 3)
        }
    }
}

extension View {
    /// The tab bar's glass. On iOS 26 this is the system Liquid Glass with no
    /// extra stroke or dark shadow, so it looks like Apple's own tab bars
    /// (clear, refracting what is behind it, reacting to touch). On iOS 18 it
    /// falls back to frosted material with a light edge and soft shadow.
    @ViewBuilder
    func journeyTabBarGlass() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        }
    }

    /// The raised home button: a glass bubble, tinted cyan when selected.
    @ViewBuilder
    func journeyHomeBubble(selected: Bool) -> some View {
        if #available(iOS 26.0, *) {
            self
                .glassEffect(
                    .regular.tint(JourneyTheme.highlight.opacity(selected ? 0.80 : 0.22)).interactive(),
                    in: Circle()
                )
                .shadow(color: JourneyTheme.highlight.opacity(selected ? 0.40 : 0.0), radius: 12, y: 2)
        } else {
            self
                .background(selected ? JourneyTheme.highlight.opacity(0.92) : JourneyTheme.highlight.opacity(0.14), in: Circle())
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(selected ? 0.55 : 0.25), lineWidth: 1))
                .shadow(color: JourneyTheme.highlight.opacity(selected ? 0.45 : 0.0), radius: 10, y: 2)
        }
    }
}

/// Round connection gauge for the header, after the "iPhone Duo" status-bar
/// idea: an open ring, four dots in its bottom gap and a label in the middle.
///  - ring: Bluetooth strength between the iPhone and the ESP (0–4);
///  - dots: the ESP mobile-network signal (0–4 bars);
///  - centre: network type (4G / 3G / 2G / —).
struct JourneyDuoGauge: View {
    var bluetoothLevel: Int
    var cellularBars: Int
    var networkType: String
    var networkActive: Bool

    // The ring runs clockwise from 135° (bottom-left) over the top to 405°
    // (bottom-right); 0° is 3 o'clock. The bottom gap holds the dots.
    private let ringStart = 135.0
    private let ringEnd = 405.0

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let radius = side / 2 - 8
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let level = Double(min(max(bluetoothLevel, 0), 4)) / 4
            let filledEnd = ringStart + (ringEnd - ringStart) * level

            ZStack {
                arc(ringStart, ringEnd, radius, center)
                    .stroke(JourneyTheme.ink.opacity(0.18), style: stroke)
                if level > 0 {
                    arc(ringStart, filledEnd, radius, center)
                        .stroke(JourneyTheme.highlight, style: stroke)
                }

                Text(networkType)
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(networkActive ? JourneyTheme.ink : JourneyTheme.ink.opacity(0.45))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: radius * 1.4)
                    .position(center)

                ForEach(0..<4, id: \.self) { index in
                    let angle = (62.0 + Double(index) * 18.67) * .pi / 180
                    Circle()
                        .fill(index < cellularBars ? (networkActive ? Color.green : JourneyTheme.ink) : JourneyTheme.ink.opacity(0.22))
                        .frame(width: 4.5, height: 4.5)
                        .position(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .animation(.easeInOut(duration: 0.35), value: bluetoothLevel)
        .animation(.easeInOut(duration: 0.3), value: cellularBars)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bluetooth \(bluetoothLevel) of 4, \(networkType) signal \(cellularBars) of 4")
    }

    private var stroke: StrokeStyle { StrokeStyle(lineWidth: 3.2, lineCap: .round) }

    private func arc(_ from: Double, _ to: Double, _ radius: CGFloat, _ center: CGPoint) -> Path {
        Path { path in
            path.addArc(center: center, radius: radius,
                        startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        }
    }
}

/// v2.4.112: battery twin of `JourneyDuoGauge` for the other header corner.
///  - ring: car battery level from its voltage (11.8 V empty … 12.7 V full,
///    full while the alternator charges); one colour, like the network gauge;
///  - dots: ESP battery (0–4, a quarter each);
///  - centre: car voltage in whole volts (12V, 13V, …) or a dash.
struct JourneyBatteryGauge: View {
    var carVoltage: Double
    var espPercent: Double?
    var espCharging: Bool

    private let ringStart = 135.0
    private let ringEnd = 405.0

    private var hasVoltage: Bool { carVoltage >= 6 && carVoltage <= 18 }
    private var carLevel: Double {
        guard hasVoltage else { return 0 }
        if carVoltage >= 13.2 { return 1 }
        return min(max((carVoltage - 11.8) / 0.9, 0.04), 1)
    }
    private var espDots: Int {
        guard let p = espPercent else { return 0 }
        return p <= 0 ? 0 : min(4, Int((p + 24.9) / 25))
    }
    private var label: String { hasVoltage ? "\(Int(carVoltage))V" : "—" }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let radius = side / 2 - 8
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let filledEnd = ringStart + (ringEnd - ringStart) * carLevel

            ZStack {
                arc(ringStart, ringEnd, radius, center)
                    .stroke(JourneyTheme.ink.opacity(0.18), style: stroke)
                if carLevel > 0 {
                    arc(ringStart, filledEnd, radius, center)
                        .stroke(JourneyTheme.highlight, style: stroke)
                }

                Text(label)
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(hasVoltage ? JourneyTheme.ink : JourneyTheme.ink.opacity(0.45))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: radius * 1.4)
                    .position(center)

                ForEach(0..<4, id: \.self) { index in
                    let angle = (62.0 + Double(index) * 18.67) * .pi / 180
                    Circle()
                        .fill(index < espDots ? Color.green : JourneyTheme.ink.opacity(0.22))
                        .frame(width: 4.5, height: 4.5)
                        .position(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
                }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .animation(.easeInOut(duration: 0.35), value: carLevel)
        .animation(.easeInOut(duration: 0.3), value: espDots)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Car battery \(label), board battery \(Int(espPercent ?? 0)) percent")
    }

    private var stroke: StrokeStyle { StrokeStyle(lineWidth: 3.2, lineCap: .round) }

    private func arc(_ from: Double, _ to: Double, _ radius: CGFloat, _ center: CGPoint) -> Path {
        Path { path in
            path.addArc(center: center, radius: radius,
                        startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        }
    }
}
