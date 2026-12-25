import Foundation
import SwiftUI

/// 2.4.145: the real outside temperature at the car's GPS position, from the
/// free Open-Meteo service (no account, no key). The position is rounded to
/// about 1 km before it is sent. Refreshed every 15 minutes or after the car
/// moves more than 3 km; the last value is kept across launches.
@MainActor
final class WeatherService: ObservableObject {
    static let shared = WeatherService()
    @Published private(set) var temperatureC: Double?
    @Published private(set) var updatedAt: Date?
    private var lastLat = 0.0, lastLon = 0.0
    private var busy = false
    private let defaults = UserDefaults.standard

    private init() {
        let at = defaults.double(forKey: "weather.at")
        if at > 0 {
            temperatureC = defaults.double(forKey: "weather.temp")
            updatedAt = Date(timeIntervalSince1970: at)
        }
    }

    func refresh(latitude: Double, longitude: Double) {
        guard !busy, abs(latitude) > 0.01 || abs(longitude) > 0.01 else { return }
        let moved = hypot(latitude - lastLat, longitude - lastLon) > 0.03
        if let at = updatedAt, Date().timeIntervalSince(at) < 900, !moved { return }
        let lat = (latitude * 100).rounded() / 100, lon = (longitude * 100).rounded() / 100
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m") else { return }
        busy = true
        Task {
            defer { busy = false }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = json["current"] as? [String: Any],
                  let t = (current["temperature_2m"] as? NSNumber)?.doubleValue else { return }
            temperatureC = t; updatedAt = Date(); lastLat = latitude; lastLon = longitude
            defaults.set(t, forKey: "weather.temp")
            defaults.set(Date().timeIntervalSince1970, forKey: "weather.at")
        }
    }
}

/// Three temperatures side by side above the shortcut bar: the car's own
/// outside sensor (CAN), the weather at the car's position, and the cabin.
struct TemperatureStrip: View {
    let vehicle: VehicleState
    @ObservedObject private var weather = WeatherService.shared

    var body: some View {
        HStack(spacing: 8) {
            chip(JL("حساس السيارة", "Car sensor"), "thermometer.sun.fill", LastTemps.outside(vehicle).map { "\($0)°" }, .yellow)
            chip(JL("الطقس", "Weather"), "cloud.sun.fill", weather.temperatureC.map { "\(Int($0.rounded()))°" }, .cyan)
            chip(JL("داخل السيارة", "Cabin"), "car.fill", LastTemps.cabin(vehicle).map { "\(Int($0.rounded()))°" }, .orange)
        }
        .onAppear { refresh() }
        .onChange(of: vehicle.latitude) { _, _ in refresh() }
    }

    private func refresh() {
        if vehicle.gpsValid || vehicle.latitude != 0 { weather.refresh(latitude: vehicle.latitude, longitude: vehicle.longitude) }
    }

    private func chip(_ title: String, _ icon: String, _ value: String?, _ color: Color) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold))
                Text(value ?? "--°")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(value == nil ? Color.secondary : color)
            Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .journeyLiquidGlass(in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(color.opacity(value == nil ? 0.15 : 0.35), lineWidth: 1))
        .opacity(value == nil ? 0.7 : 1)
    }
}

/// 2.4.146: the last car-sensor and cabin temperatures, kept on the phone so
/// they stay on screen (never a dash) when a reading is late or the app restarts.
enum LastTemps {
    static func outside(_ s: VehicleState) -> Int? {
        let d = UserDefaults.standard
        if let t = s.outsideTempC { if d.integer(forKey: CarKey.sel("last.outsideTemp")) != t || d.object(forKey: CarKey.sel("last.outsideTemp")) == nil { d.set(t, forKey: CarKey.sel("last.outsideTemp")) }; return t }
        return d.object(forKey: CarKey.sel("last.outsideTemp")) != nil ? d.integer(forKey: CarKey.sel("last.outsideTemp")) : nil
    }
    static func cabin(_ s: VehicleState) -> Double? {
        let d = UserDefaults.standard
        if let t = s.cabinTempC { d.set(t, forKey: CarKey.sel("last.cabinTemp")); return t }
        return d.object(forKey: CarKey.sel("last.cabinTemp")) != nil ? d.double(forKey: CarKey.sel("last.cabinTemp")) : nil
    }
}

/// 2.4.164: show only what this car really has. An item appears after its first
/// reading and then stays, with its last value, even while OBD or CAN is off.
enum CarPresence {
    enum Item: String {
        case tires, outside, cabin, fuel, coolant, rpm, speed
    }

    static func note(_ s: VehicleState, deviceID: String) {
        let d = UserDefaults.standard
        var seen: [Item] = []
        if s.tirePsi.count == 4, s.tirePsi.contains(where: { $0 > 0 }) {
            seen.append(.tires)
            d.set(s.tirePsi, forKey: CarKey.k("last.tires", deviceID))
        }
        if s.outsideTempC != nil { seen.append(.outside) }
        if s.cabinTempC != nil { seen.append(.cabin) }
        if s.fuelLevelValid { seen.append(.fuel) }
        if s.coolantValid { seen.append(.coolant) }
        if s.rpmValid { seen.append(.rpm) }
        if s.speedValid { seen.append(.speed) }
        // Remember the last real reading; it stays on screen while the car is off.
        if s.coolantValid { d.set(s.coolantC, forKey: CarKey.k("last.coolant", deviceID)) }
        if s.gearSelectorValid, !s.gearSelector.isEmpty { d.set(s.gearSelector, forKey: CarKey.k("last.gear", deviceID)) }
        if s.batteryVoltage > 0 { d.set(s.batteryVoltage, forKey: CarKey.k("last.volts", deviceID)) }
        for item in seen {
            let has = CarKey.k("has." + item.rawValue, deviceID)
            if !d.bool(forKey: has) { d.set(true, forKey: has) }
        }
    }

    /// True when the selected car has ever reported this item.
    static func shows(_ item: Item) -> Bool {
        UserDefaults.standard.bool(forKey: CarKey.sel("has." + item.rawValue))
    }

    /// Each is nil until the car has reported it at least once.
    static func coolant(_ s: VehicleState) -> Int? {
        if s.coolantValid { return s.coolantC }
        return UserDefaults.standard.object(forKey: CarKey.sel("last.coolant")) as? Int
    }

    static func gear(_ s: VehicleState) -> String? {
        if s.gearSelectorValid, !s.gearSelector.isEmpty { return s.gearSelector }
        return UserDefaults.standard.string(forKey: CarKey.sel("last.gear"))
    }

    static func volts(_ s: VehicleState) -> Double? {
        if s.batteryVoltage > 0 { return s.batteryVoltage }
        return UserDefaults.standard.object(forKey: CarKey.sel("last.volts")) as? Double
    }

    /// FL, FR, RL, RR; nil for a wheel that was never read.
    static func tires(_ s: VehicleState) -> [Double?] {
        let live = s.tirePsi.count == 4 && s.tirePsi.contains(where: { $0 > 0 })
        let saved = UserDefaults.standard.array(forKey: CarKey.sel("last.tires")) as? [Double] ?? []
        let p = live ? s.tirePsi : saved
        guard p.count == 4 else { return [nil, nil, nil, nil] }
        return p.map { $0 > 0 ? $0 : nil }
    }
}
