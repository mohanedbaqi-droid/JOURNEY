import SwiftUI
import UIKit
import MapKit

/// 2.4.247: looks for the home page, picked in Settings. "classic" is the page
/// as it was; the others only change how the car, its readings and the
/// commands are drawn — the commands themselves are the same.
enum HomeTheme: String, CaseIterable, Identifiable {
    case classic, calm, light, sport, gold, carbon, glass, map, silver, ocean, sunset, forest, cluster, uconnect, neon, desert, violet, auto

    static let key = "journey.settings.homeTheme"
    var id: String { rawValue }

    /// What is really drawn: "auto" is light from 6 to 18 and calm otherwise.
    var resolved: HomeTheme {
        guard self == .auto else { return self }
        let hour = Calendar.current.component(.hour, from: Date())
        return (6..<18).contains(hour) ? .light : .calm
    }

    var title: String {
        switch self {
        case .classic: return JL("الأصلي", "Classic")
        case .calm: return JL("هادئ وفخم", "Calm")
        case .light: return JL("فاتح ونظيف", "Light")
        case .sport: return JL("عدادات رياضي", "Sport gauges")
        case .gold: return JL("ذهبي ملكي", "Royal gold")
        case .carbon: return JL("كاربون أحمر", "Red carbon")
        case .glass: return JL("زجاج ملوّن", "Colour glass")
        case .map: return JL("الخريطة", "Map")
        case .silver: return JL("فضي", "Silver")
        case .ocean: return JL("أزرق البحر", "Ocean")
        case .sunset: return JL("غروب", "Sunset")
        case .forest: return JL("أخضر غامق", "Forest")
        case .cluster: return JL("عدادات الجورني", "Journey instrument cluster")
        case .uconnect: return JL("شاشة الجورني", "Journey centre screen")
        case .neon: return JL("نيون", "Neon")
        case .desert: return JL("صحراوي", "Desert")
        case .violet: return JL("بنفسجي ليلي", "Violet night")
        case .auto: return JL("تلقائي (فاتح نهاراً وغامق ليلاً)", "Automatic (light by day)")
        }
    }

    /// A themed look fixes light or dark; classic follows the appearance setting.
    var scheme: ColorScheme? {
        switch self {
        case .classic, .auto: return nil
        case .light, .desert: return .light
        case .cluster, .uconnect, .neon, .violet, .calm, .sport, .gold, .carbon, .glass, .map, .silver, .ocean, .sunset, .forest: return .dark
        }
    }
}

extension HomeTheme {
    static var current: HomeTheme { (HomeTheme(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .classic).resolved }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    var accentColor: Color? {
        switch self {
        case .classic, .auto: return nil
        case .calm: return Self.rgb(0.55, 0.72, 0.95)
        case .light: return Self.rgb(0.15, 0.39, 0.92)
        case .sport, .map: return Self.rgb(0.13, 0.80, 0.93)
        case .gold: return Self.rgb(0.85, 0.68, 0.30)
        case .carbon: return Self.rgb(0.93, 0.20, 0.24)
        case .glass: return Self.rgb(0.50, 0.70, 1.0)
        case .silver: return Self.rgb(0.62, 0.70, 0.82)
        case .ocean: return Self.rgb(0.20, 0.70, 0.90)
        case .sunset: return Self.rgb(0.98, 0.52, 0.28)
        case .forest: return Self.rgb(0.22, 0.72, 0.46)
        case .cluster: return Self.rgb(0.95, 0.22, 0.18)
        case .uconnect: return Self.rgb(0.87, 0.12, 0.16)
        case .neon: return Self.rgb(1.0, 0.18, 0.75)
        case .desert: return Self.rgb(0.68, 0.38, 0.12)
        case .violet: return Self.rgb(0.70, 0.52, 1.0)
        }
    }

    /// The bar at the top of every page.
    var surfaceColor: Color? {
        switch self {
        case .classic, .auto: return nil
        case .calm: return .black
        case .light: return Self.rgb(0.93, 0.95, 0.97)
        case .sport: return Self.rgb(0.04, 0.08, 0.15)
        case .gold: return Self.rgb(0.09, 0.075, 0.06)
        case .carbon: return Self.rgb(0.075, 0.078, 0.086)
        case .glass: return Self.rgb(0.22, 0.14, 0.45)
        case .map: return Self.rgb(0.06, 0.09, 0.15)
        case .silver: return Self.rgb(0.17, 0.19, 0.22)
        case .ocean: return Self.rgb(0.0, 0.30, 0.45)
        case .sunset: return Self.rgb(0.62, 0.25, 0.12)
        case .forest: return Self.rgb(0.04, 0.24, 0.17)
        case .cluster: return .black
        case .uconnect: return Self.rgb(0.10, 0.11, 0.14)
        case .neon: return Self.rgb(0.05, 0.0, 0.10)
        case .desert: return Self.rgb(0.98, 0.93, 0.82)
        case .violet: return Self.rgb(0.24, 0.09, 0.42)
        }
    }

    var cardColor: Color? {
        switch self {
        case .classic, .auto: return nil
        case .light: return .white
        case .desert: return Self.rgb(1.0, 0.97, 0.91)
        case .violet: return .white.opacity(0.12)
        case .gold: return Self.rgb(0.91, 0.78, 0.47).opacity(0.09)
        case .glass, .ocean, .sunset, .forest: return .white.opacity(0.12)
        default: return .white.opacity(0.07)
        }
    }
}

/// Lets the theme's background show behind a list or form.
private struct JourneyThemedList: ViewModifier {
    @AppStorage(HomeTheme.key) private var name = HomeTheme.classic.rawValue

    func body(content: Content) -> some View {
        let theme = (HomeTheme(rawValue: name) ?? .classic).resolved
        content
            .scrollContentBackground(theme == .classic ? .automatic : .hidden)
            .background { if theme != .classic { ThemedHomeBackground(theme: theme) } }
            .tint(JourneyTheme.accent)
            .fontDesign(theme == .classic ? nil : theme.fontDesign)
    }
}

extension View {
    func journeyThemedList() -> some View { modifier(JourneyThemedList()) }
}

/// What the buttons do; the home page owns the logic.
struct HomeActions {
    var lock: () -> Void
    var unlock: () -> Void
    var start: () -> Void
    var alarm: () -> Void
    var remotePower: () -> Void
    var faults: () -> Void
    var map: () -> Void
    /// True while the board has confirmed that button.
    var isActive: (String) -> Bool
}

private struct HomeCommand: Identifiable {
    let key: String
    let icon: String
    let title: String
    let action: () -> Void
    var id: String { key }
}

struct ThemedHomeView<Car: View>: View {
    let theme: HomeTheme
    let state: VehicleState
    let deviceID: String
    let actions: HomeActions
    let car: Car
    @ObservedObject private var care = CarCareStore.shared

    private var fuel: Int? { care.fuelShown(state)?.percent }
    private var rangeKm: Int? {
        guard let fuel, !deviceID.isEmpty else { return nil }
        return Int(care.rangeKm(deviceID, liters: Double(fuel) / 100 * care.tankLiters).rounded())
    }
    private var fuelText: String { fuel.map { "\($0)%" } ?? "—" }
    private var rangeText: String { rangeKm.map { String(format: JL("%d كم", "%d km"), $0) } ?? "—" }
    private var volts: Double? { CarPresence.volts(state) }
    private var voltsText: String { volts.map { String(format: "%.1f V", $0) } ?? "—" }
    /// Nil until the car has been scanned once.
    private var faults: Int? {
        let codes = Set(state.diagnosticCodes + state.pendingCodes + state.permanentCodes)
        return state.obdDtcAgeSec < 0 && codes.isEmpty ? nil : codes.count
    }
    private var faultsText: String {
        guard let faults else { return "—" }
        return faults == 0 ? JL("ماكو", "None") : "\(faults)"
    }
    private var summary: String {
        var parts = [state.online ? JL("متصلة", "Online") : JL("غير متصلة", "Offline")]
        if state.canLockValid { parts.append(state.canLocked ? JL("مقفلة", "Locked") : JL("مفتوحة", "Unlocked")) }
        parts.append(state.engineStateText)
        return parts.joined(separator: " · ")
    }
    private var powerText: String {
        !state.online ? JL("غير متاح", "Unavailable") : (state.remotePowered ? JL("مشتغلة", "On") : JL("طافية", "Off"))
    }
    private var gpsText: String { state.gpsValid ? JL("على الخريطة", "On the map") : JL("ماكو GPS", "No GPS") }

    var body: some View {
        switch theme {
        case .light, .desert: lightLook
        case .sport, .neon: sportLook
        case .cluster: clusterLook
        case .uconnect: uconnectLook
        case .gold, .silver: goldLook
        case .carbon: carbonLook
        case .glass, .ocean, .sunset, .forest, .violet: glassLook
        case .map: mapLook
        default: calmLook
        }
    }

    private func press(_ action: @escaping () -> Void) -> () -> Void {
        {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            action()
        }
    }

    // MARK: shared by the looks below

    /// The metal of the gold look; the silver theme is the same page in silver.
    private var goldColor: Color {
        theme == .silver ? Color(red: 0.83, green: 0.86, blue: 0.90) : Color(red: 0.91, green: 0.78, blue: 0.47)
    }

    private func statRow(_ color: Color) -> some View {
        HStack {
            stat(fuelText, JL("البانزين", "Fuel"), color)
            stat(rangeText, JL("يكفي", "Range"), color)
            stat(voltsText, JL("البطارية", "Battery"), color)
            Button(action: actions.faults) {
                stat(faultsText, JL("الأعطال", "Faults"), (faults ?? 0) > 0 ? .orange : color)
            }
            .buttonStyle(.plain)
        }
    }

    private func stat(_ value: String, _ title: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.bold()).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    private var commands: [HomeCommand] {
        [HomeCommand(key: "lock", icon: "lock.fill", title: JL("قفل", "Lock"), action: actions.lock),
         HomeCommand(key: "unlock", icon: "lock.open.fill", title: JL("فتح", "Unlock"), action: actions.unlock),
         HomeCommand(key: "start", icon: "power", title: JL("تشغيل", "Start"), action: actions.start),
         HomeCommand(key: "alarm", icon: "bell.fill", title: JL("إنذار", "Alarm"), action: actions.alarm)]
    }

    private var extraRows: some View {
        VStack(spacing: 0) {
            calmRow("key.fill", JL("طاقة الريموت", "Remote power"), powerText, actions.remotePower)
            Divider()
            calmRow("mappin.and.ellipse", JL("موقع السيارة", "Car location"), gpsText, actions.map)
        }
    }

    // MARK: gold

    private var goldLook: some View {
        VStack(spacing: 18) {
            Text(summary).font(.footnote).foregroundStyle(.secondary)
            LinearGradient(colors: [.clear, goldColor, .clear], startPoint: .leading, endPoint: .trailing)
                .frame(height: 1).padding(.horizontal, 50)
            car.padding(.horizontal, -14)
            statRow(goldColor)
            HStack {
                ForEach(commands) { c in
                    Button(action: press(c.action)) {
                        VStack(spacing: 4) {
                            Image(systemName: c.icon).font(.title3)
                            Text(c.title).font(.caption2)
                        }
                        .foregroundStyle(actions.isActive(c.key) ? Color.black : goldColor)
                        .frame(width: 70, height: 70)
                        .background(actions.isActive(c.key) ? goldColor : Color.clear, in: Circle())
                        .overlay(Circle().stroke(goldColor, lineWidth: 1.5))
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                }
            }
            extraRows
        }
    }

    // MARK: red carbon

    private var carbonLook: some View {
        VStack(spacing: 16) {
            Text(summary).font(.footnote).foregroundStyle(.secondary)
            car.padding(.horizontal, -14)
            statRow(.white)
            Button(action: press(actions.start)) {
                VStack(spacing: 4) {
                    Image(systemName: "power").font(.system(size: 40, weight: .bold))
                    Text(JL("تشغيل", "Start")).font(.headline)
                }
                .foregroundStyle(.white)
                .frame(width: 124, height: 124)
                .background(RadialGradient(colors: [.red, Color(red: 0.5, green: 0.04, blue: 0.08)],
                                           center: .center, startRadius: 4, endRadius: 70), in: Circle())
                .overlay(Circle().stroke(actions.isActive("start") ? Color.green : Color.white.opacity(0.15), lineWidth: 5))
                .shadow(color: .red.opacity(0.6), radius: 14)
            }
            .buttonStyle(.plain)
            HStack(spacing: 8) {
                ForEach(commands.filter { $0.key != "start" }) { c in
                    Button(action: press(c.action)) {
                        VStack(spacing: 6) {
                            Image(systemName: c.icon).font(.title3)
                            Text(c.title).font(.caption.bold())
                        }
                        .foregroundStyle(actions.isActive(c.key) ? Color.green : Color.white)
                        .frame(maxWidth: .infinity, minHeight: 68)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(alignment: .bottom) { Color.red.frame(height: 3).padding(.horizontal, 8) }
                    }
                    .buttonStyle(.plain)
                }
            }
            extraRows
        }
    }

    // MARK: colour glass

    private func glassPanel<V: View>(_ content: V) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(Color.white.opacity(0.27)))
    }

    private var commandTiles: some View {
        HStack(spacing: 6) {
            ForEach(commands) { c in
                Button(action: press(c.action)) {
                    VStack(spacing: 6) {
                        Image(systemName: c.icon).font(.title2)
                        Text(c.title).font(.caption)
                    }
                    .foregroundStyle(actions.isActive(c.key) ? Color.green : Color.white)
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var glassLook: some View {
        VStack(spacing: 12) {
            Text(summary).font(.footnote).foregroundStyle(.white.opacity(0.75))
            glassPanel(car)
            glassPanel(statRow(.white))
            glassPanel(commandTiles)
            glassPanel(extraRows)
        }
    }

    // MARK: map

    private var mapLook: some View {
        VStack(spacing: 12) {
            Text(summary).font(.footnote).foregroundStyle(.secondary)
            Button(action: actions.map) {
                Group {
                    if state.gpsValid && (state.latitude != 0 || state.longitude != 0) {
                        let spot = CLLocationCoordinate2D(latitude: state.latitude, longitude: state.longitude)
                        Map(initialPosition: .region(MKCoordinateRegion(center: spot, latitudinalMeters: 500, longitudinalMeters: 500))) {
                            Marker(JL("سيارتك", "Your car"), systemImage: "car.fill", coordinate: spot)
                        }
                        // A new position redraws the map around it.
                        .id("\(Int(state.latitude * 5000)),\(Int(state.longitude * 5000))")
                        .allowsHitTesting(false)
                    } else {
                        Label(JL("بانتظار موقع السيارة", "Waiting for the car's location"), systemImage: "location.slash")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.white.opacity(0.06))
                    }
                }
                .frame(height: 250)
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .contentShape(RoundedRectangle(cornerRadius: 24))
            }
            .buttonStyle(.plain)
            VStack(spacing: 12) {
                car
                statRow(.white)
                commandTiles
                calmRow("key.fill", JL("طاقة الريموت", "Remote power"), powerText, actions.remotePower)
            }
            .padding(14)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 28))
        }
    }

    // MARK: calm

    private var calmLook: some View {
        VStack(spacing: 18) {
            Text(summary).font(.footnote).foregroundStyle(.secondary)
            car.padding(.horizontal, -14)
            VStack(spacing: 6) {
                Text(rangeText).font(.system(size: 46, weight: .thin))
                ProgressView(value: Double(fuel ?? 0), total: 100).tint(.white)
                Text(JL("البانزين", "Fuel") + " \(fuelText) · \(voltsText)").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 28)
            HStack {
                calmButton("lock.fill", JL("قفل", "Lock"), key: "lock", actions.lock)
                calmButton("lock.open.fill", JL("فتح", "Unlock"), key: "unlock", actions.unlock)
                calmButton("power", JL("تشغيل", "Start"), key: "start", actions.start)
                calmButton("bell.fill", JL("إنذار", "Alarm"), key: "alarm", actions.alarm)
            }
            .padding(.vertical, 16)
            .background(Color.white.opacity(0.10), in: Capsule())
            VStack(spacing: 0) {
                calmRow("key.fill", JL("طاقة الريموت", "Remote power"), powerText, actions.remotePower)
                Divider()
                calmRow("mappin.and.ellipse", JL("موقع السيارة", "Car location"), gpsText, actions.map)
                Divider()
                calmRow("stethoscope", JL("الأعطال", "Faults"), faultsText, actions.faults)
            }
        }
    }

    private func calmButton(_ icon: String, _ title: String, key: String, _ action: @escaping () -> Void) -> some View {
        Button(action: press(action)) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(actions.isActive(key) ? Color.green : Color.white)
                .frame(maxWidth: .infinity, minHeight: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func calmRow(_ icon: String, _ title: String, _ value: String, _ action: @escaping () -> Void) -> some View {
        Button(action: press(action)) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 24)
                Text(title)
                Spacer()
                Text(value).foregroundStyle(.secondary)
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: light

    private var paper: Color { theme.cardColor ?? .white }

    private var lightLook: some View {
        VStack(spacing: 12) {
            Text(summary).font(.footnote).foregroundStyle(.secondary)
            car.padding(.vertical, 12).background(paper, in: RoundedRectangle(cornerRadius: 28))
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                lightTile(JL("البانزين", "Fuel"), fuelText)
                lightTile(JL("يكفي", "Range"), rangeText)
                lightTile(JL("البطارية", "Battery"), voltsText)
                Button(action: actions.faults) {
                    lightTile(JL("الأعطال", "Faults"), faultsText, warn: (faults ?? 0) > 0)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                lightButton("lock.fill", JL("قفل", "Lock"), key: "lock", actions.lock)
                lightButton("lock.open.fill", JL("فتح", "Unlock"), key: "unlock", actions.unlock)
                lightButton("power", JL("تشغيل", "Start"), key: "start", actions.start)
                lightButton("bell.fill", JL("إنذار", "Alarm"), key: "alarm", actions.alarm)
            }
            lightRow("key.fill", JL("طاقة الريموت", "Remote power"), powerText, actions.remotePower)
            lightRow("mappin.and.ellipse", JL("موقع السيارة", "Car location"), gpsText, actions.map)
        }
    }

    private func lightTile(_ title: String, _ value: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold()).foregroundStyle(warn ? Color.orange : Color.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(paper, in: RoundedRectangle(cornerRadius: 18))
    }

    private func lightButton(_ icon: String, _ title: String, key: String, _ action: @escaping () -> Void) -> some View {
        let on = actions.isActive(key)
        return Button(action: press(action)) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title3)
                Text(title).font(.caption.bold())
            }
            .foregroundStyle(on ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 70)
            .background(on ? Color.blue : paper, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    private func lightRow(_ icon: String, _ title: String, _ value: String, _ action: @escaping () -> Void) -> some View {
        Button(action: press(action)) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 24)
                Text(title)
                Spacer()
                Text(value).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(paper, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    // MARK: Journey instrument cluster

    private var clusterLook: some View {
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    dial(value: state.rpmValid ? Double(state.rpm) / 1000 : 0, top: 8, step: 1,
                         text: state.rpmValid ? "\(state.rpm)" : "—", unit: "RPM ×1000")
                    dial(value: state.speedValid ? Double(state.speedKph) : 0, top: 220, step: 20,
                         text: state.speedValid ? "\(state.speedKph)" : "—", unit: "km/h")
                }
                HStack(spacing: 22) {
                    telltale("engine.combustion.fill", (faults ?? 0) > 0, .orange)
                    telltale("car.side.front.open.fill", state.doorsValid && state.simulatedDoorsOpen, .red)
                    telltale(state.canLockValid && !state.canLocked ? "lock.open.fill" : "lock.fill", state.canLockValid, state.canLocked ? .green : .orange)
                    telltale("headlight.low.beam.fill", state.lightsValid && state.headlightsOn, .green)
                    telltale("fuelpump.fill", (fuel ?? 100) <= 15, .orange)
                    telltale("minus.plus.batteryblock.fill", (volts ?? 12.5) < 11.8, .red)
                }
                // The little screen between the dials, with the car on it.
                VStack(spacing: 6) {
                    Text(summary).font(.caption).foregroundStyle(.white.opacity(0.75))
                    car.padding(.horizontal, -6)
                    statRow(.white)
                }
                .padding(10)
                .background(LinearGradient(colors: [Color(red: 0.03, green: 0.09, blue: 0.17), .black], startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.22)))
            }
            .padding(10)
            .background(LinearGradient(colors: [Color(white: 0.13), .black], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 40))
            .overlay(RoundedRectangle(cornerRadius: 40).stroke(Color.white.opacity(0.30), lineWidth: 2))
            // The buttons, round like the ones on the wheel.
            HStack {
                ForEach(commands) { c in
                    Button(action: press(c.action)) {
                        VStack(spacing: 4) {
                            Image(systemName: c.icon).font(.title2)
                                .foregroundStyle(actions.isActive(c.key) ? Color.green : Color.white)
                                .frame(width: 66, height: 66)
                                .background(RadialGradient(colors: [Color(white: 0.24), Color(white: 0.06)], center: .top, startRadius: 2, endRadius: 70), in: Circle())
                                .overlay(Circle().stroke(actions.isActive(c.key) ? Color.green : Color.white.opacity(0.35), lineWidth: 2))
                            Text(c.title).font(.caption2).foregroundStyle(.white.opacity(0.75))
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                }
            }
            extraRows
        }
    }

    private func telltale(_ icon: String, _ lit: Bool, _ color: Color) -> some View {
        Image(systemName: icon).font(.system(size: 17))
            .foregroundStyle(lit ? color : Color.white.opacity(0.14))
            .shadow(color: lit ? color : .clear, radius: 6)
    }

    /// A round dial with numbers and a red needle.
    private func dial(value: Double, top: Double, step: Double, text: String, unit: String) -> some View {
        let fraction = min(max(value / top, 0), 1)
        return GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let r = side / 2
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(white: 0.10), .black], center: .center, startRadius: 4, endRadius: r))
                Circle().stroke(LinearGradient(colors: [.white.opacity(0.8), .gray.opacity(0.2), .white.opacity(0.5)],
                                               startPoint: .top, endPoint: .bottom), lineWidth: 3)
                Canvas { context, size in
                    let mid = CGPoint(x: size.width / 2, y: size.height / 2)
                    let count = Int(top / step)
                    for i in 0...(count * 2) {
                        let a = (135 + 270 * Double(i) / Double(count * 2)) * .pi / 180
                        let major = i % 2 == 0
                        var p = Path()
                        p.move(to: CGPoint(x: mid.x + cos(a) * (r - 6), y: mid.y + sin(a) * (r - 6)))
                        p.addLine(to: CGPoint(x: mid.x + cos(a) * (r - (major ? 15 : 11)), y: mid.y + sin(a) * (r - (major ? 15 : 11))))
                        context.stroke(p, with: .color(.white.opacity(major ? 0.9 : 0.4)), lineWidth: major ? 2 : 1)
                        // Every other number on the speed dial, or they collide.
                        if major && (top <= 10 || (i / 2) % 2 == 0) {
                            let label = Text("\(Int(Double(i / 2) * step))").font(.system(size: 9, weight: .bold)).foregroundColor(.white)
                            context.draw(label, at: CGPoint(x: mid.x + cos(a) * (r - 25), y: mid.y + sin(a) * (r - 25)))
                        }
                    }
                    let n = (135 + 270 * fraction) * .pi / 180
                    var needle = Path()
                    needle.move(to: CGPoint(x: mid.x - cos(n) * 10, y: mid.y - sin(n) * 10))
                    needle.addLine(to: CGPoint(x: mid.x + cos(n) * (r - 14), y: mid.y + sin(n) * (r - 14)))
                    context.stroke(needle, with: .color(.red), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    context.fill(Path(ellipseIn: CGRect(x: mid.x - 7, y: mid.y - 7, width: 14, height: 14)), with: .color(Color(white: 0.35)))
                }
                VStack(spacing: 0) {
                    Spacer()
                    Text(text).font(.system(size: 18, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                    Text(unit).font(.system(size: 8)).foregroundStyle(.white.opacity(0.6))
                }
                .padding(.bottom, side * 0.13)
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        // A dial reads the same way in both languages.
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: Journey centre screen

    private var uconnectLook: some View {
        VStack(spacing: 10) {
            VStack(spacing: 8) {
                HStack {
                    Text(Date(), style: .time).font(.headline.monospacedDigit())
                    Spacer()
                    Image(systemName: state.online ? "wifi" : "wifi.slash")
                    Text(voltsText).font(.caption.monospacedDigit())
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.black.opacity(0.55))
                Text(summary).font(.caption).foregroundStyle(.white.opacity(0.7))
                car.padding(.horizontal, -4)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(commands) { c in
                        screenTile(c.icon, c.title, on: actions.isActive(c.key), c.action)
                    }
                    screenTile("key.fill", JL("الريموت", "Remote"), on: state.online && state.remotePowered, actions.remotePower)
                    screenTile("location.north.fill", JL("الخريطة", "Map"), on: false, actions.map)
                }
                .padding(.horizontal, 8)
                // The dock along the bottom of the screen.
                statRow(.white)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.55))
                    .overlay(alignment: .top) { Color.red.frame(height: 2) }
            }
            .background(LinearGradient(colors: [Color(red: 0.13, green: 0.15, blue: 0.20), Color(red: 0.04, green: 0.05, blue: 0.07)],
                                       startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(8)
            .background(Color(white: 0.02), in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.28), lineWidth: 2))
            extraRows
        }
    }

    private func screenTile(_ icon: String, _ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: press(action)) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(title).font(.caption.bold())
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 70)
            .background(LinearGradient(colors: on ? [Color.red, Color(red: 0.45, green: 0.03, blue: 0.06)]
                                                  : [Color(white: 0.24), Color(white: 0.09)],
                                       startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.18)))
        }
        .buttonStyle(.plain)
    }

    // MARK: sport

    private var sportLook: some View {
        VStack(spacing: 14) {
            Text(summary).font(.footnote).foregroundStyle(.secondary)
            HStack {
                gauge(fuelText, Double(fuel ?? 0) / 100, JL("البانزين", "Fuel"), .orange)
                Spacer()
                gauge(volts.map { String(format: "%.1f", $0) } ?? "—",
                      min(max(((volts ?? 10) - 10) / 5, 0), 1), JL("الفولت", "Volts"), .cyan)
            }
            .padding(.horizontal, 22)
            car.padding(.horizontal, 20)
                .background(alignment: .bottom) {
                    Ellipse().stroke(theme.accentColor ?? .cyan, lineWidth: 2)
                        .shadow(color: theme.accentColor ?? .cyan, radius: 10)
                        .frame(height: 44)
                        .offset(y: 8)
                }
            Button(action: actions.faults) {
                Text(((faults ?? 0) > 0 ? "⚠︎ " + JL("الأعطال", "Faults") + ": \(faultsText) · " : "")
                     + JL("البانزين يكفي", "Range") + " \(rangeText)")
                    .font(.footnote.bold())
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.orange.opacity(0.4)))
            }
            .buttonStyle(.plain)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                sportButton("lock.fill", JL("قفل", "Lock"), .blue, on: actions.isActive("lock"), actions.lock)
                sportButton("lock.open.fill", JL("فتح", "Unlock"), .green, on: actions.isActive("unlock"), actions.unlock)
                sportButton("power", JL("تشغيل", "Start"), .orange, on: actions.isActive("start"), actions.start)
                sportButton("bell.fill", JL("إنذار", "Alarm"), .red, on: actions.isActive("alarm"), actions.alarm)
                sportButton("key.fill", JL("الريموت", "Remote"), .purple, on: state.online && state.remotePowered, actions.remotePower)
                sportButton("mappin.and.ellipse", JL("الموقع", "Location"), .cyan, on: false, actions.map)
            }
        }
    }

    private func gauge(_ value: String, _ fraction: Double, _ title: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            ZStack {
                Circle().trim(from: 0, to: 0.75)
                    .stroke(Color.white.opacity(0.10), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Circle().trim(from: 0, to: 0.75 * fraction)
                    .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(135))
                Text(value).font(.title2.bold().monospacedDigit())
            }
            // The arc keeps one direction in both languages.
            .environment(\.layoutDirection, .leftToRight)
            .frame(width: 112, height: 112)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func sportButton(_ icon: String, _ title: String, _ color: Color, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: press(action)) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2).foregroundStyle(color)
                Text(title).font(.caption).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, minHeight: 74)
            .background(color.opacity(on ? 0.35 : 0.08), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(color, lineWidth: 1))
            .shadow(color: color.opacity(0.35), radius: 6)
        }
        .buttonStyle(.plain)
    }
}
