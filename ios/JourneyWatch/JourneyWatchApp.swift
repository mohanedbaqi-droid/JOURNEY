import Foundation
import SwiftUI
import MapKit
import CoreLocation
import WatchConnectivity

/// Watch-side status and commands. The paired iPhone owns ESP authorization;
/// the watch never makes a direct BLE/MQTT connection to the vehicle.
@MainActor
final class JourneyWatchConnection: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var vehicle = JourneyWatchStatus()
    @Published private(set) var reachable = false
    @Published private(set) var busy = false
    @Published private(set) var message = wt("بانتظار Sayarti IQ على الآيفون", "Waiting for Sayarti IQ on the iPhone")

    private let session = WCSession.default
    private let cachedKey = "journey.watch.lastVehicleStatus"

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: cachedKey),
           let status = try? JSONDecoder().decode(JourneyWatchStatus.self, from: data) {
            vehicle = status
        }
        activate()
    }

    func activate() {
        guard WCSession.isSupported() else {
            message = wt("Apple Watch غير مدعومة", "Apple Watch is not supported")
            return
        }
        session.delegate = self
        if session.activationState == .notActivated {
            session.activate()
        } else {
            reachable = session.isReachable
            if let data = session.receivedApplicationContext["journey.status"] as? Data {
                accept(data)
            }
        }
    }

    func refresh() {
        guard session.activationState == .activated, session.isReachable else {
            reachable = false
            message = wt("افتح Sayarti IQ على الآيفون لتحديث البيانات", "Open Sayarti IQ on the iPhone to refresh")
            return
        }
        session.sendMessage(["type": "refresh"], replyHandler: { [weak self] reply in
            Task { @MainActor in
                self?.message = reply["message"] as? String ?? wt("انطلب التحديث", "Refresh requested")
            }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in self?.message = wt("تعذر التحديث؛ تأكد من اتصال الآيفون", "Refresh failed; check the iPhone connection") }
        })
    }

    func command(_ action: String) {
        guard ["lock", "unlock", "start"].contains(action) else { return }
        // Start only notifies the iPhone to request a fresh Face ID.
        // The watch itself never authorizes or sends a remote-start frame.
        guard !busy else { return }
        guard session.activationState == .activated, session.isReachable else {
            message = wt("الآيفون غير متاح حالياً؛ ما انرسل أي أمر", "iPhone unavailable; no command was sent")
            return
        }
        guard !vehicle.deviceID.isEmpty else {
            message = wt("اختَر سيارة في Sayarti IQ أولاً", "Choose a car in Sayarti IQ first")
            return
        }

        busy = true
        message = action == "lock" ? wt("جاري طلب القفل...", "Requesting lock...") :
            (action == "unlock" ? wt("جاري طلب الفتح...", "Requesting unlock...") : wt("جاري إرسال طلب Face ID للآيفون...", "Sending a Face ID request to the iPhone..."))
        session.sendMessage([
            "type": "command",
            "action": action,
            "deviceID": vehicle.deviceID
        ], replyHandler: { [weak self] reply in
            Task { @MainActor in
                guard let self else { return }
                self.busy = false
                self.message = reply["message"] as? String ?? wt("تم استلام الرد", "Reply received")
                // Wait for the authoritative snapshot; a successful message
                // delivery does NOT prove the real vehicle locked/unlocked.
            }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in
                self?.busy = false
                self?.message = wt("ما وصل الأمر للآيفون؛ لم يتأكد تنفيذه", "The iPhone did not get the command; not confirmed")
            }
        })
    }

    private func accept(_ data: Data) {
        guard let status = try? JSONDecoder().decode(JourneyWatchStatus.self, from: data) else { return }
        vehicle = status
        UserDefaults.standard.set(data, forKey: cachedKey)
        if let language = status.language { UserDefaults.standard.set(language, forKey: "journey.watch.language") }
        message = status.demoMode ? wt("وضع الديمو — بدون أوامر حقيقية", "Demo mode — no real commands") :
            (status.fresh() ? wt("بيانات من الآيفون", "Data from the iPhone") : wt("آخر بيانات معروفة", "Last known data"))
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith state: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in
            self.reachable = session.isReachable
            if let data = session.receivedApplicationContext["journey.status"] as? Data {
                self.accept(data)
            }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.reachable = session.isReachable
            if self.reachable { self.refresh() }
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        guard let data = applicationContext["journey.status"] as? Data else { return }
        Task { @MainActor in self.accept(data) }
    }
}

@main
struct JourneyWatchApp: App {
    @StateObject private var connection = JourneyWatchConnection()

    var body: some Scene {
        WindowGroup {
            JourneyWatchHome()
                .environmentObject(connection)
        }
    }
}

private struct JourneyWatchHome: View {
    @EnvironmentObject private var bridge: JourneyWatchConnection

    private var vehicle: JourneyWatchStatus { bridge.vehicle }
    private var live: Bool { vehicle.fresh() }
    private var cyan: Color { Color(red: 0.19, green: 0.83, blue: 0.99) }

    var body: some View {
        NavigationStack { content }
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: "car.side.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(cyan)
                    Text("SAYARTI IQ")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                    Spacer(minLength: 1)
                    if vehicle.demoMode {
                        Text("DEMO")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(.orange)
                    } else {
                        Circle()
                            .fill(live ? .green : .orange)
                            .frame(width: 7, height: 7)
                    }
                }

                Image(systemName: "car.front.waves.up.fill")
                    .font(.system(size: 43, weight: .ultraLight))
                    .foregroundStyle(cyan)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)

                Text(vehicle.vehicleName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    statusTile(
                        vehicle.locked.map { $0 ? wt("مقفلة", "Locked") : wt("مفتوحة", "Unlocked") } ?? "—",
                        caption: wt("القفل", "Lock"),
                        symbol: vehicle.locked == true ? "lock.fill" : "lock.open.fill"
                    )
                    statusTile(
                        vehicle.running.map { $0 ? wt("شغال", "Running") : wt("مطفأ", "Off") } ?? "—",
                        caption: wt("المحرك", "Engine"), symbol: "engine.combustion.fill"
                    )
                }

                HStack(spacing: 6) {
                    statusTile("\(vehicle.openDoorCount)", caption: wt("أبواب مفتوحة", "Open doors"), symbol: "door.left.hand.open")
                    statusTile(vehicle.rpm.map(String.init) ?? "—", caption: "RPM", symbol: "gauge.with.dots.needle.67percent")
                }

                HStack(spacing: 6) {
                    statusTile(vehicle.fuelPercent.map { "\($0)%" } ?? "—", caption: wt("البانزين", "Fuel"), symbol: "fuelpump.fill")
                    statusTile(vehicle.vehicleBattery.map { String(format: "%.1fV", $0) } ?? "—", caption: wt("البطارية", "Battery"), symbol: "minus.plus.batteryblock.fill")
                }

                if let at = vehicle.readingAt, !live {
                    (Text(wt("آخر تحديث ", "Last update ")) + Text(at, style: .relative))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                if let lat = vehicle.latitude, let lon = vehicle.longitude, abs(lat) > 0.0001 || abs(lon) > 0.0001 {
                    NavigationLink {
                        WatchCarMap(coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon), name: vehicle.vehicleName)
                    } label: {
                        Label(wt("وين السيارة", "Find the car"), systemImage: "map.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(cyan)
                }

                HStack(spacing: 5) {
                    Button { bridge.command("unlock") } label: {
                        Label(wt("فتح", "Unlock"), systemImage: "lock.open.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(cyan)
                    Button { bridge.command("lock") } label: {
                        Label(wt("قفل", "Lock"), systemImage: "lock.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.orange)
                }
                .buttonStyle(.borderedProminent)
                .font(.system(size: 13, weight: .bold))
                .disabled(bridge.busy || !live || !bridge.reachable)

                Button { bridge.command("start") } label: {
                    Label(wt("تشغيل — Face ID على الآيفون", "Start — Face ID on the iPhone"), systemImage: "engine.combustion.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(.orange)

                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill")
                        .foregroundStyle(vehicle.headlights == true ? cyan : .gray)
                    Image(systemName: "arrow.turn.up.left")
                        .foregroundStyle(vehicle.leftTurn == true ? .orange : .gray)
                    Image(systemName: "arrow.turn.up.right")
                        .foregroundStyle(vehicle.rightTurn == true ? .orange : .gray)
                    Spacer(minLength: 0)
                    Button { bridge.refresh() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(cyan)
                }
                .font(.system(size: 14))
                .padding(.horizontal, 6)

                Text(bridge.message)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 6)
            .padding(.top, 4)
        }
        .onAppear { bridge.activate() }
        .containerBackground(.black.gradient, for: .navigation)
    }

    private func statusTile(_ value: String, caption: String, symbol: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .foregroundStyle(cyan)
                .font(.system(size: 12))
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11))
    }
}


/// 2.4.133: the car's last known position on the watch.
private struct WatchCarMap: View {
    let coordinate: CLLocationCoordinate2D
    let name: String
    var body: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 600, longitudinalMeters: 600))) {
            Marker(name, systemImage: "car.fill", coordinate: coordinate).tint(.cyan)
            UserAnnotation()
        }
        .navigationTitle(wt("السيارة", "Car"))
    }
}

/// The language the iPhone app last sent; Arabic until the first reading.
private func wt(_ ar: String, _ en: String) -> String {
    let code = UserDefaults.standard.string(forKey: "journey.watch.language") ?? "ar"
    return JourneyI18n.pick(ar, en, code: code)
}
