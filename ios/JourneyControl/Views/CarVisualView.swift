import SwiftUI

/// Every layer shares the approved 1920 × 1200 canvas, including closed states.
/// Fit the full envelope once; a door or light can never recenter the vehicle.
struct CarVisualView: View {
    let state: VehicleState
    @ObservedObject private var weather = WeatherService.shared
    // Visual-only demo overrides; real sensor readings remain untouched.
    var demoDriverRearOpen = false
    var demoHoodOpen = false
    private let sourceSize = CGSize(width: 1920, height: 1200)

    var body: some View {
        GeometryReader { proxy in
            // Reserve the same complete door/hatch envelope in every state.
            let scale = (proxy.size.width - 8) / 1794
            let carWidth = sourceSize.width * scale
            let carHeight = sourceSize.height * scale
            ZStack {
                layer("Liftgate", visible: state.liftgateOpen)
                layer("DriverRearDoor", visible: state.driverRearOpen || demoDriverRearOpen)
                layer("PassengerRearDoor", visible: state.passengerRearOpen)
                layer("Body")
                layer("DriverMirror", visible: !state.driverFrontOpen)
                layer("PassengerMirror", visible: !state.passengerFrontOpen)
                layer("DriverDoor", visible: state.driverFrontOpen)
                layer("PassengerDoor", visible: state.passengerFrontOpen)
                // 2.4.214: the project name and logo on the bonnet, as on the drawn car.
                Image("GenHoodDark")
                    .resizable()
                    .aspectRatio(sourceSize, contentMode: .fit)
                    .offset(y: 18 * scale)
                layer("RedDRL", visible: state.drlOn && !state.lowBeamOn)
                layer("LowBeam", visible: state.lowBeamOn)
                layer("Projectors", visible: state.projectorsOn)
                layer("PassengerDRL", visible: state.drlOn && !state.passengerSignalOn)
                layer("DriverDRL", visible: state.drlOn && !state.driverSignalOn)
                if state.driverSignalOn || state.passengerSignalOn {
                    TimelineView(.animation(minimumInterval: 0.05)) { timeline in
                        ledLights(date: timeline.date)
                    }
                }
                if demoHoodOpen {
                    Label(JL("البنيد مفتوح", "Hood open"), systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.85), in: Capsule())
                        .position(x: carWidth * 0.54, y: carHeight * 0.16)
                        .accessibilityLabel(JL("البنيد مفتوح في الديمو", "Demo hood open"))
                }
                // 2.4.143: outside temperature and tyre pressure, as on the angled
                // model. The car faces the viewer: driver side on the screen's right.
                let p = CarPresence.tires(state)
                if let v = p[3] { tireBadge(v).position(x: carWidth * 0.12, y: carHeight * 0.32) } // rear right
                if let v = p[1] { tireBadge(v).position(x: carWidth * 0.12, y: carHeight * 0.80) } // front right
                if let v = p[2] { tireBadge(v).position(x: carWidth * 0.88, y: carHeight * 0.32) } // rear left
                if let v = p[0] { tireBadge(v).position(x: carWidth * 0.88, y: carHeight * 0.80) } // front left
                // 2.4.145: weather at the car above it, the car's own outside sensor
                // in the empty space under the front bumper, the cabin on the windshield.
                tempBadge(weather.temperatureC.map { "\(Int($0.rounded()))°" }, icon: "cloud.sun.fill", color: JourneyTheme.highlight)
                    .position(x: carWidth * 0.5, y: carHeight * 0.05)
                if let t = LastTemps.outside(state) {
                    tempBadge(Optional(t).map { "\($0)°" }, icon: "thermometer.sun.fill", color: .yellow)
                        .position(x: carWidth * 0.5, y: carHeight * 1.0)
                }
                if let t = LastTemps.cabin(state) {
                    tempBadge(Optional(t).map { "\(Int($0.rounded()))°" }, icon: "car.fill", color: .orange)
                        .position(x: carWidth * 0.5, y: carHeight * 0.31)
                        .offset(y: -31) // about 5 mm higher
                }
            }
            .frame(width: carWidth, height: carHeight)
            .position(x: proxy.size.width / 2, y: carHeight / 2 - 46 * scale)
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1794.0 / 1165.0, contentMode: .fit)
        .onAppear { refreshWeather() }
        .onChange(of: state.latitude) { _, _ in refreshWeather() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(JL("جورني، طبقات الأبواب والأضواء", "Journey, door and light layers"))
    }

    private func refreshWeather() {
        if state.latitude != 0 || state.longitude != 0 { weather.refresh(latitude: state.latitude, longitude: state.longitude) }
    }

    private func tireColor(_ v: Double?) -> Color {
        guard let v else { return .secondary }
        if v < 22 { return .red }
        if v < 28 { return .orange }
        return .green
    }

    private func tireBadge(_ v: Double?) -> some View {
        let text = v.map { String(Int($0.rounded())) } ?? "--"
        return VStack(spacing: 0) {
            Text(text)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(tireColor(v))
            Text("PSI")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .frame(width: 50, height: 42)
        .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(tireColor(v).opacity(0.55), lineWidth: 1))
        .opacity(v == nil ? 0.55 : 1)
    }

    private func tempBadge(_ value: String?, icon: String, color: Color, small: Bool = false) -> some View {
        HStack(spacing: small ? 3 : 4) {
            Image(systemName: icon)
                .font(.system(size: small ? 9 : 12, weight: .semibold))
            Text(value ?? "--°")
                .font(.system(size: small ? 11 : 15, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .foregroundStyle(value == nil ? Color.secondary : color)
        .padding(.horizontal, small ? 6 : 10)
        .padding(.vertical, small ? 3 : 5)
        .background(.black.opacity(small ? 0.6 : 0.45), in: Capsule())
        .overlay(Capsule().stroke(color.opacity(0.45), lineWidth: 1))
        .opacity(value == nil ? 0.55 : 1)
    }

    private func layer(_ suffix: String, visible: Bool = true) -> some View {
        Image("JourneyLayer" + suffix)
            .resizable()
            .aspectRatio(sourceSize, contentMode: .fit)
            .opacity(visible ? 1 : 0)
    }

    private func ledLights(date: Date) -> some View {
        Canvas { context, size in
            let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.15)
            let count = phase < 0.72 ? min(18, Int(phase / 0.72 * 18) + 1) : (phase < 0.9 ? 18 : 0)
            // Vehicle left/driver = picture RIGHT. Both signals share one clock.
            for side in 0..<2 {
                let signal = side == 0 ? state.passengerSignalOn : state.driverSignalOn
                let points = side == 0 ? passengerLEDs : driverLEDs
                for (index, point) in points.enumerated() {
                    guard signal && index < count else { continue }
                    let x = (point.x * 1335 / 800 * 0.932 + 347) * size.width / sourceSize.width
                    let y = (point.y * 1178 / 706 * 0.894 + 114) * size.height / sourceSize.height
                    let radius = 8.7 * size.width / sourceSize.width
                    let rect = CGRect(x: x-radius, y: y-radius, width: radius*2, height: radius*2)
                    let colors: [Color] = signal
                        ? [Color(red: 1, green: 0.68, blue: 0.07), Color(red: 1, green: 0.6, blue: 0.02)]
                        : [.white, Color(red: 0.86, green: 0.91, blue: 1)]
                    context.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: colors), center: CGPoint(x: x,y: y), startRadius: 0, endRadius: radius))
                }
            }
        }
        .allowsHitTesting(false)
    }

    // Fixed LED centres: grille-side end outward, then up the outer edge.
    private let passengerLEDs: [CGPoint] = [
        CGPoint(x:178,y:470),CGPoint(x:166,y:467),CGPoint(x:154,y:465),CGPoint(x:142,y:462),CGPoint(x:130,y:459),CGPoint(x:118,y:457),CGPoint(x:105,y:449),CGPoint(x:94,y:446),CGPoint(x:82,y:443),CGPoint(x:70,y:440),CGPoint(x:59,y:437),CGPoint(x:48,y:430),CGPoint(x:46,y:422),CGPoint(x:46,y:413),CGPoint(x:46,y:404),CGPoint(x:47,y:395),CGPoint(x:48,y:386),CGPoint(x:49,y:376)
    ]
    private let driverLEDs: [CGPoint] = [
        CGPoint(x:613,y:470),CGPoint(x:625,y:468),CGPoint(x:638,y:465),CGPoint(x:650,y:462),CGPoint(x:662,y:460),CGPoint(x:674,y:457),CGPoint(x:686,y:450),CGPoint(x:698,y:447),CGPoint(x:710,y:444),CGPoint(x:722,y:441),CGPoint(x:733,y:437),CGPoint(x:742,y:430),CGPoint(x:743,y:422),CGPoint(x:743,y:413),CGPoint(x:743,y:404),CGPoint(x:742,y:395),CGPoint(x:741,y:386),CGPoint(x:740,y:376)
    ]
}
