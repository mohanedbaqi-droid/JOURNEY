import Foundation
import Security
#if canImport(WidgetKit)
import WidgetKit
#endif

struct JourneyWidgetSnapshot: Codable, Equatable {
    var demoMode = false
    var deviceID = "journey-esp32s3-01"
    var name = "سيارة جورني"
    var english = false
    var language: String? = nil
    var stateAt: Date? = nil
    var obdAt: Date? = nil
    var bodyAt: Date? = nil
    var healthAt: Date? = nil
    var gpsAt: Date? = nil
    var online = false
    var rpm: Int? = nil
    var speed: Int? = nil
    var coolant: Int? = nil
    var outsideTemp: Int? = nil
    var fuel: Int? = nil
    var battery: Double? = nil
    var locked: Bool? = nil
    var doorOpenMask = 0
    var doorKnownMask = 0
    var lowBeam: Bool? = nil
    var parking: Bool? = nil
    var leftTurn: Bool? = nil
    var rightTurn: Bool? = nil
    var remotePowered: Bool? = nil
    var obdConnected = false
    var espTemperature: Double? = nil
    var espBattery: Double? = nil
    var firmware = ""
    var latitude: Double? = nil
    var longitude: Double? = nil
    var speedUnit = "kmh"
    var temperatureUnit = "c"
    var theme: String? = nil
    var languageCode: String { language ?? (english ? "en" : "ar") }
    func text(_ ar: String, _ en: String) -> String { JourneyI18n.pick(ar, en, code: languageCode) }
    func door(_ bit: Int) -> Bool? { doorKnownMask & bit == 0 ? nil : doorOpenMask & bit != 0 }
    func fresh(_ date: Date?, at now: Date, seconds: Double) -> Bool {
        guard let date else { return false }
        return now.timeIntervalSince(date) >= 0 && now.timeIntervalSince(date) <= seconds
    }
    // 2.4.87: WidgetKit refreshes only every few minutes, so second-level
    // freshness windows blanked the widget even while the iPhone was linked.
    // Keep the last known values (shown with "Last reading") for 5 minutes;
    // only fast-moving engine values (RPM/speed/coolant) expire after 60 s.
    static let staleAfter: Double = 300
    static let liveEngineFor: Double = 60
    /// 2.4.130: slow values (lock, fuel, car battery, doors) stay on the widget
    /// for 12 hours with their "last reading" time instead of turning into "—"
    /// five minutes after the app lost the car.
    static let keepSlowFor: Double = 12 * 3600
    func expired(at now: Date) -> Self {
        if demoMode { return self }
        var s = self
        let keep = Self.staleAfter
        s.online = online && fresh(stateAt, at: now, seconds: keep)
        if !fresh(obdAt, at: now, seconds: Self.keepSlowFor) {
            s.fuel = nil; s.battery = nil
        }
        if !s.online || !fresh(obdAt, at: now, seconds: keep) {
            s.rpm = nil; s.speed = nil; s.coolant = nil; s.obdConnected = false
        } else if !fresh(obdAt, at: now, seconds: Self.liveEngineFor) {
            s.rpm = nil; s.speed = nil; s.coolant = nil
        }
        if !fresh(bodyAt, at: now, seconds: Self.keepSlowFor) {
            s.locked = nil; s.doorKnownMask = 0; s.doorOpenMask = 0
        }
        if !s.online || !fresh(bodyAt, at: now, seconds: keep) {
            s.lowBeam = nil; s.parking = nil; s.leftTurn = nil; s.rightTurn = nil
        }
        if !s.online || !fresh(healthAt, at: now, seconds: keep) { s.espTemperature = nil; s.espBattery = nil }
        if !s.online || !fresh(gpsAt, at: now, seconds: keep) { s.latitude = nil; s.longitude = nil }
        if !s.online { s.remotePowered = nil }
        return s
    }
    private func key(_ value: Bool?) -> String { value.map { $0 ? "1" : "0" } ?? "?" }
    var importantKey: String {
        "\(demoMode)|\(deviceID)|\(online)|\(key(locked))|\(doorKnownMask)|\(doorOpenMask)|\(key(lowBeam))|\(key(parking))|\(key(leftTurn))|\(key(rightTurn))|\((rpm ?? -1) > 0)|\(theme ?? "")"
    }
    // Telemetry changes should request a timeline refresh too; importantKey only
    // covers body and connection events. WidgetKit still controls display timing.
    var telemetryKey: String {
        "\(rpm ?? -1)|\(speed ?? -1)|\(coolant ?? -1)|\(outsideTemp ?? -99)|\(fuel ?? -1)|\(battery ?? -1)|\(espTemperature.map { Int($0.rounded()) } ?? -1)|\(espBattery.map { Int($0.rounded()) } ?? -1)|\(obdConnected)"
    }
}

struct JourneyWidgetCommandStatus: Codable {
    var deviceID: String
    var message: String
    var date: Date
}

private struct JourneyWidgetBridgeAcknowledgement: Codable {
    var snapshotKey: String
    var at: Date
}

private struct JourneyWidgetPendingDemoLock: Codable {
    let locked: Bool
    let token: String
    let at: Date
}

/// No credentials or owner keys are copied into the widget container.
/// Storage priority: shared App Group file, then a signed shared Keychain
/// access group. Both routes keep the data on-device and require entitlements.
enum JourneyWidgetStore {
    static var languageCode: String { read()?.languageCode ?? "ar" }

    static let declaredGroup = "group.com.sayarti.iq"

    /// App Groups this binary was actually signed with. Sideloading tools may
    /// rename the group (SideStore/AltStore append the team ID, e.g.
    /// "group.com.sayarti.iq.ABCDE12345") and list the result in
    /// Info.plist "ALTAppGroups"; otherwise the embedded provisioning profile
    /// says which groups this bundle may use. Works the same in the app and
    /// in the widget extension, each reading its own bundle.
    static let signedGroups: [String] = {
        var groups: [String] = []
        if let alt = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] {
            groups += alt
        }
        if let profile = embeddedProfileEntitlements(),
           let fromProfile = profile["com.apple.security.application-groups"] as? [String] {
            groups += fromProfile
        }
        var seen = Set<String>()
        return groups.filter { !$0.contains("*") && seen.insert($0).inserted }
    }()

    /// The group actually used: the declared name first, then any signed
    /// group derived from it, then any other signed group, keeping the first
    /// one whose container iOS really grants.
    static let resolvedGroup: String? = {
        let derived = signedGroups.filter { $0 != declaredGroup && $0.hasPrefix(declaredGroup) }
        let others = signedGroups.filter { !$0.hasPrefix(declaredGroup) }
        for group in [declaredGroup] + derived + others
        where FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil {
            return group
        }
        return nil
    }()

    static var groupURL: URL? {
        guard let resolvedGroup else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: resolvedGroup)
    }

    /// Entitlements from this bundle's embedded.mobileprovision, if any.
    static func embeddedProfileEntitlements(bundle: Bundle = .main) -> [String: Any]? {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8)),
              start.lowerBound < end.upperBound,
              let plist = try? PropertyListSerialization.propertyList(
                  from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil
              ) as? [String: Any]
        else { return nil }
        return plist["Entitlements"] as? [String: Any]
    }
    static var available: Bool { groupURL != nil || read() != nil }
    static var keychainSnapshotPresent: Bool {
        JourneyWidgetKeychainBridge.read("snapshot") != nil
    }
    /// Confirm that the extension itself read the app's latest saved snapshot.
    /// A successful write from the app alone is not proof of shared access.
    static var extensionAcknowledgedLatestSnapshot: Bool {
        guard let snapshot = read(),
              let data = JourneyWidgetKeychainBridge.read("extension-ack"),
              let acknowledgement = try? JSONDecoder().decode(JourneyWidgetBridgeAcknowledgement.self, from: data),
              acknowledgement.snapshotKey == snapshot.importantKey,
              Date().timeIntervalSince(acknowledgement.at) >= 0,
              Date().timeIntervalSince(acknowledgement.at) <= 600 else { return false }
        return true
    }

    /// The provider's timeline read is more specific than a gallery preview
    /// read; still, iOS chooses when to display that timeline on the Home Screen.
    static var extensionLastTimelineReadAt: Date? {
        guard let snapshot = read(),
              let data = JourneyWidgetKeychainBridge.read("extension-timeline-ack"),
              let acknowledgement = try? JSONDecoder().decode(
                  JourneyWidgetBridgeAcknowledgement.self, from: data
              ),
              acknowledgement.snapshotKey == snapshot.importantKey,
              Date().timeIntervalSince(acknowledgement.at) >= 0,
              Date().timeIntervalSince(acknowledgement.at) < 3600 else { return nil }
        return acknowledgement.at
    }

    static func acknowledgeExtensionRead(_ snapshot: JourneyWidgetSnapshot, timeline: Bool = false) {
        let acknowledgement = JourneyWidgetBridgeAcknowledgement(
            snapshotKey: snapshot.importantKey,
            at: Date()
        )
        if let data = try? JSONEncoder().encode(acknowledgement) {
            _ = JourneyWidgetKeychainBridge.write(
                data, account: timeline ? "extension-timeline-ack" : "extension-ack"
            )
        }
    }

    static var sharingMethod: String {
        if groupURL != nil { return "App Group" }
        if keychainSnapshotPresent { return "Keychain" }
        return "Unavailable"
    }

    /// Run only simulated lock/unlock from a WidgetKit AppIntent, without
    /// launching the app or contacting the ESP. The latest snapshot is read
    /// from the shared Keychain so rapid consecutive taps stay consistent.
    @discardableResult
    static func applyDemoLock(_ locked: Bool) -> Bool {
        guard var snapshot = read(), snapshot.demoMode,
              snapshot.deviceID == "journey-demo" else { return false }
        snapshot.locked = locked
        snapshot.stateAt = Date()
        snapshot.bodyAt = snapshot.stateAt
        // Store a pending state acknowledgement for the host app: iOS app
        // UserDefaults are isolated from the widget extension.
        guard write(snapshot, force: true) else { return false }
        if let data = try? JSONEncoder().encode(
            JourneyWidgetPendingDemoLock(
                locked: locked, token: UUID().uuidString, at: Date()
            )
        ) {
            _ = JourneyWidgetKeychainBridge.write(data, account: "demo-lock-command")
        }
        setStatus(
            deviceID: "journey-demo",
            message: locked ? "DEMO — انقفل تجريبياً" : "DEMO — انفتح تجريبياً"
        )
        return true
    }

    /// When the containing app is opened after an AppIntent action, replay
    /// exactly once into its isolated @AppStorage demo state. This avoids the
    /// next app-launch sync undoing a widget lock/unlock command.
    static func reconcilePendingDemoLock() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "journey.demo.enabled"),
              let data = JourneyWidgetKeychainBridge.read("demo-lock-command"),
              let command = try? JSONDecoder().decode(
                  JourneyWidgetPendingDemoLock.self, from: data
              ),
              command.token != defaults.string(forKey: "journey.demo.widgetLastToken"),
              Date().timeIntervalSince(command.at) >= 0,
              Date().timeIntervalSince(command.at) <= 86400
        else { return }

        defaults.set(command.locked, forKey: "journey.demo.locked")
        defaults.set(command.token, forKey: "journey.demo.widgetLastToken")
    }

    static func read() -> JourneyWidgetSnapshot? {
        if let url = groupURL?.appendingPathComponent("vehicle.json"),
           let data = try? Data(contentsOf: url),
           let snapshot = try? JSONDecoder().decode(JourneyWidgetSnapshot.self, from: data) {
            return snapshot
        }
        guard let data = JourneyWidgetKeychainBridge.read("snapshot") else { return nil }
        return try? JSONDecoder().decode(JourneyWidgetSnapshot.self, from: data)
    }

    @discardableResult static func write(_ snapshot: JourneyWidgetSnapshot, force: Bool = false) -> Bool {
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        let previous = read()
        var groupSaved = false
        if let url = groupURL?.appendingPathComponent("vehicle.json") {
            if previous != snapshot || !(FileManager.default.fileExists(atPath: url.path)) {
                groupSaved = (try? data.write(to: url, options: .atomic)) != nil
            } else {
                groupSaved = true
            }
        }

        // Write the same telemetry into the Keychain fallback, independent of
        // whether App Group sharing works. The extension can read the bridge
        // only when SideStore signs both targets with a matching entitlement.
        let keychainSaved: Bool
        if previous != snapshot || force || !keychainSnapshotPresent {
            keychainSaved = JourneyWidgetKeychainBridge.write(data, account: "snapshot")
        } else {
            keychainSaved = true
        }
        guard groupSaved || keychainSaved else { return false }

        let last: Double
        if let reloadURL = groupURL?.appendingPathComponent("reload-date") {
            last = (try? String(contentsOf: reloadURL, encoding: .utf8)).flatMap(Double.init) ?? 0
        } else {
            last = UserDefaults.standard.double(forKey: "journey.widget.lastReload")
        }

        let elapsed = Date().timeIntervalSince1970 - last
        let importantChanged = previous?.importantKey != snapshot.importantKey
        let telemetryChanged = previous?.telemetryKey != snapshot.telemetryKey
        // Immediate body/lock/connection refresh; coalesce fast sensor changes
        // to avoid exhausting the WidgetKit reload budget.
        if force || importantChanged || (telemetryChanged && elapsed >= 15) || elapsed > 60 {
            let now = Date().timeIntervalSince1970
            if let reloadURL = groupURL?.appendingPathComponent("reload-date") {
                try? String(now).write(to: reloadURL, atomically: true, encoding: .utf8)
            } else {
                UserDefaults.standard.set(now, forKey: "journey.widget.lastReload")
            }
            #if canImport(WidgetKit)
            WidgetCenter.shared.reloadTimelines(ofKind: "JourneyHomeWidgetV2")
            #endif
        }
        return true
    }

    static func setStatus(deviceID: String, message: String) {
        guard let data = try? JSONEncoder().encode(
            JourneyWidgetCommandStatus(deviceID: deviceID, message: message, date: Date())
        ) else { return }
        if let url = groupURL?.appendingPathComponent("command.json") {
            try? data.write(to: url, options: .atomic)
        }
        _ = JourneyWidgetKeychainBridge.write(data, account: "command")
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: "JourneyHomeWidgetV2")
        #endif
    }

    static func status(deviceID: String, at now: Date) -> String? {
        let data: Data?
        if let url = groupURL?.appendingPathComponent("command.json") {
            data = (try? Data(contentsOf: url)) ??
                JourneyWidgetKeychainBridge.read("command")
        } else {
            data = JourneyWidgetKeychainBridge.read("command")
        }
        guard let data,
              let status = try? JSONDecoder().decode(JourneyWidgetCommandStatus.self, from: data),
              status.deviceID == deviceID,
              now.timeIntervalSince(status.date) >= 0,
              now.timeIntervalSince(status.date) < 30 else { return nil }
        return status.message
    }
}

/// The app and extension use exactly the same Keychain service and account.
/// The bridge never shares MQTT passwords, phone identities, or commands.
/// An access group is taken from the *effective signed entitlements*, since
/// SideStore can replace the build-time Team ID during free-account signing.
private enum JourneyWidgetKeychainBridge {
    private static let service = "com.sayarti.iq.widget.snapshot.v1"
    private static let bridgeSuffix = ".com.sayarti.iq.widgetbridge"

    private static let preferredAccessGroup: String? = {
        // On iOS the SecTask entitlement-inspection APIs are unavailable.
        // Ask Keychain for the access group of our own default-group probe.
        // This yields the signing Team ID even when SideStore replaces the
        // build Team ID during free-account provisioning.
        let probeAccount = "bridge-group-discovery"
        var probe = query(probeAccount, accessGroup: nil)
        probe[kSecValueData as String] = Data("journey".utf8)
        probe[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addResult = SecItemAdd(probe as CFDictionary, nil)
        guard addResult == errSecSuccess || addResult == errSecDuplicateItem else { return nil }

        var lookup = query(probeAccount, accessGroup: nil)
        lookup[kSecReturnAttributes as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess,
              let attributes = result as? [String: Any],
              let defaultGroup = attributes[kSecAttrAccessGroup as String] as? String,
              let team = defaultGroup.split(separator: ".").first,
              team.count >= 8,
              !defaultGroup.hasPrefix("group.") else { return nil }
        return String(team) + bridgeSuffix
    }()

    private static func query(_ account: String, accessGroup: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }

    private static var candidates: [String?] {
        // First try the explicit group common to the two targets; if it was
        // stripped during re-signing, the default group may still be common
        // when SideStore uses the main profile for both.
        preferredAccessGroup.map { [$0, nil] } ?? [nil]
    }

    static func read(_ account: String) -> Data? {
        for accessGroup in candidates {
            var request = query(account, accessGroup: accessGroup)
            request[kSecReturnData as String] = true
            request[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            if SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
               let data = result as? Data {
                return data
            }
        }
        return nil
    }

    @discardableResult static func write(_ data: Data, account: String) -> Bool {
        for accessGroup in candidates {
            let base = query(account, accessGroup: accessGroup)
            let update: [String: Any] = [kSecValueData as String: data]
            if SecItemUpdate(base as CFDictionary, update as CFDictionary) == errSecSuccess {
                return true
            }
            var add = base
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let result = SecItemAdd(add as CFDictionary, nil)
            if result == errSecSuccess { return true }
            if result == errSecDuplicateItem &&
               SecItemUpdate(base as CFDictionary, update as CFDictionary) == errSecSuccess {
                return true
            }
        }
        return false
    }
}
