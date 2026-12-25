import Foundation

/// 2.4.196: languages beyond Arabic and English. The English text is the key in
/// i18n.json; {0}, {1}… stand for values inside a sentence. A missing
/// translation falls back to English.
enum JourneyI18n {
    private static let order = ["ckb", "fa", "tr", "es", "de", "fr"]
    static var code: String {
        UserDefaults.standard.string(forKey: "journey.settings.language") ?? "ar"
    }
    static func isRTL(_ code: String) -> Bool { code == "ar" || code == "ckb" || code == "fa" }

    private static let table: [String: [String]] = {
        guard let url = Bundle.main.url(forResource: "i18n", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let value = try? JSONDecoder().decode([String: [String]].self, from: data) else { return [:] }
        return value
    }()

    private static let patterns: [(NSRegularExpression, [String])] = table
        .filter { $0.key.contains("{0}") }
        .sorted { $0.key.count > $1.key.count }
        .compactMap { key, value in
            var pattern = NSRegularExpression.escapedPattern(for: key)
            for n in 0..<8 {
                pattern = pattern.replacingOccurrences(of: NSRegularExpression.escapedPattern(for: "{\(n)}"), with: "(.*?)")
            }
            guard let regex = try? NSRegularExpression(pattern: "^" + pattern + "$", options: [.dotMatchesLineSeparators])
            else { return nil }
            return (regex, [key] + value)
        }

    static func tr(_ english: String) -> String {
        guard let index = order.firstIndex(of: code) else { return english }
        if let exact = table[english], index < exact.count, !exact[index].isEmpty { return exact[index] }
        let text = english as NSString
        for (regex, row) in patterns {
            guard let match = regex.firstMatch(in: english, range: NSRange(location: 0, length: text.length)),
                  index + 1 < row.count, !row[index + 1].isEmpty else { continue }
            let key = row[0] as NSString
            var result = row[index + 1]
            // Capture groups follow the order of the placeholders in the English key.
            let slots = (0..<8).compactMap { n -> (Int, Int)? in
                let range = key.range(of: "{\(n)}")
                return range.location == NSNotFound ? nil : (range.location, n)
            }.sorted { $0.0 < $1.0 }
            for (group, slot) in slots.enumerated() where group + 1 < match.numberOfRanges {
                result = result.replacingOccurrences(of: "{\(slot.1)}", with: text.substring(with: match.range(at: group + 1)))
            }
            return result
        }
        return english
    }
}
