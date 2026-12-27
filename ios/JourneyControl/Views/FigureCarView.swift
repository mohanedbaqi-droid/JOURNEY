import SwiftUI
import UIKit

/// A drawing made from a real front photo of this make, model and year.
/// Layers come from car-figures/export.py: the photo, the paintable pixels on
/// top (multiplied by the customer's colour), and the four doors as paths.
struct CarFigure: Decodable {
    struct Command: Decodable {
        let c: String
        var n: [CGFloat] = []
        init(from decoder: Decoder) throws {
            var u = try decoder.unkeyedContainer()
            c = try u.decode(String.self)
            while !u.isAtEnd { n.append(try u.decode(CGFloat.self)) }
        }
    }
    struct Op: Decodable {
        let d: [Command]
        let fill: String
        let stroke: String
        let sw: CGFloat
        let a: Double
    }

    let w: CGFloat
    let h: CGFloat
    let plate: [CGFloat]
    let shadow: [CGFloat]
    let lamps: [[CGFloat]]
    let doors: [String: [Op]]

    private static var cache: [String: CarFigure] = [:]

    /// nil when there is no drawing for this car yet.
    static func load(_ shape: String) -> CarFigure? {
        guard !shape.isEmpty else { return nil }
        if let f = cache[shape] { return f }
        guard let url = Bundle.main.url(forResource: "fig_\(shape)", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let figure = try? JSONDecoder().decode(CarFigure.self, from: data) else { return nil }
        cache[shape] = figure
        return figure
    }

    private static let images = NSCache<NSString, UIImage>()

    static func image(_ shape: String, _ layer: String) -> UIImage {
        let name = "fig_\(shape)_\(layer)"
        if let i = images.object(forKey: name as NSString) { return i }
        let i = Bundle.main.path(forResource: name, ofType: "webp").flatMap(UIImage.init(contentsOfFile:)) ?? UIImage()
        images.setObject(i, forKey: name as NSString)
        return i
    }
}

struct FigureCarView: View {
    let state: VehicleState
    let shape: String
    let figure: CarFigure
    let color: String
    var plate: String = ""
    var title: String = ""
    var demo: CarLook? = nil
    private var look: CarLook { demo ?? CarLook(state) }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { proxy in
                // The canvas keeps room for all four doors, so the car never moves.
                let k = proxy.size.width * 1.05 / figure.w
                let w = figure.w * k, h = figure.h * k
                ZStack {
                    shadow(k)
                    doors(k)
                    layer("body")
                    if !look.passengerFront { layer("mirrorR") }
                    if !look.driverFront { layer("mirrorL") }
                    picture(CarPaint.isLight(color) ? "topDark" : "topLight")
                    lights(k)
                    if !plate.isEmpty {
                        IraqPlateView(text: plate)
                            .frame(width: figure.plate[2] * k, height: figure.plate[3] * k)
                            .position(x: (figure.plate[0] + figure.plate[2] / 2) * k,
                                      y: (figure.plate[1] + figure.plate[3] / 2) * k)
                    }
                }
                .frame(width: w, height: h)
                .environment(\.layoutDirection, .leftToRight)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
            .aspectRatio(figure.w / (figure.h * 1.05), contentMode: .fit)
            if look.liftgate {
                Label(JL("الصندوق مفتوح", "Tailgate open"), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
            }
            if !title.isEmpty { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
            HStack(spacing: 14) {
                if let t = LastTemps.outside(state) { Label("\(t)°", systemImage: "thermometer.sun.fill").foregroundStyle(.yellow) }
                if let c = LastTemps.cabin(state) { Label("\(Int(c.rounded()))°", systemImage: "car.fill").foregroundStyle(.orange) }
            }
            .font(.caption.bold())
        }
        .frame(maxWidth: .infinity)
    }

    private func picture(_ name: String) -> some View {
        Image(uiImage: CarFigure.image(shape, name)).resizable()
    }

    private func layer(_ name: String) -> some View {
        ZStack {
            picture(name)
            picture(name + "Paint").colorMultiply(CarPaint.color(color))
        }
    }

    private func shadow(_ k: CGFloat) -> some View {
        Ellipse()
            .fill(Color.black.opacity(0.45))
            .frame(width: figure.shadow[2] * 2 * k, height: figure.shadow[3] * 2 * k)
            .position(x: figure.shadow[0] * k, y: figure.shadow[1] * k)
    }

    // MARK: Doors

    private func doors(_ k: CGFloat) -> some View {
        let open: [(String, Bool)] = [("RL", look.driverRear), ("RR", look.passengerRear),
                                      ("FL", look.driverFront), ("FR", look.passengerFront)]
        return Canvas { context, _ in
            for (name, isOpen) in open where isOpen {
                var layer = context
                // The rear door sits behind the front one, so it is a bit darker.
                if name.hasPrefix("R") { layer.addFilter(.colorMultiply(Color(white: 0.78))) }
                for op in figure.doors[name] ?? [] { draw(op, in: layer, k) }
            }
        }
    }

    private func draw(_ op: CarFigure.Op, in context: GraphicsContext, _ k: CGFloat) {
        var path = Path()
        for cmd in op.d {
            let n = cmd.n.map { $0 * k }
            switch cmd.c {
            case "M" where n.count == 2: path.move(to: CGPoint(x: n[0], y: n[1]))
            case "L" where n.count == 2: path.addLine(to: CGPoint(x: n[0], y: n[1]))
            case "C" where n.count == 6:
                path.addCurve(to: CGPoint(x: n[4], y: n[5]),
                              control1: CGPoint(x: n[0], y: n[1]),
                              control2: CGPoint(x: n[2], y: n[3]))
            case "Z": path.closeSubpath()
            default: break
            }
        }
        var c = context
        c.opacity = op.a
        let box = path.boundingRect
        let top = CGPoint(x: box.midX, y: box.minY), bottom = CGPoint(x: box.midX, y: box.maxY)
        switch op.fill {
        case "": break
        case "paint":
            c.fill(path, with: .linearGradient(
                Gradient(stops: [.init(color: tone(0.35), location: 0), .init(color: tone(0), location: 0.5),
                                 .init(color: tone(-0.22), location: 1)]),
                startPoint: top, endPoint: bottom))
        case "glass":
            c.fill(path, with: .linearGradient(
                Gradient(stops: [.init(color: Self.rgb(0x7D8B97), location: 0), .init(color: Self.rgb(0x252D35), location: 0.45),
                                 .init(color: Self.rgb(0x0C1014), location: 1)]),
                startPoint: CGPoint(x: box.minX, y: box.minY), endPoint: CGPoint(x: box.maxX, y: box.maxY)))
        case "chrome":
            c.fill(path, with: .linearGradient(
                Gradient(colors: [.white, Self.rgb(0x8D949C), Self.rgb(0xEEF0F2), Self.rgb(0x767D86)]),
                startPoint: top, endPoint: bottom))
        default:
            c.fill(path, with: .color(Self.hex(op.fill)))
        }
        if !op.stroke.isEmpty {
            let light = CarPaint.isLight(color)
            let line = op.stroke == "edge" ? tone(light ? -0.35 : 0.28) : Self.hex(op.stroke)
            c.stroke(path, with: .color(line), style: StrokeStyle(lineWidth: op.sw * k, lineJoin: .round))
        }
    }

    /// The paint mixed towards white (k > 0) or black (k < 0).
    private func tone(_ k: Double) -> Color {
        let v = CarPaint.value(color)
        let target: Double = k > 0 ? 255 : 0
        func mix(_ shift: UInt32) -> Double {
            let c = Double(v >> shift & 255)
            return (c + (target - c) * abs(k)) / 255
        }
        return Color(red: mix(16), green: mix(8), blue: mix(0))
    }

    private static func rgb(_ v: UInt32) -> Color {
        Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }

    private static func hex(_ text: String) -> Color {
        rgb(UInt32(text.dropFirst(), radix: 16) ?? 0)
    }

    // MARK: Lights

    @ViewBuilder
    private func lights(_ k: CGFloat) -> some View {
        if figure.lamps.count == 2 {
            if look.lights {
                ForEach(0..<2, id: \.self) { i in glow(figure.lamps[i], k, .white) }
            }
            if look.driverSignal || look.passengerSignal {
                TimelineView(.periodic(from: .now, by: 0.45)) { timeline in
                    let on = Int(timeline.date.timeIntervalSinceReferenceDate / 0.45) % 2 == 0
                    ZStack {
                        // 0 is on the screen's left (passenger side), 1 is the driver's.
                        if look.passengerSignal { glow(figure.lamps[0], k, .orange) }
                        if look.driverSignal { glow(figure.lamps[1], k, .orange) }
                    }
                    .opacity(on ? 1 : 0)
                }
            }
        }
    }

    private func glow(_ spot: [CGFloat], _ k: CGFloat, _ color: Color) -> some View {
        let r = spot[2] * k
        return Ellipse()
            .fill(RadialGradient(colors: [color.opacity(0.95), color.opacity(0)], center: .center, startRadius: 0, endRadius: r))
            .frame(width: r * 2, height: r * 1.3)
            .blendMode(.screen)
            .position(x: spot[0] * k, y: spot[1] * k)
    }
}
