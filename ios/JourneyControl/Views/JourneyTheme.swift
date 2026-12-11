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

/// The moving "drop of water" under the selected tab. Native Liquid Glass on
/// iOS 26 (interactive, so it reacts to touch); frosted material on iOS 18.
/// When Home is selected the centre circle is the indicator, so the droplet
/// fades out unless the user is dragging it.
struct LiquidTabDroplet: View {
    var highlighted: Bool

    var body: some View {
        Group {
            if #available(iOS 26.0, *) {
                Capsule()
                    .fill(Color.clear)
                    .glassEffect(.regular.tint(Color.cyan.opacity(0.18)).interactive(), in: Capsule())
            } else {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().fill(Color.cyan.opacity(0.14)))
                    .overlay(
                        Capsule().stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.55), Color.white.opacity(0.08)],
                                startPoint: .top, endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                    )
            }
        }
        .shadow(color: Color.cyan.opacity(0.22), radius: 10, y: 2)
        .opacity(highlighted ? 1 : 0)
        .animation(.easeInOut(duration: 0.2), value: highlighted)
    }
}
