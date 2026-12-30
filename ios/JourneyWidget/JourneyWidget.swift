import AppIntents
import SwiftUI
import WidgetKit

private struct JourneyWidgetEntry: TimelineEntry {
    let date: Date
    let vehicle: JourneyWidgetSnapshot
    let message: String?
    let sharingAvailable: Bool
}
private struct JourneyWidgetProvider: TimelineProvider {
    // Capture whether storage was readable alongside the exact snapshot used
    // for the timeline. Do not recompute access in each future entry.
    func entry(_ date: Date, _ snapshot: JourneyWidgetSnapshot, shared: Bool) -> JourneyWidgetEntry {
        JourneyWidgetEntry(
            date: date,
            vehicle: snapshot.expired(at: date),
            message: JourneyWidgetStore.status(deviceID: snapshot.deviceID, at: date),
            sharingAvailable: shared
        )
    }

    func placeholder(in context: Context) -> JourneyWidgetEntry {
        entry(Date(), JourneyWidgetSnapshot(), shared: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (JourneyWidgetEntry) -> Void) {
        let stored = JourneyWidgetStore.read()
        if let stored { JourneyWidgetStore.acknowledgeExtensionRead(stored) }
        completion(entry(Date(), stored ?? JourneyWidgetSnapshot(), shared: stored != nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<JourneyWidgetEntry>) -> Void) {
        let now = Date()
        // Each WidgetKit refresh reads the current Keychain/App Group data.
        // WidgetKit may postpone refreshes; reloadTimelines is a hint, not
        // a real-time channel. ActivityKit provides faster Lock Screen updates.
        let stored = JourneyWidgetStore.read()
        if let stored { JourneyWidgetStore.acknowledgeExtensionRead(stored, timeline: true) }
        let snapshot = stored ?? JourneyWidgetSnapshot()
        let deadlines = snapshot.demoMode
            ? [(Date?, Double)]()
            : [(snapshot.obdAt, JourneyWidgetSnapshot.liveEngineFor + 0.1),
               (snapshot.obdAt, JourneyWidgetSnapshot.staleAfter + 0.1),
               (snapshot.bodyAt, JourneyWidgetSnapshot.staleAfter + 0.1),
               (snapshot.healthAt, JourneyWidgetSnapshot.staleAfter + 0.1),
               (snapshot.gpsAt, JourneyWidgetSnapshot.staleAfter + 0.1),
               (snapshot.stateAt, JourneyWidgetSnapshot.staleAfter + 0.1)]
        let candidates = [now] + deadlines.compactMap { date, lifetime -> Date? in
            guard let date, date <= now else { return nil }
            let expiry = date.addingTimeInterval(lifetime)
            return expiry > now ? expiry : nil
        }
        // Always include a second entry to expire real telemetry even when
        // an iOS refresh is delayed, but keep demo snapshots unchanged.
        let refreshIn = 300.0
        let datesToShow = candidates + [now.addingTimeInterval(30.1)]
        var seen = Set<Int64>()
        let dates = datesToShow.sorted().filter {
            seen.insert(Int64($0.timeIntervalSince1970 * 1_000)).inserted
        }
        completion(Timeline(
            entries: dates.map { entry($0, snapshot, shared: stored != nil) },
            policy: .after(now.addingTimeInterval(refreshIn))
        ))
    }
}
private struct JourneyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: JourneyWidgetEntry
    private var s: JourneyWidgetSnapshot { entry.vehicle }
    private var look: JourneyThemeLook? { JourneyThemeLook.named(s.theme) }
    private var accent: Color { look?.accent ?? .cyan }
    private var ink: Color { look?.ink ?? .white }
    private var sharingAvailable: Bool { entry.sharingAvailable }
    private func t(_ ar: String, _ en: String) -> String { s.text(ar, en) }
    private func flag(_ value: Bool?, _ yes: String, _ no: String) -> String { value.map { $0 ? yes : no } ?? "—" }
    private func integer(_ value: Int?) -> String { value.map(String.init) ?? "—" }
    private func decimal(_ value: Double?) -> String { value.flatMap { $0.isFinite ? String(format: "%.1f", $0) : nil } ?? "—" }
    private var temperature: String { (s.coolant ?? s.outsideTemp).map { s.temperatureUnit == "f" ? String(Int(Double($0) * 1.8 + 32)) + "°F" : "\($0)°C" } ?? "—" }
    private var temperatureLabel: String { s.coolant != nil ? t("حرارة المحرك", "Coolant") : t("حرارة الجو", "Outside") }
    private var speed: String { let v = s.speed ?? 0; return s.speedUnit == "mph" ? String(Int(Double(v) * 0.621371)) + " mph" : "\(v) km/h" }
    var body: some View {
        Group {
            if !sharingAvailable {
                unavailable
            } else {
            switch family {
            case .systemLarge: large
            case .systemSmall: small
            case .accessoryCircular: circular
            case .accessoryInline: Label(inlineText, systemImage: lockIcon)
            case .accessoryRectangular: rectangular
            default: medium
            }
            }
        }
        .foregroundStyle(ink)
        .environment(\.layoutDirection, JourneyI18n.isRTL(s.languageCode) ? .rightToLeft : .leftToRight)
        .containerBackground(for: .widget) { LinearGradient(colors: look.map { [$0.top, $0.bottom] } ?? [Color(red: 0.02, green: 0.07, blue: 0.11), Color(red: 0.03, green: 0.17, blue: 0.21), .black], startPoint: .topLeading, endPoint: .bottomTrailing) }
        .widgetURL(URL(string: "journeycontrol://widget/open"))
    }
    // A real, readable offline view independent of App Group data or BLE.
    // Do not expose nonfunctional vehicle-control buttons when sharing is absent.
    private var unavailable: some View {
        VStack(spacing: 7) {
            Image(systemName: "car.side.fill")
                .font(.system(size: family == .systemSmall ? 20 : 27))
                .foregroundStyle(accent)
            Text("SAYARTI IQ").font(.system(size: 15, weight: .bold))
            Text(t("بانتظار تحديث بيانات السيارة", "Waiting for widget data")).font(.system(size: 11, weight: .semibold))
            if family != .systemSmall {
                Text(t("افتح Sayarti IQ وحدّث الويدجت. إذا ظهرت علامة مشاركة Keychain الخضراء بالتطبيق وبقي هذا العرض، احذف الويدجت من الشاشة وأضفه من جديد.", "Refresh from Sayarti IQ. If the Keychain sharing check is green but this view stays, remove and re-add the widget from your Home Screen."))
                    .font(.system(size: 10))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(ink.opacity(0.75))
            }
            HStack(spacing: 5) {
                fallbackLink("lock", icon: "lock.fill", label: t("قفل", "Lock"))
                fallbackLink("unlock", icon: "lock.open.fill", label: t("فتح", "Unlock"))
                fallbackLink("start", icon: "faceid", label: t("تشغيل", "Start"))
            }
            if family != .systemSmall {
                Text(t("الأزرار تفتح التطبيق للتأكيد؛ التشغيل يحتاج Face ID.", "Buttons open the app; engine start requires Face ID."))
                    .font(.system(size: 9))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(ink.opacity(0.65))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(6)
    }
    private func fallbackLink(_ path: String, icon: String, label: String) -> some View {
        Link(destination: URL(string: "journeycontrol://widget/\(path)")!) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                Text(label).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
        }
    }
    private var header: some View {
        HStack(spacing: 5) {
            VStack(alignment: .leading, spacing: 1) { Text("SAYARTI IQ").font(.system(size: 14, weight: .bold)); Text(s.name).font(.system(size: 10)).lineLimit(1) }
            Spacer(minLength: 2)
            Text(s.demoMode ? "DEMO" : (s.online ? t("متصل", "Live") : t("غير متصل", "Offline"))).font(.system(size: 9, weight: .bold)).foregroundStyle(s.demoMode ? .orange : (s.online ? accent : .gray))
            Link(destination: URL(string: "journeycontrol://widget/open")!) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13))
                    .foregroundStyle(accent)
            }
        }
    }
    private var footer: some View {
        VStack(spacing: 2) {
            if let message = entry.message { Text(message).font(.system(size: 9)).foregroundStyle(accent).lineLimit(2) }
            HStack(spacing: 3) {
                Text(t("آخر قراءة", "Last reading"))
                if let date = s.stateAt { Text(date, style: .time) } else { Text("—") }
                Spacer(minLength: 0)
                if !sharingAvailable { Text(t("المشاركة غير متاحة", "Sharing unavailable")) }
            }.font(.system(size: 8)).foregroundStyle(ink.opacity(0.55))
        }
    }
    private var actions: some View {
        HStack(spacing: 5) {
            if s.demoMode {
                // AppIntents execute the simulated command inside the
                // extension, without opening the containing app.
                Button(intent: JourneyLockIntent(deviceID: s.deviceID)) {
                    action("lock.fill", t("قفل", "Lock"), accent)
                }
                Button(intent: JourneyUnlockIntent(deviceID: s.deviceID)) {
                    action("lock.open.fill", t("فتح", "Unlock"), accent)
                }
            } else {
                // LiveActivityIntent is implemented by the enrolled app process,
                // reusing its authenticated BLE/MQTT transport without a deep link.
                // If iOS cannot launch the app intent, no command is issued.
                Button(intent: JourneyActivityLockIntent(deviceID: s.deviceID)) {
                    action("lock.fill", t("قفل", "Lock"), accent)
                }
                Button(intent: JourneyActivityUnlockIntent(deviceID: s.deviceID)) {
                    action("lock.open.fill", t("فتح", "Unlock"), accent)
                }
            }
            Link(destination: URL(string: "journeycontrol://widget/start")!) {
                action("faceid", t("تشغيل", "Start"), .orange)
            }
        }.buttonStyle(.plain).disabled(s.deviceID.isEmpty)
    }
    private func action(_ icon: String, _ title: String, _ tint: Color) -> some View {
        HStack(spacing: 3) { Image(systemName: icon); Text(title).lineLimit(1).minimumScaleFactor(0.7) }
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
            .frame(maxWidth: .infinity).frame(height: 29)
            .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 9))
    }
    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(value).font(.system(size: 13, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7); Text(title).font(.system(size: 9)).foregroundStyle(ink.opacity(0.55)) }.frame(maxWidth: .infinity, alignment: .leading)
    }
    // 2.4.130: lock state, fuel and car battery first; RPM only while running.
    private var lockIcon: String { s.locked == true ? "lock.fill" : (s.locked == false ? "lock.open.fill" : "car.fill") }
    private var lockText: String { flag(s.locked, t("مقفولة", "Locked"), t("مفتوحة", "Unlocked")) }
    private var inlineText: String {
        var parts = [lockText]
        if let f = s.fuel { parts.append(t("بانزين", "Fuel") + " \(f)%") }
        if let b = s.battery { parts.append(decimal(b) + "V") }
        return parts.joined(separator: " · ")
    }
    private var circular: some View {
        Gauge(value: Double(s.fuel ?? 0), in: 0...100) {
            Image(systemName: "fuelpump.fill")
        } currentValueLabel: {
            Image(systemName: lockIcon)
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
    }
    private var fuelBatteryLine: String {
        let fuel: String = s.fuel.map { "\($0)%" } ?? "—"
        let battery: String = s.battery.map { decimal($0) + "V" } ?? "—"
        return t("بانزين ", "Fuel ") + fuel + " · " + battery
    }
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) { Image(systemName: lockIcon); Text(lockText).bold() }
            Text(fuelBatteryLine)
            if let rpm = s.rpm, rpm > 0 { Text(t("شغالة ", "Running ") + "\(rpm) RPM") }
            else if let date = s.stateAt { Text(date, style: .relative).foregroundStyle(.secondary) }
        }
        .font(.system(size: 12))
    }
    private var lockBadge: some View {
        HStack(spacing: 4) {
            Image(systemName: lockIcon)
            Text(lockText).lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(s.locked == false ? Color.orange : accent)
    }
    private var small: some View {
        VStack(spacing: 4) {
            header
            Spacer(minLength: 0)
            lockBadge.frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                if let rpm = s.rpm, rpm > 0 { metric("RPM", integer(rpm)) } else { metric(t("بنزين", "Fuel"), s.fuel.map { "\($0)%" } ?? "—") }
                metric(t("البطارية", "Battery"), s.battery.map { decimal($0) + "V" } ?? "—")
            }
            Spacer(minLength: 0)
            actions
            footer
        }
    }
    private var medium: some View {
        VStack(spacing: 5) {
            header
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 5) {
                    lockBadge
                    HStack { metric(t("بنزين", "Fuel"), s.fuel.map { "\($0)%" } ?? "—"); metric(t("البطارية", "Battery"), s.battery.map { decimal($0) + "V" } ?? "—") }
                    HStack { metric("RPM", integer(s.rpm ?? 0)); metric(t("سرعة", "Speed"), speed) }
                }
                JourneyWidgetCar(s: s).frame(width: 135)
            }.frame(maxHeight: .infinity)
            actions; footer
        }
    }
    private var large: some View {
        VStack(spacing: 6) {
            header
            HStack(spacing: 8) {
                JourneyWidgetCar(s: s).frame(width: 154)
                VStack(alignment: .leading, spacing: 5) {
                    engineRow
                    row(t("القفل", "Locks"), flag(s.locked, t("مقفلة", "Locked"), t("مفتوحة", "Unlocked")))
                    row(t("طاقة الريموت", "Remote power"), flag(s.remotePowered, t("شغال", "On"), t("طافي", "Off")))
                    row("OBD", s.obdConnected ? t("متصل", "Connected") : "—")
                }
            }.frame(height: 80)
            HStack { metric("RPM", integer(s.rpm ?? 0)); metric(t("السرعة", "Speed"), speed); metric(temperatureLabel, temperature) }
            HStack { metric(t("البنزين", "Fuel"), s.fuel.map { "\($0)%" } ?? "—"); metric(t("بطارية السيارة", "Vehicle battery"), s.battery.map { decimal($0) + " V" } ?? "—"); metric(t("حرارة البورد", "Board temperature"), s.espTemperature.map { decimal($0) + "°C" } ?? "—") }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 4) {
                door(t("باب السائق", "Driver door"), 2); door(t("باب الراكب", "Passenger door"), 4)
                door(t("خلف السائق", "Rear driver"), 8); door(t("خلف الراكب", "Rear passenger"), 16)
                door(t("الصندوق", "Liftgate"), 64)
                door(t("البنيد", "Hood"), 32)
                row(t("بطارية البورد", "Board battery"), s.espBattery.map { decimal($0) + "%" } ?? "—")
                lightRow(t("الواطي", "Low beam"), s.lowBeam, "headlight.low.beam.fill", on: t("شغال", "On"), off: t("طافي", "Off"), color: .green)
                lightRow(t("السكن", "Parking lights"), s.parking, "parkinglight.fill", on: t("شغال", "On"), off: t("طافي", "Off"), color: .green)
                lightRow(t("إشارة يسار", "Left signal"), s.leftTurn, "arrow.left.circle.fill", on: t("شغالة", "On"), off: t("طافية", "Off"), color: .yellow)
                lightRow(t("إشارة يمين", "Right signal"), s.rightTurn, "arrow.right.circle.fill", on: t("شغالة", "On"), off: t("طافية", "Off"), color: .yellow)
            }
            HStack { Text(s.latitude.flatMap { lat in s.longitude.map { String(format: "GPS %.4f, %.4f", lat, $0) } } ?? t("GPS غير متاح", "GPS unavailable")); Spacer(); Text(s.firmware.isEmpty ? "Board —" : "Board " + s.firmware) }.font(.system(size: 8)).foregroundStyle(ink.opacity(0.6)).lineLimit(1)
            actions; footer
        }
    }
    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 3) { Text(label).foregroundStyle(ink.opacity(0.65)); Spacer(minLength: 1); Text(value).foregroundStyle(accent) }.font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.7)
    }
    /// 2.4.159: symbol + word for lights and turn signals; unknown stays "—".
    private func lightRow(_ label: String, _ value: Bool?, _ symbol: String, on: String, off: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Text(label).foregroundStyle(ink.opacity(0.65))
            Spacer(minLength: 1)
            if let v = value {
                Image(systemName: symbol).foregroundStyle(v ? color : Color.gray)
                Text(v ? on : off).foregroundStyle(v ? color : Color.gray)
            } else {
                Text("—").foregroundStyle(accent)
            }
        }.font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.7)
    }
    /// 2.4.158: engine symbol with "off" / "running"; no RPM reading counts as off.
    private var engineRow: some View {
        let running = (s.rpm ?? 0) > 0
        return HStack(spacing: 3) {
            Text(t("المحرك", "Engine")).foregroundStyle(ink.opacity(0.65))
            Spacer(minLength: 1)
            Image(systemName: running ? "engine.combustion.fill" : "engine.combustion").foregroundStyle(running ? Color.green : Color.gray)
            Text(running ? t("شغال", "Running") : t("طافي", "Off")).foregroundStyle(running ? Color.green : Color.gray)
        }.font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.7)
    }
    /// 2.4.157: a closed-door or open-door symbol instead of a plain word.
    /// Unknown state (no CAN module yet) stays "—" so a door is never reported
    /// closed when the car cannot actually tell.
    private func door(_ label: String, _ bit: Int) -> some View {
        let state = s.door(bit)
        let base = bit == 64 ? "door.garage" : (bit == 32 ? "door.french" : "door.left.hand")
        return HStack(spacing: 3) {
            Text(label).foregroundStyle(ink.opacity(0.65))
            Spacer(minLength: 1)
            if let open = state {
                Image(systemName: base + (open ? ".open" : ".closed")).foregroundStyle(open ? Color.orange : accent)
                Text(open ? t("مفتوح", "Open") : t("مغلق", "Closed")).foregroundStyle(open ? Color.orange : accent)
            } else {
                Text("—").foregroundStyle(accent)
            }
        }.font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.7)
    }
}
private struct JourneyWidgetCar: View {
    let s: JourneyWidgetSnapshot
    private var openCount: Int {
        [2, 4, 8, 16, 32, 64].filter { s.door($0) == true }.count
    }

    var body: some View {
        // The old widget decoded thirteen 1920x1200 transparent PNGs at once.
        // Decompressed, those layers can exceed WidgetKit's memory budget and
        // leave large widgets stuck at their generic placeholder.
        // Render the already-approved JOURNEY body art once; use tiny vector
        // badges for dynamic door/light states rather than more full-res PNGs.
        Image("JourneyLayerBody")
            .resizable()
            .scaledToFit()
            .overlay(alignment: .topTrailing) {
                if openCount > 0 {
                    Label("\(openCount)", systemImage: "door.left.hand.open")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.orange)
                        .padding(4)
                        .background(.black.opacity(0.88), in: Capsule())
                }
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 4) {
                    if s.lowBeam == true {
                        Image(systemName: "light.beacon.max.fill")
                            .foregroundStyle(JourneyThemeLook.named(s.theme)?.accent ?? .cyan)
                    }
                    if s.leftTurn == true {
                        Image(systemName: "arrow.turn.up.left")
                            .foregroundStyle(.orange)
                    }
                    if s.rightTurn == true {
                        Image(systemName: "arrow.turn.up.right")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.system(size: 10, weight: .bold))
                .padding(3)
                .background(.black.opacity(0.75), in: Capsule())
            }
            .accessibilityLabel(s.demoMode ? "SAYARTI IQ DEMO" : "Sayarti IQ")
    }
}
struct JourneyHomeWidget: Widget {
    let kind = "JourneyHomeWidgetV2"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: JourneyWidgetProvider()) { JourneyWidgetView(entry: $0) }
            .configurationDisplayName("Sayarti IQ — Updated")
            .description("بيانات السيارة وأزرار الفتح والقفل والتشغيل مع Face ID.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
@main struct JourneyWidgetBundle: WidgetBundle {
    var body: some Widget {
        JourneyHomeWidget()
        JourneyVehicleLiveActivity()
        JourneyLockControl()
        JourneyUnlockControl()
    }
}

struct JourneyLockControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "JourneyLockControl") {
            ControlWidgetButton(action: JourneyControlLockIntent()) {
                Label("قفل السيارة", systemImage: "lock.fill")
            }
        }
        .displayName("قفل السيارة")
    }
}

struct JourneyUnlockControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "JourneyUnlockControl") {
            ControlWidgetButton(action: JourneyControlUnlockIntent()) {
                Label("فتح السيارة", systemImage: "lock.open.fill")
            }
        }
        .displayName("فتح السيارة")
    }
}
