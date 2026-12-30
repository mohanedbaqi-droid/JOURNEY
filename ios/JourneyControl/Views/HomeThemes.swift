import SwiftUI
import UIKit

/// 2.4.247: looks for the home page, picked in Settings. "classic" is the page
/// as it was; the other three only change how the car, its readings and the
/// commands are drawn — the commands themselves are the same.
enum HomeTheme: String, CaseIterable, Identifiable {
    case classic, calm, light, sport

    static let key = "journey.settings.homeTheme"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: return JL("الأصلي", "Classic")
        case .calm: return JL("هادئ وفخم", "Calm")
        case .light: return JL("فاتح ونظيف", "Light")
        case .sport: return JL("عدادات رياضي", "Sport gauges")
        }
    }

    /// A themed look fixes light or dark; classic follows the appearance setting.
    var scheme: ColorScheme? {
        switch self {
        case .classic: return nil
        case .light: return .light
        case .calm, .sport: return .dark
        }
    }
}

struct ThemedHomeBackground: View {
    let theme: HomeTheme

    var body: some View {
        Group {
            switch theme {
            case .light:
                Color(red: 0.93, green: 0.95, blue: 0.97)
            case .sport:
                RadialGradient(colors: [Color(red: 0.07, green: 0.14, blue: 0.25), Color(red: 0.01, green: 0.02, blue: 0.05)],
                               center: .center, startRadius: 20, endRadius: 520)
            default:
                LinearGradient(colors: [.black, Color(red: 0.08, green: 0.09, blue: 0.11)], startPoint: .top, endPoint: .bottom)
            }
        }
        .ignoresSafeArea()
    }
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
        case .light: lightLook
        case .sport: sportLook
        default: calmLook
        }
    }

    private func press(_ action: @escaping () -> Void) -> () -> Void {
        {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            action()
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

    private var lightLook: some View {
        VStack(spacing: 12) {
            Text(summary).font(.footnote).foregroundStyle(.secondary)
            car.padding(.vertical, 12).background(Color.white, in: RoundedRectangle(cornerRadius: 28))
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
        .background(Color.white, in: RoundedRectangle(cornerRadius: 18))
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
            .background(on ? Color.blue : Color.white, in: RoundedRectangle(cornerRadius: 20))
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
            .background(Color.white, in: RoundedRectangle(cornerRadius: 18))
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
                    Ellipse().stroke(Color.cyan, lineWidth: 2)
                        .shadow(color: .cyan, radius: 10)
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
