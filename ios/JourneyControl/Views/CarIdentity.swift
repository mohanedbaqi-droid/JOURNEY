import SwiftUI

/// 2.4.151: an Iraqi number plate drawn in the same style as the one on the
/// car photo (white, black frame, "IRQ" strip on the left), so each car shows
/// its own number.
struct IraqPlateView: View {
    let text: String

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            HStack(spacing: 0) {
                VStack(spacing: h * 0.02) {
                    ForEach(["I", "R", "Q"], id: \.self) { l in
                        Text(l).font(.system(size: h * 0.19, weight: .heavy, design: .default))
                    }
                }
                .frame(width: h * 0.26)
                Rectangle().frame(width: max(h * 0.025, 1))
                // 2.4.153: big, bold and narrow, like the real plate's number.
                Text(text.isEmpty ? "—" : text)
                    .font(.system(size: h * 0.82, weight: .black, design: .default).width(.condensed))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, h * 0.03)
            }
            .foregroundStyle(.black)
            .background(Color.white, in: RoundedRectangle(cornerRadius: h * 0.08))
            .overlay(RoundedRectangle(cornerRadius: h * 0.08).stroke(Color.black, lineWidth: max(h * 0.06, 1)))
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}

/// Paint choices for the drawn car.
struct CarPaint: Identifiable {
    let id: String
    let color: Color
    let name: String

    private static func rgb(_ v: UInt32) -> Color {
        Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }

    private static let values: [String: UInt32] = [
        "white": 0xEEF0F2, "black": 0x2A2D31, "silver": 0xB7BCC2, "grey": 0x6C7178, "red": 0xB3161D,
        "maroon": 0x6B1420, "blue": 0x1D4F9E, "green": 0x2E5D43, "beige": 0xC7B391, "brown": 0x5A3D2B]

    /// The colour as 0xRRGGBB, for drawings that shade it.
    static func value(_ id: String) -> UInt32 { values[id] ?? 0xEEF0F2 }

    static var all: [CarPaint] {
        [("white", JL("أبيض", "White")), ("black", JL("أسود", "Black")), ("silver", JL("فضي", "Silver")),
         ("grey", JL("رصاصي", "Grey")), ("red", JL("أحمر", "Red")), ("maroon", JL("ماروني", "Maroon")),
         ("blue", JL("أزرق", "Blue")), ("green", JL("أخضر", "Green")), ("beige", JL("بيج", "Beige")),
         ("brown", JL("جوزي", "Brown"))]
            .map { CarPaint(id: $0.0, color: rgb(value($0.0)), name: $0.1) }
    }

    static func color(_ id: String) -> Color { (all.first { $0.id == id } ?? all[0]).color }

    /// Light paints take dark lettering on the bonnet, the others white.
    static func isLight(_ id: String) -> Bool { ["", "white", "silver", "beige"].contains(id) }
}

/// A row of colour circles used when adding or editing a car.
struct CarPaintPicker: View {
    @Binding var selection: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(CarPaint.all) { paint in
                    let chosen = paint.id == (selection.isEmpty ? "white" : selection)
                    Button { selection = paint.id } label: {
                        Circle().fill(paint.color)
                            .frame(width: 30, height: 30)
                            .overlay(Circle().stroke(Color.secondary.opacity(0.6), lineWidth: 1))
                            .padding(3)
                            .overlay(Circle().stroke(chosen ? Color.accentColor : .clear, lineWidth: 3))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(paint.name)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// A car without its own photo: our drawn car in the customer's colour, with
/// moving doors and lights. The plate shows the Sayarti IQ badge until the
/// customer types a number.
struct GenericCarView: View {
    let state: VehicleState
    let profile: DeviceProfile?
    var demo: CarLook? = nil
    private var look: CarLook { demo ?? CarLook(state) }
    // Every layer shares one 1920 x 1200 canvas, framed like the Journey layers.
    private let sourceSize = CGSize(width: 1920, height: 1200)

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let scale = (proxy.size.width - 8) / 1794
                let w = sourceSize.width * scale
                let h = sourceSize.height * scale
                ZStack {
                    part("Liftgate", visible: look.liftgate)
                    part("DriverRearDoor", visible: look.driverRear)
                    part("PassengerRearDoor", visible: look.passengerRear)
                    part("Body")
                    part("DriverMirror", visible: !look.driverFront)
                    part("PassengerMirror", visible: !look.passengerFront)
                    part("DriverDoor", visible: look.driverFront)
                    part("PassengerDoor", visible: look.passengerFront)
                    image("GenFace")
                    image(CarPaint.isLight(profile?.color ?? "") ? "GenHoodDark" : "GenHoodLight")
                    image("GenLights").opacity(look.lights ? 1 : 0)
                    if look.driverSignal || look.passengerSignal {
                        TimelineView(.periodic(from: .now, by: 0.45)) { timeline in
                            let on = Int(timeline.date.timeIntervalSinceReferenceDate / 0.45) % 2 == 0
                            ZStack {
                                image("GenSignalDriver").opacity(look.driverSignal ? 1 : 0)
                                image("GenSignalPassenger").opacity(look.passengerSignal ? 1 : 0)
                            }
                            .opacity(on ? 1 : 0)
                        }
                    }
                    plate(w / sourceSize.width)
                }
                .frame(width: w, height: h)
                .environment(\.layoutDirection, .leftToRight)
                .position(x: proxy.size.width / 2, y: h / 2 - 46 * scale)
            }
            .aspectRatio(1794.0 / 1165.0, contentMode: .fit)
            let title = [profile?.make ?? "", profile?.model ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            if !title.isEmpty { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
            HStack(spacing: 14) {
                if let t = LastTemps.outside(state) { Label("\(t)°", systemImage: "thermometer.sun.fill").foregroundStyle(.yellow) }
                if let c = LastTemps.cabin(state) { Label("\(Int(c.rounded()))°", systemImage: "car.fill").foregroundStyle(.orange) }
            }
            .font(.caption.bold())
        }
        .frame(maxWidth: .infinity)
    }

    private func image(_ name: String) -> some View {
        Image(name).resizable().aspectRatio(sourceSize, contentMode: .fit)
    }

    /// One body part: the fixed details, then the paint tinted, then its shine.
    private func part(_ name: String, visible: Bool = true) -> some View {
        ZStack {
            image("Gen" + name + "Base")
            image("Gen" + name + "Paint").colorMultiply(CarPaint.color(profile?.color ?? ""))
            image("Gen" + name + "Shine")
        }
        .opacity(visible ? 1 : 0)
    }

    @ViewBuilder
    private func plate(_ k: CGFloat) -> some View {
        let number = profile?.plate ?? ""
        Group {
            if number.isEmpty {
                Image("GenPlate").resizable()
            } else {
                IraqPlateView(text: number)
            }
        }
        .frame(width: 343 * k, height: 74 * k)
        .position(x: 960.5 * k, y: 976 * k)
    }
}

/// What the drawn car shows. Normally read from the car; the demo sets it by hand.
struct CarLook {
    var driverFront = false, passengerFront = false, driverRear = false, passengerRear = false, liftgate = false
    var lights = false, driverSignal = false, passengerSignal = false

    init() {}
    init(_ s: VehicleState) {
        driverFront = s.driverFrontOpen; passengerFront = s.passengerFrontOpen
        driverRear = s.driverRearOpen; passengerRear = s.passengerRearOpen; liftgate = s.liftgateOpen
        lights = s.drlOn || s.lowBeamOn || s.projectorsOn
        driverSignal = s.driverSignalOn; passengerSignal = s.passengerSignalOn
    }
}

/// Temporary try-out controls for the drawn car. They exist only in the test
/// copy of the app (bundle id ending ".test") and change nothing that is saved.
struct CarDemoView<Normal: View>: View {
    static var available: Bool { Bundle.main.bundleIdentifier?.hasSuffix(".test") == true }

    let state: VehicleState
    let normal: Normal
    @State private var on = true
    @State private var look = CarLook()
    @State private var color = "white"
    @State private var plate = ""
    @State private var shape = ""

    /// Every car that has its own drawing, for trying them in the test copy.
    private var drawings: [(id: String, name: String)] {
        CarCatalog.models.flatMap { m in
            m.shapes.compactMap { r -> (id: String, name: String)? in
                let id = m.shapeKey(r.lowerBound)
                guard Bundle.main.url(forResource: "fig_\(id)", withExtension: "json") != nil else { return nil }
                return (id, "\(JL(m.brandAr, m.brand)) \(JL(m.modelAr, m.model)) \(r.lowerBound)-\(r.upperBound)")
            }
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            if on, let figure = CarFigure.load(shape) {
                FigureCarView(state: state, shape: shape, figure: figure, color: color, plate: plate, demo: look)
            } else if on {
                GenericCarView(state: state,
                               profile: DeviceProfile(name: "demo", deviceID: "demo", plate: plate, color: color),
                               demo: look)
            } else {
                normal
            }
            VStack(spacing: 8) {
                Toggle(JL("وضع الديمو", "Demo mode"), isOn: $on)
                if on {
                    Picker(JL("السيارة", "Car"), selection: $shape) {
                        Text(JL("المجسم العام", "General drawing")).tag("")
                        ForEach(drawings, id: \.id) { d in Text(d.name).tag(d.id) }
                    }
                    CarPaintPicker(selection: $color)
                    TextField(JL("رقم السيارة", "Plate number"), text: $plate)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                    Toggle(JL("باب السايق", "Driver door"), isOn: $look.driverFront)
                    Toggle(JL("باب الراكب", "Passenger door"), isOn: $look.passengerFront)
                    Toggle(JL("الباب الخلفي ورا السايق", "Rear door, driver side"), isOn: $look.driverRear)
                    Toggle(JL("الباب الخلفي ورا الراكب", "Rear door, passenger side"), isOn: $look.passengerRear)
                    Toggle(JL("الصندوق", "Tailgate"), isOn: $look.liftgate)
                    Toggle(JL("الأضوية", "Lights"), isOn: $look.lights)
                    Toggle(JL("إشارة جهة السايق", "Driver side signal"), isOn: $look.driverSignal)
                    Toggle(JL("إشارة جهة الراكب", "Passenger side signal"), isOn: $look.passengerSignal)
                }
            }
            .font(.subheadline)
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 14)
        }
        // The demo starts on the car the customer added, not on the general one.
        .onAppear { follow(CarProfiles.selected) }
        .onChange(of: CarProfiles.selected) { _, car in follow(car) }
    }

    private func follow(_ car: DeviceProfile?) {
        guard let car else { return }
        shape = CarFigure.load(car.shape) == nil ? "" : car.shape
        color = car.color.isEmpty ? "white" : car.color
        plate = car.plate
    }
}
