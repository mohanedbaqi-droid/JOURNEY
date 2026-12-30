import UIKit

// 2.4.256: the icon on the home screen takes the theme's colours. There is one
// set in the asset catalogue for each theme; the classic look keeps the first.
@MainActor
enum ThemeAppIcon {
    static let settingKey = "journey.settings.iconFollowsTheme"

    static func apply() {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        let follows = UserDefaults.standard.object(forKey: settingKey) == nil || UserDefaults.standard.bool(forKey: settingKey)
        let chosen = HomeTheme(rawValue: UserDefaults.standard.string(forKey: HomeTheme.key) ?? "") ?? .classic
        var name: String?
        if follows {
            switch chosen {
            // Automatic changes by the hour; an icon that did too would keep interrupting.
            case .classic, .auto: name = nil
            case .map: name = "AppIcon-sport"
            default: name = "AppIcon-\(chosen.rawValue)"
            }
        }
        guard UIApplication.shared.alternateIconName != name else { return }
        UIApplication.shared.setAlternateIconName(name)
    }
}
