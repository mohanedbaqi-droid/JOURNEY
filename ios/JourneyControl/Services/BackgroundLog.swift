import CocoaMQTT
import Foundation
import UIKit

/// 2.4.139: background diagnostics. Records when the app goes to the
/// background, wakes, gets location updates, and when its server link comes
/// and goes, so we can see when and why iOS stops it. Lines are kept on disk
/// (they survive the app being killed) and uploaded to
/// journey/<id>/debug/live/app whenever the server link is up; the PC
/// collector saves them next to the boards' logs.
@MainActor
final class BackgroundLog {
    static let shared = BackgroundLog()

    private var lines: [String] = []
    private var unsent: [String] = []
    private let fileURL: URL
    private let unsentKey = "journey.bglog.unsent"
    private let stamp: DateFormatter
    private var lastUploadAt = Date.distantPast
    private var lastAliveAt = Date.distantPast
    private var locationCount = 0
    private var lastLocationLogAt = Date.distantPast

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("background-log.txt")
        stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "HH:mm:ss"
        if let text = try? String(contentsOf: fileURL, encoding: .utf8) {
            lines = Array(text.split(separator: "\n").map(String.init).suffix(800))
        }
        unsent = UserDefaults.standard.stringArray(forKey: unsentKey) ?? []
    }

    /// Callable from any thread.
    nonisolated static func log(_ message: String) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { shared.add(message) }
        } else {
            DispatchQueue.main.async { shared.add(message) }
        }
    }

    private var appState: String {
        switch UIApplication.shared.applicationState {
        case .active: return "fg"
        case .inactive: return "inactive"
        case .background: return "bg"
        @unknown default: return "?"
        }
    }

    private func add(_ message: String) {
        let line = "\(stamp.string(from: Date())) [APP \(appState)] \(message)"
        lines.append(line)
        if lines.count > 800 { lines.removeFirst(lines.count - 800) }
        unsent.append(line)
        if unsent.count > 400 { unsent.removeFirst(unsent.count - 400) }
        UserDefaults.standard.set(unsent, forKey: unsentKey)
        try? lines.joined(separator: "\n").appending("\n").write(to: fileURL, atomically: true, encoding: .utf8)
    }

    /// Location callbacks: one line per 5 minutes with the count since the last line.
    func noteLocation(accuracy: Double) {
        locationCount += 1
        guard Date().timeIntervalSince(lastLocationLogAt) >= 300 else { return }
        lastLocationLogAt = Date()
        add("location updates=\(locationCount) acc=\(Int(accuracy))m")
        locationCount = 0
    }

    /// Called by the 15 s server watchdog. A line every 15 minutes while in the
    /// background: a gap between these lines means iOS suspended the app.
    func noteAlive(connected: Bool) {
        guard UIApplication.shared.applicationState != .active,
              Date().timeIntervalSince(lastAliveAt) >= 300 else { return }
        lastAliveAt = Date()
        add("alive server=\(connected ? "up" : "down") bgTime=\(Int(min(UIApplication.shared.backgroundTimeRemaining, 99999)))s")
    }

    /// Upload unsent lines (at most once a minute, 40 lines per message).
    func upload(using client: CocoaMQTT, deviceID: String, force: Bool = false) {
        guard !unsent.isEmpty, !deviceID.isEmpty else { return }
        guard force || Date().timeIntervalSince(lastUploadAt) >= 60 else { return }
        lastUploadAt = Date()
        let topic = "journey/\(deviceID)/debug/live/app"
        while !unsent.isEmpty {
            let chunk = Array(unsent.prefix(40))
            client.publish(topic, withString: chunk.joined(separator: "\n"), qos: .qos1, retained: false)
            unsent.removeFirst(chunk.count)
        }
        UserDefaults.standard.set(unsent, forKey: unsentKey)
    }

    var text: String { lines.joined(separator: "\n") }
}
