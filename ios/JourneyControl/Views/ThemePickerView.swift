import SwiftUI

// 2.4.255: the themes as pictures on their own page. The pop-up menu had grown
// too long to scroll and showed nothing of what a theme looks like.

struct ThemePickerView: View {
    @AppStorage(HomeTheme.key) private var name = HomeTheme.classic.rawValue
    @AppStorage(ThemeAppIcon.settingKey) private var iconFollows = true

    var body: some View {
        let theme = (HomeTheme(rawValue: name) ?? .classic).resolved
        ScrollView {
            Toggle(JL("أيقونة التطبيق بلون الثيم", "App icon in the theme's colour"), isOn: $iconFollows)
                .padding(.horizontal, 18).padding(.top, 10)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 14) {
                ForEach(HomeTheme.allCases) { item in
                    Button { name = item.rawValue } label: {
                        ThemeTile(item: item, chosen: item.rawValue == name)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .background { ThemedHomeBackground(theme: theme) }
        // Changed once on the way out, because iOS announces every change.
        .onDisappear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { ThemeAppIcon.apply() }
        }
        .navigationTitle(JL("ثيم التطبيق", "App theme"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ThemeTile: View {
    let item: HomeTheme
    let chosen: Bool

    var body: some View {
        // Automatic is drawn as whichever theme it means right now.
        let theme = item.resolved
        let accent = theme.accentColor ?? .cyan
        let card = theme.cardColor ?? Color.gray.opacity(0.22)
        let shape = RoundedRectangle(cornerRadius: min(theme.cornerRadius * 0.45, 14))
        VStack(spacing: 6) {
            ZStack {
                ThemedHomeBackground(theme: theme)
                    .frame(width: 300, height: 450)
                    .scaleEffect(0.34)
                    .frame(width: 102, height: 153)
                VStack(spacing: 8) {
                    Capsule().fill(accent).frame(width: 44, height: 5)
                    Image(systemName: theme == .cluster ? "gauge.with.dots.needle.67percent" : "car.side.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(accent)
                        .frame(width: 84, height: 62)
                        .background(card, in: shape)
                        .overlay(shape.stroke(theme.edge, lineWidth: theme.edgeWidth))
                    HStack(spacing: 7) {
                        ForEach(["lock.fill", "lock.open.fill", "power"], id: \.self) { icon in
                            Image(systemName: icon).font(.system(size: 9, weight: .bold)).foregroundStyle(accent)
                                .frame(width: 23, height: 23)
                                .background(card, in: Circle())
                                .overlay(Circle().stroke(accent.opacity(0.6), lineWidth: 1))
                        }
                    }
                    Capsule().fill(accent.opacity(0.35)).frame(width: 74, height: 9)
                }
            }
            .frame(width: 102, height: 153)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(chosen ? accent : Color.gray.opacity(0.35), lineWidth: chosen ? 3 : 1))
            .overlay(alignment: .topTrailing) {
                if chosen {
                    Image(systemName: "checkmark.circle.fill").font(.title3)
                        .foregroundStyle(.white, accent).padding(5)
                }
            }
            .environment(\.colorScheme, theme.scheme ?? .dark)
            .environment(\.layoutDirection, .leftToRight)
            Text(item == .auto ? JL("تلقائي", "Automatic") : item.title)
                .font(.caption2.weight(chosen ? .bold : .regular))
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(.primary)
        }
    }
}
