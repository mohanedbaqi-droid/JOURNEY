import SwiftUI
import UIKit

enum JourneyTheme {
    static let ink = Color(uiColor: .label)
    static let surface = Color(uiColor: .systemBackground)
    static let accent = Color(uiColor: UIColor { traits in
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
                    .regular.tint(Color.cyan.opacity(selected ? 0.80 : 0.22)).interactive(),
                    in: Circle()
                )
                .shadow(color: .cyan.opacity(selected ? 0.40 : 0.0), radius: 12, y: 2)
        } else {
            self
                .background(selected ? Color.cyan.opacity(0.92) : Color.cyan.opacity(0.14), in: Circle())
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().stroke(Color.white.opacity(selected ? 0.55 : 0.25), lineWidth: 1))
                .shadow(color: .cyan.opacity(selected ? 0.45 : 0.0), radius: 10, y: 2)
        }
    }
}
