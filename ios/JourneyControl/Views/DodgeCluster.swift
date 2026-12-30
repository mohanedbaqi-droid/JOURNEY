import SwiftUI

// 2.4.254: the "دوج" theme, drawn after the Journey's own instrument panel:
// two chrome pods with red rings, and the red screen between them. No emblem.

private let chrome = LinearGradient(colors: [Color(white: 0.96), Color(white: 0.56), Color(white: 0.85), Color(white: 0.37)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing)

private func polar(_ centre: CGPoint, _ radius: CGFloat, _ degrees: Double) -> CGPoint {
    let a = degrees * .pi / 180
    return CGPoint(x: centre.x + radius * CGFloat(cos(a)), y: centre.y + radius * CGFloat(sin(a)))
}

/// One round dial with its numbers, a red needle and a small gauge inside.
struct DodgeDial: View {
    let labels: [String]
    /// Where the scale starts and ends, in degrees clockwise from 3 o'clock.
    let from: Double
    let to: Double
    /// 0...1 along the scale.
    let value: Double
    var caption = ""
    var small: (low: String, high: String, value: Double?, name: String)? = nil
    var diameter: CGFloat = 152

    var body: some View {
        let r = diameter / 2
        ZStack {
            Circle().fill(chrome).frame(width: diameter + 18, height: diameter + 18)
            Circle().fill(RadialGradient(colors: [Color(white: 0.12), Color(white: 0.02)], center: .center, startRadius: 2, endRadius: r))
                .frame(width: diameter, height: diameter)
            Canvas { g, size in
                let context = g
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                var ring = Path()
                ring.addArc(center: c, radius: r * 0.60, startAngle: .degrees(135), endAngle: .degrees(405), clockwise: false)
                context.stroke(ring, with: .color(.red), lineWidth: 2.5)
                let steps = max(labels.count - 1, 1) * 4
                for i in 0...steps {
                    let a = from + (to - from) * Double(i) / Double(steps)
                    let major = i % 4 == 0
                    var tick = Path()
                    tick.move(to: polar(c, r - 3, a))
                    tick.addLine(to: polar(c, r - (major ? 11 : 7), a))
                    context.stroke(tick, with: .color(.white.opacity(major ? 1 : 0.45)), lineWidth: major ? 1.6 : 0.8)
                    if major {
                        context.draw(Text(labels[i / 4]).font(.system(size: diameter > 180 ? 13 : 9, weight: .bold)).foregroundColor(.white),
                                     at: polar(c, r - (diameter > 180 ? 25 : 19), a))
                    }
                }
                if let small {
                    let pivot = CGPoint(x: c.x, y: c.y + r * 0.62)
                    var arc = Path()
                    arc.addArc(center: pivot, radius: r * 0.30, startAngle: .degrees(215), endAngle: .degrees(325), clockwise: false)
                    context.stroke(arc, with: .color(.white), lineWidth: 1.4)
                    context.draw(Text(small.low).font(.system(size: 9, weight: .bold)).foregroundColor(.white), at: polar(pivot, r * 0.30 + 8, 215))
                    context.draw(Text(small.high).font(.system(size: 9, weight: .bold)).foregroundColor(.white), at: polar(pivot, r * 0.30 + 8, 325))
                    // No needle when the car has not sent the reading.
                    if let v = small.value {
                        var needle = Path()
                        needle.move(to: pivot)
                        needle.addLine(to: polar(pivot, r * 0.27, 215 + 110 * min(max(v, 0), 1)))
                        context.stroke(needle, with: .color(.red), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    }
                    context.draw(Text(small.name).font(.system(size: 8, weight: .semibold)).foregroundColor(.gray),
                                 at: CGPoint(x: c.x, y: pivot.y + 9))
                }
            }
            .frame(width: diameter, height: diameter)
            if !caption.isEmpty {
                Text(caption).font(.system(size: 8, weight: .semibold)).foregroundStyle(.gray).offset(y: -r * 0.20)
            }
            Capsule().fill(Color.red)
                .frame(width: r - 8, height: 3)
                .offset(x: (r - 8) / 2)
                .rotationEffect(.degrees(from + (to - from) * min(max(value, 0), 1)))
                .shadow(color: .red.opacity(0.9), radius: 3)
            Circle().fill(chrome).frame(width: 22, height: 22)
            Circle().fill(Color(white: 0.07)).frame(width: 14, height: 14)
        }
        .frame(width: diameter + 18, height: diameter + 18)
        // A dial reads the same way in both languages.
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// The two pods and the screen. The needles sweep once when it appears.
struct DodgeClusterView: View {
    let rpm: Int?
    let speed: Int?
    let coolant: Int?
    let fuel: Int?
    let gear: String
    let rangeText: String

    @State var sweep: Double? = 0

    private var pods: Path {
        Path { p in
            p.move(to: CGPoint(x: 2, y: 104))
            p.addCurve(to: CGPoint(x: 91, y: 4), control1: CGPoint(x: 2, y: 28), control2: CGPoint(x: 52, y: 4))
            p.addCurve(to: CGPoint(x: 181, y: 34), control1: CGPoint(x: 134, y: 4), control2: CGPoint(x: 150, y: 34))
            p.addCurve(to: CGPoint(x: 271, y: 4), control1: CGPoint(x: 212, y: 34), control2: CGPoint(x: 228, y: 4))
            p.addCurve(to: CGPoint(x: 360, y: 104), control1: CGPoint(x: 310, y: 4), control2: CGPoint(x: 360, y: 28))
            p.addCurve(to: CGPoint(x: 271, y: 204), control1: CGPoint(x: 360, y: 180), control2: CGPoint(x: 312, y: 204))
            p.addCurve(to: CGPoint(x: 181, y: 176), control1: CGPoint(x: 224, y: 204), control2: CGPoint(x: 212, y: 176))
            p.addCurve(to: CGPoint(x: 91, y: 204), control1: CGPoint(x: 150, y: 176), control2: CGPoint(x: 138, y: 204))
            p.addCurve(to: CGPoint(x: 2, y: 104), control1: CGPoint(x: 50, y: 204), control2: CGPoint(x: 2, y: 180))
        }
    }

    private var panel: some View {
        ZStack {
            pods.fill(Color(white: 0.045))
            pods.stroke(Color(white: 0.18), lineWidth: 2)
            DodgeDial(labels: ["0", "1", "2", "3", "4", "5", "6", "7"], from: 140, to: 350,
                      value: sweep ?? Double(rpm ?? 0) / 7000, caption: "RPM x1000",
                      small: ("C", "H", coolant.map { Double($0 - 40) / 80 }, "TEMP"))
                .position(x: 90, y: 105)
            DodgeDial(labels: ["0", "40", "80", "120", "160", "200", "220"], from: 190, to: 400,
                      value: sweep ?? Double(speed ?? 0) / 220, caption: "km/h",
                      small: ("E", "F", fuel.map { Double($0) / 100 }, "FUEL"))
                .position(x: 272, y: 105)
            VStack(spacing: 1) {
                Text(speed.map { "\($0)" } ?? "—").font(.system(size: 30, weight: .heavy)).monospacedDigit()
                Text("km/h").font(.system(size: 9)).foregroundStyle(.gray)
                Spacer().frame(height: 6)
                Text(rangeText).font(.system(size: 11, weight: .bold)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.55))
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(gear.isEmpty ? "P R N D" : gear).font(.system(size: 9, weight: .semibold)).foregroundStyle(.gray)
            }
            .foregroundStyle(.white)
            .frame(width: 58, height: 100)
            .background(LinearGradient(colors: [Color(red: 0.36, green: 0.04, blue: 0.06), Color(red: 0.08, green: 0.01, blue: 0.04)],
                                       startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 5))
            .padding(4)
            .background(chrome, in: RoundedRectangle(cornerRadius: 8))
            .position(x: 181, y: 105)
        }
        .frame(width: 362, height: 208)
        .environment(\.layoutDirection, .leftToRight)
    }

    var body: some View {
        // Drawn at one size and scaled to the width of the phone.
        Color.clear
            .aspectRatio(362.0 / 208.0, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    panel.scaleEffect(geo.size.width / 362)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            }
            .onAppear {
                sweep = 0
                withAnimation(.easeInOut(duration: 0.7)) { sweep = 1 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
                    withAnimation(.easeInOut(duration: 0.8)) { sweep = nil }
                }
            }
    }
}

/// The fuel page's gauge in the same style.
struct DodgeFuelDial: View {
    let percent: Int?
    @State var shown = 0.0

    var body: some View {
        DodgeDial(labels: ["E", "¼", "½", "¾", "F"], from: 140, to: 400, value: shown, caption: "FUEL", diameter: 190)
            .overlay(alignment: .bottom) {
                Text(percent.map { "\($0)%" } ?? "—")
                    .font(.system(size: 24, weight: .heavy)).monospacedDigit().foregroundStyle(.white)
                    .padding(.bottom, 44)
            }
            .onAppear { withAnimation(.easeOut(duration: 1.0)) { shown = Double(percent ?? 0) / 100 } }
            .onChange(of: percent) { _, p in withAnimation { shown = Double(p ?? 0) / 100 } }
    }
}
