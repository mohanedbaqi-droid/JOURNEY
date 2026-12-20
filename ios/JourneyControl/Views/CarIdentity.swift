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

/// A car that has no photo yet: a clean silhouette with its plate and name.
struct GenericCarView: View {
    let state: VehicleState
    let profile: DeviceProfile

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "car.fill")
                .resizable()
                .scaledToFit()
                .frame(height: 130)
                .foregroundStyle(LinearGradient(colors: [.white.opacity(0.95), .gray.opacity(0.6)], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.4), radius: 10, y: 6)
            IraqPlateView(text: profile.plate).frame(width: 170, height: 40)
            let title = [profile.make, profile.model].filter { !$0.isEmpty }.joined(separator: " ")
            if !title.isEmpty { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
            HStack(spacing: 14) {
                if let t = LastTemps.outside(state) { Label("\(t)°", systemImage: "thermometer.sun.fill").foregroundStyle(.yellow) }
                if let c = LastTemps.cabin(state) { Label("\(Int(c.rounded()))°", systemImage: "car.fill").foregroundStyle(.orange) }
            }
            .font(.caption.bold())
        }
        .frame(maxWidth: .infinity)
        .aspectRatio(1794.0 / 1165.0, contentMode: .fit)
    }
}
