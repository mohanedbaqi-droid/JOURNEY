import CocoaMQTT
import Combine
import CryptoKit
import Foundation
import Security
import UIKit

@MainActor
final class MQTTService: ObservableObject {
    static let shared = MQTTService()
    enum Connection: String {
        case notConfigured, disconnected, connecting, connected

        var title: String {
            switch self {
            case .notConfigured: return JL("غير مهيأ", "Not configured")
            case .disconnected: return JL("غير متصل", "Disconnected")
            case .connecting: return JL("جاري الاتصال", "Connecting")
            case .connected: return JL("متصل", "Connected")
            }
        }
    }

    struct Settings {
        var host: String
        var port: UInt16
        var username: String
        var password: String
    }

    private struct OwnerSnapshot: Codable {
        var trustedPhoneConfigured: Bool
        var authorizedPhoneCount: Int
        var ownerAdminPhone: String
        var pendingOwnerPhone: String
        var ownerList: String?
        var uptimeSeconds: UInt64?
        // 2.4.124: last known lock, so the app does not open on "unknown"
        // while the car's CAN bus is asleep.
        var lockKnown: Bool?
        var locked: Bool?
    }

    private func persistLock(_ state: VehicleState, for deviceID: String) {
        guard state.canLockValid,
              let data = defaults.data(forKey: ownerCacheKey(for: deviceID)),
              var snapshot = try? JSONDecoder().decode(OwnerSnapshot.self, from: data),
              snapshot.lockKnown != true || snapshot.locked != state.canLocked
        else { return }
        snapshot.lockKnown = true
        snapshot.locked = state.canLocked
        if let out = try? JSONEncoder().encode(snapshot) {
            defaults.set(out, forKey: ownerCacheKey(for: deviceID))
        }
    }

    // MQTT OTA v1: stop-and-wait transfer. The ESP must acknowledge the
    // session before any firmware bytes can be sent. Never stream to legacy firmware.
    @Published private(set) var firmwareTransferStatus = ""
    @Published private(set) var firmwareTransferProgress = 0.0
    @Published private(set) var firmwareTransferBusy = false
    private var firmwareTransferID: String?
    private var firmwareTransferDevice: String?
    private var firmwareTransferData: Data?
    private var firmwareTransferOffset = 0
    private var firmwareTransferLastAck = -1
    private var firmwareLastChunkSentAt = Date.distantPast
    private var firmwareTransferWatchdog: Task<Void, Never>?
    private let firmwareChunkSize = 384

    func beginFirmwareTransfer(_ data: Data, to deviceID: String) -> Bool {
        // Report the exact reason rather than silently rejecting the selected file.
        guard !firmwareTransferBusy else {
            firmwareTransferStatus = JL("يوجد تحديث قيد الإرسال بالفعل", "A firmware transfer is already in progress")
            return false
        }
        guard !defaults.bool(forKey: "journey.demo.enabled") else {
            firmwareTransferStatus = JL("أطفئ وضع الديمو قبل تحديث البورد", "Turn off demo mode before updating board")
            return false
        }
        guard !deviceID.isEmpty, cloudPathAvailable(for: deviceID) else {
            firmwareTransferStatus = JL("لا يوجد اتصال MQTT فعّال بهذه السيارة. تأكد من اتصال البورد بالإنترنت", "No active MQTT connection to this vehicle. Check board Internet connectivity")
            return false
        }
        guard (262_144...3_145_728).contains(data.count) else {
            firmwareTransferStatus = JL("حجم ملف BIN غير مناسب للتحديث", "Firmware BIN size is outside the supported range")
            return false
        }
        // ESP32 application images start with the 0xE9 image magic byte.
        guard data.first == 0xE9 else {
            firmwareTransferStatus = JL("الملف المختار ليس صورة firmware.bin صالحة للبورد", "Selected file is not a board firmware image")
            return false
        }
        let transferID = UUID().uuidString
        firmwareTransferID = transferID
        firmwareTransferDevice = deviceID
        firmwareTransferData = data
        firmwareTransferOffset = 0
        firmwareTransferLastAck = -1
        firmwareLastChunkSentAt = .distantPast
        firmwareTransferWatchdog?.cancel()
        firmwareTransferWatchdog = nil
        firmwareTransferProgress = 0
        firmwareTransferBusy = true
        firmwareTransferStatus = JL("بانتظار موافقة البورد على استقبال التحديث", "Waiting for board OTA receiver")
        if let client { subscribeToSelectedVehicle(using: client) }
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let packet: [String: Any] = [
            "action": "ota_stream_begin", "id": transferID,
            "phoneID": AppConfig.phoneID, "schema": 1,
            "size": data.count, "sha256": sha, "chunkSize": firmwareChunkSize
        ]
        guard publishFirmwarePacket(packet, to: deviceID) else {
            cancelFirmwareTransfer()
            return false
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(90))
            guard let self, self.firmwareTransferID == transferID,
                  self.firmwareTransferBusy, self.firmwareTransferLastAck < 0 else { return }
            self.firmwareTransferStatus = JL("البورد لم يؤكد دعم استقبال OTA. لم تُرسل بيانات الفيرموير.", "The board did not confirm OTA streaming support. No firmware bytes were sent.")
            self.cancelFirmwareTransfer()
        }
        return true
    }

    func cancelFirmwareTransfer() {
        if firmwareTransferBusy, let id = firmwareTransferID,
           let deviceID = firmwareTransferDevice {
            // Best effort: release the ESP Update session, including on user cancellation.
            _ = publishFirmwarePacket([
                "action": "ota_stream_abort", "id": id,
                "phoneID": AppConfig.phoneID
            ], to: deviceID)
        }
        finishFirmwareTransfer()
    }

    private func finishFirmwareTransfer() {
        firmwareTransferBusy = false
        firmwareTransferID = nil
        firmwareTransferDevice = nil
        firmwareTransferData = nil
        firmwareTransferOffset = 0
        firmwareTransferLastAck = -1
        firmwareLastChunkSentAt = .distantPast
        firmwareTransferWatchdog?.cancel()
        firmwareTransferWatchdog = nil
    }

    /// 2.4.239: the shared car book goes through the server only (main board).
    func publishCarePacket(_ packet: [String: Any], to deviceID: String) -> Bool {
        publishFirmwarePacket(packet, to: deviceID)
    }

    private func publishFirmwarePacket(_ packet: [String: Any], to deviceID: String) -> Bool {
        guard cloudPathAvailable(for: deviceID), let client,
              let data = try? JSONSerialization.data(withJSONObject: packet),
              let json = String(data: data, encoding: .utf8) else { return false }
        client.publish(AppConfig.commandTopic(for: deviceID), withString: json, qos: .qos1, retained: false)
        return true
    }

    private func receiveFirmwareAck(_ payload: String, deviceID: String) {
        guard firmwareTransferBusy, firmwareTransferDevice == deviceID,
              let data = payload.data(using: .utf8),
              let packet = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = packet["id"] as? String, id == firmwareTransferID,
              let state = packet["state"] as? String else { return }
        if state == "error" {
            firmwareTransferStatus = JL("البورد رفض التحديث: ", "The board rejected OTA: ") + (packet["reason"] as? String ?? "unknown")
            finishFirmwareTransfer()
            return
        }
        if state == "complete" {
            guard let source = firmwareTransferData,
                  let nextOffset = packet["nextOffset"] as? Int,
                  nextOffset == source.count,
                  firmwareTransferLastAck >= 0 else {
                firmwareTransferStatus = JL("تأكيد اكتمال غير متوقع من البورد", "Unexpected board completion acknowledgment")
                cancelFirmwareTransfer()
                return
            }
            firmwareTransferProgress = 1
            firmwareTransferStatus = JL("البورد تحقق من الملف وأرسل تأكيد الاكتمال؛ نجاح الإقلاع بالإصدار الجديد غير مؤكد بعد", "The board verified the image and acknowledged completion; booting the new version has not yet been confirmed")
            finishFirmwareTransfer()
            return
        }
        guard state == "ready" else { return }
        guard let source = firmwareTransferData,
              let offset = packet["nextOffset"] as? Int,
              offset >= 0, offset <= source.count,
              offset >= firmwareTransferLastAck else { return }
        let isRetry = offset == firmwareTransferLastAck
        if isRetry && Date().timeIntervalSince(firmwareLastChunkSentAt) < 5 { return }
        if !isRetry {
            firmwareTransferLastAck = offset
            firmwareTransferOffset = offset
        }
        firmwareTransferWatchdog?.cancel()
        firmwareTransferWatchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(120))
            guard !Task.isCancelled, let self, self.firmwareTransferBusy,
                  self.firmwareTransferID == id, self.firmwareTransferLastAck == offset else { return }
            self.firmwareTransferStatus = JL("انتهت مهلة تأكيد الدفعة؛ أُوقف النقل لحماية التحديث", "No chunk acknowledgment for 120 seconds; transfer stopped safely")
            self.cancelFirmwareTransfer()
        }
        firmwareTransferProgress = Double(offset) / Double(source.count)
        if offset == source.count {
            firmwareTransferStatus = JL("بانتظار تحقق البورد من الملف", "Waiting for the board integrity verification")
            return
        }
        let end = min(offset + firmwareChunkSize, source.count)
        let bytes = source.subdata(in: offset..<end)
        let next: [String: Any] = [
            "action": "ota_stream_chunk", "id": id,
            "phoneID": AppConfig.phoneID, "offset": offset,
            "data": bytes.base64EncodedString()
        ]
        guard publishFirmwarePacket(next, to: deviceID) else {
            firmwareTransferStatus = JL("انقطع إرسال التحديث", "Firmware transfer interrupted")
            cancelFirmwareTransfer()
            return
        }
        firmwareLastChunkSentAt = Date()
        firmwareTransferStatus = JL("إرسال التحديث", "Sending firmware") + " \(Int(firmwareTransferProgress * 100))%"
    }

    @Published private(set) var connection: Connection = .notConfigured
    @Published private(set) var vehicles: [String: VehicleState] = [:] {
        didSet {
            // 2.4.122: every live position also goes into the trip history.
            for (id, state) in vehicles where state.gpsValid {
                if let old = oldValue[id], old.latitude == state.latitude, old.longitude == state.longitude,
                   old.gpsTime == state.gpsTime { continue }
                if let from = TripStore.shared.ingestLive(deviceID: id, state: state) { fillTrackHole(id, from: from) }
            }
            // 2.4.130: fuel log, battery history, maintenance reminders.
            for (id, state) in vehicles {
                CarCareStore.shared.ingest(deviceID: id, state: state)
                LeaveReminder.shared.ingest(deviceID: id, state: state)   // 2.4.133
            }
            if let id = subscribedCloudDeviceID, vehicles[id] != nil { CareSync.shared.tick(id) }   // 2.4.239
            if Date().timeIntervalSince(lastHousekeepingAt) >= 600 {
                lastHousekeepingAt = Date()
                JourneyBackup.autoBackupIfDue()
                for id in vehicles.keys { MonthlyReport.sendIfDue(id) }
            }
            // 2.4.130: wake-up circle around the parked car.
            if Date().timeIntervalSince(lastRegionCheckAt) >= 60 {
                for (_, st) in vehicles where st.gpsValid && st.rpmValid && !st.simulatedEngineRunning {
                    lastRegionCheckAt = Date()
                    BackgroundKeepAlive.shared.updateCarRegion(latitude: st.latitude, longitude: st.longitude)
                    break
                }
            }
        }
    }
    private var lastRegionCheckAt = Date.distantPast
    private var lastHousekeepingAt = Date.distantPast
    @Published private(set) var lastError: String?
    @Published private(set) var lastCommand: BenchAction?
    @Published private(set) var lastCommandAt: Date?
    @Published private(set) var pendingRemotePower: [String: Bool] = [:]
    private var remotePowerUpdates: [String: Int] = [:]
    private var remotePowerRejections: [String: Int] = [:]
    private var lastFullAt: [String: Date] = [:]
    private var lastHealthAt: [String: Date] = [:]
    private var lastObdAt: [String: Date] = [:]
    private var lastBodyAt: [String: Date] = [:]
    private var lastFeedbackAt: [String: Date] = [:]

    /// Confirm a fresh ESP power report; a BLE write alone is not GPIO feedback.
    @MainActor
    func setRemotePower(_ enabled: Bool, for deviceID: String) async -> Bool {
        guard pendingRemotePower[deviceID] == nil else { return false }
        let baseline = remotePowerUpdates[deviceID, default: 0]
        let rejectionBaseline = remotePowerRejections[deviceID, default: 0]
        pendingRemotePower[deviceID] = enabled
        defer { pendingRemotePower.removeValue(forKey: deviceID) }
        guard send(enabled ? .remotePowerOn : .remotePowerOff, to: deviceID) else { return false }
        for _ in 0..<30 {
            do { try await Task.sleep(for: .milliseconds(200)) }
            catch { return false }
            if remotePowerUpdates[deviceID, default: 0] > baseline,
               vehicles[deviceID]?.remotePowered == enabled {
                lastError = nil
                return true
            }
            if remotePowerRejections[deviceID, default: 0] > rejectionBaseline {
                lastError = JL("هذا الآيفون غير مسجّل كمالك على البورد. سجّله من أجهزة المالك.", "This iPhone is not registered as a board owner. Register it in Owner devices.")
                return false
            }
        }
        lastError = JL("وصل طلب طاقة الريموت لمسار الاتصال، لكن البورد لم يؤكد تغيير الحالة. راجع الاتصال وإصدار البورد.", "The remote power request was sent, but the board did not confirm the state change. Check the connection and board firmware.")
        return false
    }
    @Published private(set) var lastStateAt: [String: Date] = [:]
    // Only broker-delivered telemetry proves the cloud route; BLE packets do not.
    private var lastCloudStateAt: [String: Date] = [:]
    // 2.4.127: background keep-alive and cloud vehicle events.
    private var connectStartedAt: Date?
    private var cloudWatchdog: Timer?
    private var lastCloudEventAt: [String: Date] = [:]
    // Distinguish fresh Internet data from local BLE presence during field tests.
    func cloudTelemetryAge(for deviceID: String) -> TimeInterval? {
        lastCloudStateAt[deviceID].map { Date().timeIntervalSince($0) }
    }
    // KR20: finite, on-demand MQTT diagnostic transfer. No background logging controls.
    @Published private(set) var fullDiagnosticReport = ""
    @Published private(set) var diagnosticTransferStatus = ""
    @Published private(set) var diagnosticTransferBusy = false
    private var diagnosticSequence: Int?
    private var diagnosticExpectedChunks = 0
    private var diagnosticChunks: [Int: Data] = [:]
    private var diagnosticDeviceID: String?
    private var diagnosticStartedAt: Date?
    private var diagnosticRetryGeneration = UUID()

    @discardableResult
    func requestFullDiagnostics(for deviceID: String) -> Bool {
        requestFullDiagnostics(for: deviceID, via: .cloud)
    }

    enum DiagnosticRoute { case cloud, bluetooth }

    func requestFullDiagnostics(for deviceID: String, via route: DiagnosticRoute) -> Bool {
        guard !diagnosticTransferBusy else { return false }
        let useBLE = bluetooth.isConnected(to: deviceID)
        guard (route == .bluetooth && useBLE) || (route == .cloud && connection == .connected) else {
            diagnosticTransferStatus = route == .bluetooth
                ? JL("اتصل بالبورد عبر البلوتوث أولاً", "Connect to the board over Bluetooth first")
                : JL("اتصل بالسيرفر عبر الإنترنت أولاً", "Connect to the MQTT server first")
            return false
        }
        diagnosticDeviceID = deviceID
        diagnosticSequence = nil
        diagnosticExpectedChunks = 0
        diagnosticChunks.removeAll()
        fullDiagnosticReport = ""
        diagnosticStartedAt = Date()
        diagnosticTransferBusy = true
        diagnosticTransferStatus = route == .cloud
            ? JL("بانتظار التشخيص عبر الإنترنت…", "Waiting for Internet diagnostics…")
            : JL("بانتظار التشخيص عبر البلوتوث…", "Waiting for Bluetooth diagnostics…")
        // Full diagnostics use MQTT first; BLE is the offline fallback.
        let request = VehicleCommand(action: .espDiagnostics, diagnosticSince: 0)
        if connection == .connected, let client {
            subscribeToSelectedVehicle(using: client)
        }
        let sentViaCloud = route == .cloud && connection == .connected &&
            publishCloud(request, to: deviceID)
        let sentViaBLE = route == .bluetooth && useBLE &&
            bluetooth.send(request, to: deviceID)
        if sentViaBLE || sentViaCloud {
            if route == .cloud {
                let generation = UUID()
                diagnosticRetryGeneration = generation
                Task { @MainActor [weak self] in
                    for _ in 0..<7 {
                        try? await Task.sleep(for: .seconds(12))
                        guard let self, self.diagnosticTransferBusy,
                              self.diagnosticRetryGeneration == generation,
                              self.diagnosticDeviceID == deviceID else { return }
                        if let sequence = self.diagnosticSequence, self.diagnosticExpectedChunks > 0 {
                            let missing = (0..<self.diagnosticExpectedChunks)
                                .filter { self.diagnosticChunks[$0] == nil }
                            if !missing.isEmpty {
                                let request: [String: Any] = [
                                    "schema": 1, "action": "diag_resend",
                                    "id": UUID().uuidString, "phoneID": AppConfig.phoneID,
                                    "ds": sequence, "missing": Array(missing.prefix(64))
                                ]
                                _ = self.publishFirmwarePacket(request, to: deviceID)
                                self.diagnosticTransferStatus = JL("إعادة طلب أجزاء التشخيص الناقصة", "Retrying missing diagnostic chunks") +
                                    " \(self.diagnosticChunks.count)/\(self.diagnosticExpectedChunks)"
                            }
                        } else {
                            _ = self.publishCloud(VehicleCommand(action: .espDiagnostics, diagnosticSince: 0), to: deviceID)
                        }
                    }
                }
            }
            // A lost MQTT chunk must not leave the download spinner running forever.
            let startedAt = diagnosticStartedAt
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(90))
                guard let self, self.diagnosticTransferBusy,
                      self.diagnosticStartedAt == startedAt else { return }
                self.diagnosticTransferBusy = false
                self.diagnosticTransferStatus = JL("انتهت مهلة السحب؛ الملف غير مكتمل. اضغط سحب التشخيص لإعادة المحاولة.",
                                                   "Download timed out; incomplete file discarded. Tap again to retry.")
                self.diagnosticChunks.removeAll()
                self.diagnosticExpectedChunks = 0
            }
            return true
        }
        diagnosticTransferBusy = false
        diagnosticTransferStatus = JL("تعذر إرسال طلب التشخيص", "Could not request diagnostics")
        return false
    }

    private func receiveDiagnosticChunk(_ payload: String, deviceID: String) {
        guard diagnosticTransferBusy, diagnosticDeviceID == deviceID,
              let bytes = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let sequence = json["ds"] as? Int, let index = json["di"] as? Int,
              let count = json["dn"] as? Int, let hex = json["dx"] as? String,
              count > 0, count <= 512, index >= 0, index < count,
              hex.count <= 2048, hex.count.isMultiple(of: 2)
        else { return }
        if diagnosticSequence == nil {
            diagnosticSequence = sequence
            diagnosticExpectedChunks = count
        }
        guard diagnosticSequence == sequence, diagnosticExpectedChunks == count else { return }
        var chunk = Data()
        let chars = Array(hex.utf8)
        for offset in stride(from: 0, to: chars.count, by: 2) {
            func nibble(_ c: UInt8) -> UInt8? {
                switch c {
                case 48...57: return c - 48
                case 65...70: return c - 55
                case 97...102: return c - 87
                default: return nil
                }
            }
            guard let hi = nibble(chars[offset]), let lo = nibble(chars[offset + 1]) else { return }
            chunk.append((hi << 4) | lo)
        }
        if diagnosticChunks[index] == nil { diagnosticChunks[index] = chunk }
        diagnosticTransferStatus = JL("استلام التشخيص", "Receiving diagnostics") +
            " \(diagnosticChunks.count)/\(count)"
        guard diagnosticChunks.count == count else { return }
        var result = Data()
        for i in 0..<count {
            guard let part = diagnosticChunks[i] else { return }
            result.append(part)
        }
        fullDiagnosticReport = String(decoding: result, as: UTF8.self)
        diagnosticTransferBusy = false
        diagnosticRetryGeneration = UUID()
        diagnosticTransferStatus = JL("اكتمل استلام التشخيص", "Diagnostics received successfully")
    }

    @Published private(set) var commandHistory: [BenchEvent] = []
    @Published private(set) var bluetoothStatus = JL("غير متصل", "Disconnected")
    /// Actual FRESH bench values, separate from legacy car telemetry and cached owners.
    @Published private(set) var freshStatuses: [String: JourneyFreshStatus] = [:]
    @Published private(set) var freshIdentities: [String: JourneyFreshIdentity] = [:]
    @Published private(set) var freshRequests: [String: [JourneyFreshRequest]] = [:]
    @Published private(set) var freshMessages: [String: String] = [:]
    // v12.52: independent real ESP button feedback. Do not use lastEvent because
    // the ESP immediately follows remote_button_*_on with lock/unlock/horn/etc.
    @Published private(set) var buttonFeedback: [String: Set<String>] = [:]

    private var client: CocoaMQTT?
    private var pongPending = false
    private var subscribedCloudDeviceID: String?
    private let bluetooth = BluetoothVehicleService()

    /// Real BLE link state for a device (connected peripheral with its
    /// command characteristic). Use this instead of matching status text:
    /// the Arabic "غير متصل" also contains "متصل".
    func isBluetoothConnected(_ deviceID: String) -> Bool {
        bluetooth.isConnected(to: deviceID)
    }
    private let defaults = UserDefaults.standard
    private let passwordAccount = "mqtt-password"
    private var bluetoothRSSIByDevice: [String: Int] = [:]
    private var feedbackGeneration: [String: UUID] = [:]
    private var cancellables: Set<AnyCancellable> = []

    init() {
        bluetooth.onFreshStatus = { [weak self] deviceID, fresh in
            Task { @MainActor in
                self?.freshStatuses[deviceID] = fresh
            }
        }
        bluetooth.onFreshOwnerEvent = { [weak self] deviceID, event in
            Task { @MainActor in
                guard let self else { return }
                switch event.kind {
                case "identity":
                    self.freshIdentities[deviceID] = JourneyFreshIdentity(
                        approved: event.approved, admin: event.admin
                    )
                    self.freshMessages[deviceID] = event.admin
                        ? JL("هذا الآيفون مدير Sayarti IQ", "This iPhone is the Sayarti IQ administrator")
                        : event.approved
                            ? JL("هذا الجهاز موافق عليه", "This device is approved")
                            : JL("الجهاز غير موافق عليه بعد", "This device is not yet approved")
                case "owner_join_request":
                    guard !event.token.isEmpty, !event.id.isEmpty else { return }
                    let request = JourneyFreshRequest(id: event.token,
                                                      deviceIdentity: event.id,
                                                      name: event.name)
                    var requests = self.freshRequests[deviceID] ?? []
                    if let idx = requests.firstIndex(where: { $0.id == event.token }) {
                        requests[idx] = request
                    } else {
                        requests.append(request)
                    }
                    self.freshRequests[deviceID] = requests
                case "owner_approved", "owner_rejected":
                    self.freshRequests[deviceID] = (self.freshRequests[deviceID] ?? [])
                        .filter { $0.deviceIdentity != event.id }
                    self.freshMessages[deviceID] = event.kind == "owner_approved"
                        ? JL("أكد البورد قبول الجهاز الجديد", "The board confirmed the new owner's approval")
                        : JL("أكد البورد رفض طلب الجهاز", "The board confirmed rejection")
                    _ = self.bluetooth.sendFresh("STATUS", to: deviceID)
                case "owner_revoked":
                    self.freshMessages[deviceID] = JL("تم إلغاء صلاحية الجهاز", "Device access revoked")
                    _ = self.bluetooth.sendFresh("STATUS", to: deviceID)
                case "pending_admin_approval":
                    self.freshMessages[deviceID] = JL("الطلب بانتظار موافقة آيفون المدير", "Waiting for admin iPhone approval")
                case "first_admin_requires_usb":
                    self.freshMessages[deviceID] = JL("سجّل أول مدير بالأمر ADMIN_OPEN عبر USB", "Register the first admin with ADMIN_OPEN over USB")
                default:
                    break
                }
            }
        }
        bluetooth.onDiagnosticChunk = { [weak self] deviceID, payload in
            Task { @MainActor in
                self?.receiveDiagnosticChunk(payload, deviceID: deviceID)
            }
        }
        bluetooth.onState = { [weak self] deviceID, state in
            Task { @MainActor in
                // BLE packets are local only; they must not refresh the MQTT freshness clock.
                self?.receive(state, from: deviceID, transport: .ble)
            }
        }
        bluetooth.onRSSI = { [weak self] deviceID, rssi in
            Task { @MainActor in
                guard let self else { return }
                self.bluetoothRSSIByDevice[deviceID] = rssi
                var state = self.vehicles[deviceID] ?? VehicleState()
                state.bluetoothRSSI = rssi
                self.vehicles[deviceID] = state
            }
        }
        bluetooth.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.bluetoothStatus = $0 }
            .store(in: &cancellables)
        // Heartbeat watchdog: stale cached state must never look connected.
        Timer.publish(every: 1.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] now in
                guard let self else { return }
                defer { self.syncSelectedWidget() }
                for (deviceID, seenAt) in self.lastHealthAt where now.timeIntervalSince(seenAt) > 150 {
                    guard var state = self.vehicles[deviceID] else { continue }
                    state.espTemperatureC = nil; state.bleTemperatureC = nil; state.espBatteryVoltage = nil; state.espBatteryPercent = nil; state.espBatteryPowerState = nil; state.espBatteryRate = nil; state.espSeenRssi = nil
                    state.espThermalLevel = -1
                    self.vehicles[deviceID] = state
                }
                // 2.4.91: when the link drops, OBD/body readings stay on their
                // last known values. Only blinking turn signals are cleared.
                for (deviceID, seenAt) in self.lastBodyAt where now.timeIntervalSince(seenAt) > 12 {
                    guard var state = self.vehicles[deviceID] else { continue }
                    if state.turnsValid || state.leftSignalOn || state.rightSignalOn {
                        state.turnsValid = false; state.leftSignalOn = false; state.rightSignalOn = false
                        self.vehicles[deviceID] = state
                    }
                }
                for (deviceID, feedbackAt) in self.lastFeedbackAt where now.timeIntervalSince(feedbackAt) > 1.5 {
                    guard var state = self.vehicles[deviceID] else { continue }
                    if state.feedbackLock || state.feedbackUnlock || state.feedbackStart || state.feedbackAlarm {
                        state.feedbackLock = false
                        state.feedbackUnlock = false
                        state.feedbackStart = false
                        state.feedbackAlarm = false
                        self.vehicles[deviceID] = state
                    }
                }
                self.keepCloudWatch(now)
                for (deviceID, seenAt) in self.lastStateAt where now.timeIntervalSince(seenAt) > 4.0 {
                    // Do not mark offline when the broker still delivers fresh 4G/Wi-Fi state.
                    // 2.4.138: the ESP sends every second only while the app watches;
                    // otherwise once a minute, so allow 75 s outside a live watch.
                    let watchedFor = self.cloudWatchSince[deviceID].map { now.timeIntervalSince($0) } ?? 0
                    let window: TimeInterval = watchedFor > 8 ? 12.0 : 75.0
                    let cloudFresh = self.connection == .connected &&
                        self.lastCloudStateAt[deviceID].map { now.timeIntervalSince($0) <= window } == true
                    if self.bluetooth.isConnected(to: deviceID) || cloudFresh {
                        if var state = self.vehicles[deviceID], !state.online {
                            state.online = true
                            self.vehicles[deviceID] = state
                        }
                        continue
                    }
                    guard var state = self.vehicles[deviceID], state.online else { continue }
                    // Connectivity loss is not a vehicle event. Preserve the last
                    // known engine and event state until fresh ESP telemetry arrives.
                    // Otherwise transient BLE/MQTT handoffs create false alerts.
                    state.online = false
                    self.vehicles[deviceID] = state
                }
            }
            .store(in: &cancellables)
    }

    func syncSelectedWidget(force: Bool = false) {
        if defaults.bool(forKey: "journey.demo.enabled") {
            // Reconcile lock/unlock AppIntents that ran in the widget
            // extension before replacing the shared demo snapshot.
            JourneyWidgetStore.reconcilePendingDemoLock()
            let d = defaults
            var snapshot = JourneyWidgetSnapshot()
            snapshot.demoMode = true
            snapshot.name = "SAYARTI IQ DEMO"
            snapshot.deviceID = "journey-demo"
            snapshot.english = JourneyI18n.code != "ar"
            snapshot.language = JourneyI18n.code
            snapshot.speedUnit = d.string(forKey: "journey.settings.speedUnit") ?? "kmh"
            snapshot.temperatureUnit = d.string(forKey: "journey.settings.temperatureUnit") ?? "c"
            snapshot.online = true
            snapshot.locked = (d.object(forKey: "journey.demo.locked") as? Bool) ?? true
            snapshot.rpm = d.bool(forKey: "journey.demo.engine") ? 850 : 0
            snapshot.speed = 0
            snapshot.coolant = 86
            snapshot.fuel = 65
            snapshot.battery = 12.6
            snapshot.espTemperature = 36
            snapshot.espBattery = 85
            snapshot.doorKnownMask = 2 | 4 | 8 | 16 | 32 | 64
            for (key, bit) in [
                ("journey.demo.driverDoor", 2),
                ("journey.demo.passengerDoor", 4),
                ("journey.demo.rearDriverDoor", 8),
                ("journey.demo.rearPassengerDoor", 16),
                ("journey.demo.hood", 32),
                ("journey.demo.trunk", 64)
            ] where d.bool(forKey: key) {
                snapshot.doorOpenMask |= bit
            }
            snapshot.lowBeam = d.bool(forKey: "journey.demo.headlights")
            snapshot.parking = snapshot.lowBeam
            snapshot.leftTurn = d.bool(forKey: "journey.demo.leftTurn")
            snapshot.rightTurn = d.bool(forKey: "journey.demo.rightTurn")
            snapshot.remotePowered = true
            snapshot.theme = HomeTheme.current.rawValue
            snapshot.firmware = "DEMO"
            // Demo data must never expire as if it were live vehicle telemetry.
            // Update the timestamp only when the simulated values change.
            let previous = JourneyWidgetStore.read()
            if let previous, previous.demoMode {
                var comparison = snapshot
                comparison.stateAt = previous.stateAt
                comparison.obdAt = previous.obdAt
                comparison.bodyAt = previous.bodyAt
                comparison.healthAt = previous.healthAt
                if comparison == previous {
                    JourneyLiveActivityService.shared.refresh(previous)
                    JourneyWatchBridge.shared.publish(previous)
                    _ = JourneyWidgetStore.write(previous, force: force)
                    return
                }
            }
            snapshot.stateAt = Date()
            snapshot.obdAt = snapshot.stateAt
            snapshot.bodyAt = snapshot.stateAt
            snapshot.healthAt = snapshot.stateAt
            JourneyLiveActivityService.shared.refresh(snapshot)
            JourneyWatchBridge.shared.publish(snapshot)
            _ = JourneyWidgetStore.write(snapshot, force: force)
            return
        }
        let devices = DeviceStore()
        guard let device = devices.selectedDevice else {
            JourneyLiveActivityService.shared.refresh(JourneyWidgetSnapshot())
            JourneyWatchBridge.shared.publish(JourneyWidgetSnapshot())
            _ = JourneyWidgetStore.write(JourneyWidgetSnapshot(), force: true)
            return
        }
        let state = state(for: device.deviceID)
        var snapshot = JourneyWidgetSnapshot()
        snapshot.deviceID = device.deviceID; snapshot.name = device.name
        snapshot.theme = HomeTheme.current.rawValue
        snapshot.english = JourneyI18n.code != "ar"
        snapshot.language = JourneyI18n.code
        snapshot.speedUnit = defaults.string(forKey: "journey.settings.speedUnit") ?? "kmh"
        snapshot.temperatureUnit = defaults.string(forKey: "journey.settings.temperatureUnit") ?? "c"
        snapshot.stateAt = lastStateAt[device.deviceID]
        snapshot.obdAt = lastObdAt[device.deviceID]; snapshot.bodyAt = lastBodyAt[device.deviceID]
        snapshot.healthAt = lastHealthAt[device.deviceID]; snapshot.gpsAt = lastFullAt[device.deviceID]
        snapshot.online = state.online
        snapshot.rpm = state.rpmValid ? state.rpm : nil
        snapshot.speed = state.speedValid ? state.speedKph : nil
        snapshot.coolant = state.coolantValid ? state.coolantC : nil
        // 2.4.157: with the engine off the widget shows the outside air temperature
        // instead of a blank coolant value: live weather first, last car-sensor reading second.
        if defaults.object(forKey: "weather.temp") != nil { snapshot.outsideTemp = Int(defaults.double(forKey: "weather.temp").rounded()) }
        else { snapshot.outsideTemp = state.outsideTempC }
        snapshot.fuel = state.fuelLevelValid ? state.fuelLevelPercent : nil
        snapshot.battery = state.obdConnected && state.batteryVoltage > 0 ? state.batteryVoltage : nil
        // 2.4.96: the lock icon (widget, Live Activity, Dynamic Island) keeps the
        // last lock state the car reported, also after the ESP link drops or the
        // app restarts, instead of falling back to "unlocked".
        let lockKey = "journey.lastKnownLocked.\(device.deviceID)"
        if state.doorsValid {
            snapshot.locked = state.simulatedLocked
            defaults.set(state.simulatedLocked, forKey: lockKey)
        } else if defaults.object(forKey: lockKey) != nil {
            snapshot.locked = defaults.bool(forKey: lockKey)
        } else {
            snapshot.locked = nil
        }
        snapshot.doorKnownMask = state.doorsValid ? state.doorKnownMask : 0
        snapshot.doorOpenMask = state.doorsValid ? state.doorOpenMask : 0
        snapshot.lowBeam = state.lightsValid ? state.headlightsOn : nil
        snapshot.parking = state.lightsValid && state.parkingLightsValid ? state.parkingLightsOn : nil
        snapshot.leftTurn = state.turnsValid ? state.leftSignalOn : nil
        snapshot.rightTurn = state.turnsValid ? state.rightSignalOn : nil
        snapshot.remotePowered = state.online ? state.remotePowered : nil
        snapshot.obdConnected = state.obdConnected
        snapshot.espTemperature = state.espTemperatureC; snapshot.espBattery = state.espBatteryPercent
        snapshot.firmware = state.firmwareVersion
        snapshot.latitude = state.gpsValid ? state.latitude : nil; snapshot.longitude = state.gpsValid ? state.longitude : nil
        JourneyLiveActivityService.shared.refresh(snapshot)
        JourneyWatchBridge.shared.publish(snapshot)
        _ = JourneyWidgetStore.write(snapshot, force: force)
    }

    var settings: Settings {
        let savedPort = UInt16(exactly: defaults.integer(forKey: "journey.mqtt.port"))
        return Settings(
            host: defaults.string(forKey: "journey.mqtt.host").flatMap { $0.isEmpty ? nil : $0 } ?? AppConfig.defaultBrokerHost,
            port: (savedPort ?? 0) == 0 ? AppConfig.defaultBrokerPort : (savedPort ?? AppConfig.defaultBrokerPort),
            username: defaults.string(forKey: "journey.mqtt.username") ?? "",
            password: readPassword()
        )
    }

    var isConfigured: Bool {
        !settings.host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func saveSettings(host: String, port: UInt16, username: String, password: String) {
        disconnect()
        defaults.set(host.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "journey.mqtt.host")
        defaults.set(Int(port), forKey: "journey.mqtt.port")
        defaults.set(username.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "journey.mqtt.username")
        savePassword(password)
        connection = isConfigured ? .disconnected : .notConfigured
        lastError = nil
    }

    func connect() {
        guard !UserDefaults.standard.bool(forKey: "journey.demo.enabled") else {
            disconnect()
            return
        }
        let config = settings
        guard isConfigured else {
            connection = .notConfigured
            lastError = JL("أدخل إعدادات MQTT أولاً", "Enter MQTT settings first")
            return
        }

        BackgroundLog.log("server connect (was \(connection))")
        client?.disconnect()
        subscribedCloudDeviceID = nil
        let mqtt = CocoaMQTT(
            clientID: "journey-ios-\(UUID().uuidString)",
            host: config.host,
            port: config.port
        )
        mqtt.username = config.username.isEmpty ? nil : config.username
        mqtt.password = config.password.isEmpty ? nil : config.password
        mqtt.enableSSL = true
        mqtt.manuallyEvaluateTrust = false
        mqtt.keepAlive = 30
        mqtt.autoReconnect = true
        // 2.4.127: the default back-off doubles up to 128 s, so after a few
        // failures in the background the app waited minutes to come back.
        mqtt.autoReconnectTimeInterval = 1
        mqtt.maxAutoReconnectTimeInterval = 8
        connection = .connecting
        connectStartedAt = Date()
        if cloudWatchdog == nil {
            cloudWatchdog = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in
                Task { @MainActor in
                    let s = MQTTService.shared
                    s.ensureCloudConnected(staleAfter: 20)
                    BackgroundLog.shared.noteAlive(connected: s.connection == .connected)
                    CarWatch.shared.tick()
                    if s.connection == .connected, let c = s.client, let id = s.subscribedCloudDeviceID {
                        BackgroundLog.shared.upload(using: c, deviceID: id)
                    }
                }
            }
        }

        mqtt.didConnectAck = { [weak self] mqtt, ack in
            DispatchQueue.main.async {
                guard let self, self.client === mqtt else { return }
                if ack == .accept {
                    self.connection = .connected
                    self.lastCloudWatchAt.removeAll()
                    self.lastError = nil
                    // Subscribe only to the selected vehicle. EMQX restricts journey_app
                    // to its assigned device topic; a wildcard subscription is denied.
                    self.subscribeToSelectedVehicle(using: mqtt)
                    BackgroundLog.log("server connected")
                    if let id = self.subscribedCloudDeviceID {
                        BackgroundLog.shared.upload(using: mqtt, deviceID: id, force: true)
                    }
                } else {
                    BackgroundLog.log("server refused \(ack)")
                    self.connection = .disconnected
                    self.lastError = JL("رفض خادم MQTT الاتصال: \(ack)", "MQTT server refused connection: \(ack)")
                }
            }
        }

        mqtt.didReceiveMessage = { [weak self] _, message, _ in
            let parts = message.topic.split(separator: "/")
            guard !message.retained, parts.count == 4, parts[0] == "journey" else { return }
            if parts[2] == "ota", parts[3] == "ack", let payload = message.string {
                DispatchQueue.main.async {
                    guard let self, self.client === mqtt else { return }
                    self.receiveFirmwareAck(payload, deviceID: String(parts[1]))
                }
                return
            }
            if parts[2] == "telemetry", parts[3] == "events", let payload = message.string {
                DispatchQueue.main.async {
                    guard let self, self.client === mqtt else { return }
                    self.receiveCloudEvent(payload, deviceID: String(parts[1]))
                }
                return
            }
            if parts[2] == "track", parts[3] == "care", let payload = message.string {
                DispatchQueue.main.async {
                    guard let self, self.client === mqtt else { return }
                    CareSync.shared.receive(payload, deviceID: String(parts[1]))
                }
                return
            }
            if parts[2] == "track", parts[3] == "chunk", let payload = message.string {
                DispatchQueue.main.async {
                    guard let self, self.client === mqtt else { return }
                    self.receiveTrackChunk(payload, deviceID: String(parts[1]))
                }
                return
            }
            if parts[2] == "diagnostics", parts[3] == "chunk", let payload = message.string {
                DispatchQueue.main.async {
                    guard let self, self.client === mqtt else { return }
                    self.receiveDiagnosticChunk(payload, deviceID: String(parts[1]))
                }
                return
            }
            guard parts[2] == "telemetry", parts[3] == "state",
                  let data = message.string?.data(using: .utf8),
                  let state = try? JSONDecoder().decode(VehicleState.self, from: data)
            else { return }
            let deviceID = String(parts[1])
            DispatchQueue.main.async {
                guard let self, self.client === mqtt else { return }
                self.lastCloudStateAt[deviceID] = Date()
                self.receive(state, from: deviceID, transport: .cloud)
            }
        }

        // 2.4.129: answer to the foreground liveness ping.
        mqtt.didReceivePong = { [weak self] pinged in
            DispatchQueue.main.async {
                guard let self, self.client === pinged else { return }
                self.pongPending = false
            }
        }

        mqtt.didDisconnect = { [weak self] _, error in
            DispatchQueue.main.async {
                guard let self, self.client === mqtt else { return }
                BackgroundLog.log("server disconnected: \(error?.localizedDescription ?? "no error")")
                self.connection = .disconnected
                self.lastCloudStateAt.removeAll()
            }
        }

        client = mqtt
        _ = mqtt.connect()
    }

    /// Refresh the cloud telemetry subscription when the selected vehicle changes.
    /// This is also called after every successful MQTT reconnect.
    func refreshVehicleSubscription() {
        guard connection == .connected, let client else { return }
        subscribeToSelectedVehicle(using: client)
    }

    private func subscribeToSelectedVehicle(using mqtt: CocoaMQTT) {
        guard let deviceID = DeviceStore().selectedDevice?.deviceID,
              !deviceID.isEmpty,
              !deviceID.contains("/") && !deviceID.contains("+") && !deviceID.contains("#")
        else {
            lastError = JL("اختَر سيارة صحيحة حتى يتم الاشتراك ببياناتها عبر MQTT",
                           "Select a valid vehicle to subscribe to MQTT telemetry")
            return
        }
        if let previousID = subscribedCloudDeviceID, previousID != deviceID,
           !DeviceStore().devices.contains(where: { $0.deviceID == previousID }) {
            mqtt.unsubscribe("journey/\(previousID)/telemetry/state")
            mqtt.unsubscribe("journey/\(previousID)/diagnostics/chunk")
            mqtt.unsubscribe("journey/\(previousID)/ota/ack")
            mqtt.unsubscribe("journey/\(previousID)/track/chunk")
            mqtt.unsubscribe("journey/\(previousID)/track/care")
            mqtt.unsubscribe("journey/\(previousID)/telemetry/events")
            lastCloudStateAt.removeValue(forKey: previousID)
        }
        subscribedCloudDeviceID = deviceID
        // 2.4.152: every saved car, so alerts arrive for all of them.
        var ids = DeviceStore().devices.map(\.deviceID).filter {
            !$0.isEmpty && !$0.contains("/") && !$0.contains("+") && !$0.contains("#")
        }
        if !ids.contains(deviceID) { ids.insert(deviceID, at: 0) }
        for id in ids {
            mqtt.subscribe("journey/\(id)/telemetry/state", qos: .qos1)
            mqtt.subscribe("journey/\(id)/diagnostics/chunk", qos: .qos1)
            mqtt.subscribe("journey/\(id)/ota/ack", qos: .qos1)
            mqtt.subscribe("journey/\(id)/track/chunk", qos: .qos1)
            mqtt.subscribe("journey/\(id)/track/care", qos: .qos1)
            mqtt.subscribe("journey/\(id)/telemetry/events", qos: .qos1)
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.requestMissedEvents()
            self?.requestTrackSync(deviceID)
            CareSync.shared.syncIfStale(deviceID)
        }
    }

    // MARK: trip history (firmware 13.36+)
    private var trackSyncID: String?
    private var trackSyncBuffer: [TrackPoint] = []
    /// 2.4.292: points are drawn as they arrive, not only at the end.
    private var trackSyncShown = 0
    /// Car whose last 48 h are re-read once the new points are in.
    private var trackRecheck: String?

    /// Asks the main board for the points it recorded since the last sync.
    /// 2.4.237: at most every 30 minutes on its own (opening the map or the app).
    private var lastAutoTrackSyncAt = Date.distantPast
    func refreshTrack(_ deviceID: String) {
        guard Date().timeIntervalSince(lastAutoTrackSyncAt) > 1800 else { return }
        lastAutoTrackSyncAt = Date()
        requestTrackSync(deviceID)
    }

    /// 2.4.270: the line on the map was cutting across buildings where live
    /// positions were lost; the board has them, so ask from just before the hole.
    private var lastHoleSyncAt = Date.distantPast
    private var holeFrom: [String: TimeInterval] = [:]
    func fillTrackHole(_ deviceID: String, from: TimeInterval) {
        holeFrom[deviceID] = min(holeFrom[deviceID] ?? from, from)
        let wait = 45 - Date().timeIntervalSince(lastHoleSyncAt)
        guard wait <= 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.5) { [weak self] in
                guard let self, let t = self.holeFrom[deviceID] else { return }
                self.fillTrackHole(deviceID, from: t)
            }
            return
        }
        guard let t = holeFrom.removeValue(forKey: deviceID), t > 60 else { return }
        lastHoleSyncAt = Date()
        requestTrackSync(deviceID, after: UInt32(t - 60))
    }

    func requestTrackSync(_ deviceID: String, after: UInt32? = nil) {
        let id = UUID().uuidString
        trackSyncID = id
        trackSyncBuffer = []
        trackSyncShown = 0
        // 2.4.292: the board sends oldest first, so ask for what is new first;
        // the 48 h re-read follows it.
        let mark = TripStore.shared.lastSynced(deviceID)
        let twoDaysAgo = UInt32(max(0, Date().timeIntervalSince1970 - 172800))
        var since = after
        if since == nil {
            if mark > twoDaysAgo { since = mark - 60; trackRecheck = deviceID }
            else { since = mark }
        }
        let packet: [String: Any] = ["schema": 1, "action": "track_get", "id": id,
                                     "phoneID": AppConfig.phoneID,
                                     "since": Int(since ?? 0)]
        if publishFirmwarePacket(packet, to: deviceID) {
            TripStore.shared.syncStatus = JL("مزامنة المسار…", "Syncing trips…")
        }
    }

    private func receiveTrackChunk(_ payload: String, deviceID: String) {
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = json["id"] as? String, id == trackSyncID else { return }
        if let b64 = json["tr"] as? String {
            trackSyncBuffer.append(contentsOf: TripStore.decodeBatch(b64))
            // The first batch at once, then every few, to keep the map smooth.
            if trackSyncShown == 0 || trackSyncBuffer.count - trackSyncShown >= 384 {
                TripStore.shared.merge(deviceID: deviceID, history: Array(trackSyncBuffer[trackSyncShown...]), save: false)
                trackSyncShown = trackSyncBuffer.count
            }
            TripStore.shared.syncStatus = JL("مزامنة المسار", "Syncing trips") + " \(trackSyncBuffer.count)"
            return
        }
        guard json["done"] as? Bool == true else { return }
        let received = trackSyncBuffer
        trackSyncBuffer = []
        trackSyncShown = 0
        TripStore.shared.merge(deviceID: deviceID, history: received)
        // Move the mark only when every point the board counted really arrived.
        let sent = (json["n"] as? NSNumber)?.intValue ?? received.count
        if received.count >= sent, let last = received.map(\.t).max() { TripStore.shared.setLastSynced(deviceID, UInt32(last)) }
        TripStore.shared.syncStatus = received.isEmpty ? "" : JL("تمت مزامنة ", "Synced ") + "\(received.count)"
        if json["more"] as? Bool == true, let last = received.map(\.t).max() { requestTrackSync(deviceID, after: UInt32(last)) }
        else if trackRecheck == deviceID {
            trackRecheck = nil
            requestTrackSync(deviceID, after: UInt32(max(0, Date().timeIntervalSince1970 - 172800)))
        }
    }

    /// Demo must suspend the underlying CoreBluetooth session, not just UI commands.
    func setDemoMode(_ enabled: Bool) {
        if enabled {
            bluetooth.suspendForDemo()
            disconnect()
        } else {
            bluetooth.resumeFromDemo()
        }
    }

    /// 2.4.127: reconnect without waiting for a dead socket to time out.
    /// Foreground calls use a short window: if no state arrived in that time
    /// the old socket is assumed dead (iOS closes it while suspended).
    /// The background watchdog only reconnects when the link is down.
    func ensureCloudConnected(staleAfter: TimeInterval = 4) {
        guard isConfigured, !UserDefaults.standard.bool(forKey: "journey.demo.enabled") else { return }
        if connection == .connected {
            requestMissedEvents()
            if let id = subscribedCloudDeviceID { CareSync.shared.syncIfStale(id) }
        }
        if connection == .connecting, let started = connectStartedAt,
           Date().timeIntervalSince(started) < 10 { return }
        if connection == .connected, let live = client {
            if let newest = lastCloudStateAt.values.max(),
               Date().timeIntervalSince(newest) < staleAfter { return }
            if staleAfter > 10 { return }
            // 2.4.129: the link looks idle, not necessarily dead. Ping the
            // server and reconnect only if no answer comes within 3 s, so
            // opening the app no longer drops a working connection.
            if pongPending { return }
            pongPending = true
            live.ping()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, self.pongPending, self.client === live else { return }
                self.pongPending = false
                self.connect()
            }
            return
        }
        connect()
    }

    /// 2.4.127: vehicle events the ESP publishes to the server (engine start,
    /// keyless lock/unlock, warnings). Over Bluetooth the same events arrive
    /// with an ACK id, so skip them here while the phone is linked.
    private func receiveCloudEvent(_ payload: String, deviceID: String) {
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["event"] as? String, !type.isEmpty
        else { return }
        let now = Date()
        var date = now
        var id: String
        // 2.4.237 (firmware 13.69): events carry the board's own id and their
        // age, and can be sent again, so nothing is lost while the app sleeps.
        if let boardID = obj["id"] as? String, !boardID.isEmpty {
            let age = (obj["ageSeconds"] as? NSNumber)?.doubleValue ?? 0
            if age > 6 * 3600 || (type.hasPrefix("keyless_presence") && age > 120) { return }
            date = now.addingTimeInterval(-age)
            id = boardID    // same id as over Bluetooth, so it alerts once
        } else {
            guard !bluetooth.isConnected(to: deviceID) else { return }
            if let last = lastCloudEventAt[type], now.timeIntervalSince(last) < 30 { return }
            lastCloudEventAt[type] = now
            let uptime = (obj["uptimeSeconds"] as? NSNumber)?.intValue ?? Int(now.timeIntervalSince1970)
            id = "cloud.\(deviceID).\(type).\(uptime)"
        }
        _ = VehicleNotificationService.shared.notifyVehicleEvent(
            id: id,
            type: type,
            text: obj["text"] as? String ?? "",
            vehicleName: CarProfiles.name(deviceID),
            date: date,
            coolantC: (obj["coolantC"] as? NSNumber)?.intValue,
            deviceID: deviceID
        )
    }

    /// Ask the board to send its stored events again (at most every 2 minutes).
    private var lastEventsRequestAt = Date.distantPast
    func requestMissedEvents() {
        guard let selected = subscribedCloudDeviceID,
              Date().timeIntervalSince(lastEventsRequestAt) > 120 else { return }
        // 2.4.257: every saved car, not only the one on screen.
        for deviceID in Set(CarProfiles.all.map(\.deviceID) + [selected]) where !deviceID.isEmpty {
            let packet: [String: Any] = ["schema": 1, "action": "events_get", "id": UUID().uuidString,
                                         "phoneID": AppConfig.phoneID]
            if publishFirmwarePacket(packet, to: deviceID) { lastEventsRequestAt = Date() }
        }
    }

    func disconnect() {
        client?.disconnect()
        client = nil
        subscribedCloudDeviceID = nil
        lastCloudStateAt.removeAll()
        connection = isConfigured ? .disconnected : .notConfigured
    }

    func state(for deviceID: String) -> VehicleState {
        if let state = vehicles[deviceID] { return state }
        return cachedOwnerState(for: deviceID) ?? VehicleState()
    }

    /// 2.4.138: data saving. The ESP sends its full state to the server every
    /// second only while an app on screen asks for it, so ask every 20 s while
    /// the app is open and the car is not linked over Bluetooth.
    private var lastCloudWatchAt: [String: Date] = [:]
    private var cloudWatchSince: [String: Date] = [:]
    private func keepCloudWatch(_ now: Date) {
        guard UIApplication.shared.applicationState == .active,
              connection == .connected, let client,
              !defaults.bool(forKey: "journey.demo.enabled") else {
            cloudWatchSince.removeAll(); lastCloudWatchAt.removeAll(); return
        }
        for deviceID in vehicles.keys where cloudPathAvailable(for: deviceID) {
            if bluetooth.isConnected(to: deviceID) { cloudWatchSince[deviceID] = nil; lastCloudWatchAt[deviceID] = nil; continue }
            if let last = lastCloudWatchAt[deviceID], now.timeIntervalSince(last) < 20 { continue }
            guard let data = try? JSONEncoder().encode(VehicleCommand(action: .cloudWatch)),
                  let json = String(data: data, encoding: .utf8) else { continue }
            client.publish(AppConfig.commandTopic(for: deviceID), withString: json, qos: .qos0, retained: false)
            lastCloudWatchAt[deviceID] = now
            if cloudWatchSince[deviceID] == nil { cloudWatchSince[deviceID] = now }
        }
    }

    private func cloudPathAvailable(for deviceID: String) -> Bool {
        // A live authenticated broker session can publish commands even when
        // the ESP telemetry is delayed or temporarily unavailable. Requiring
        // a state packet in the last 12 seconds incorrectly disabled 4G
        // control immediately after the iPhone BLE link dropped.
        guard connection == .connected, client != nil,
              !deviceID.isEmpty,
              !deviceID.contains("/"), !deviceID.contains("+"), !deviceID.contains("#")
        else { return false }
        return true
    }

    private func isKeylessAction(_ action: BenchAction) -> Bool {
        switch action {
        case .keylessUnlock, .keylessLock, .keylessPresence, .keylessConfig, .cloudConfig:
            return true
        default:
            return false
        }
    }

    private var connectionPriorityOrder: [String] {
        let raw = defaults.string(forKey: "journey.settings.connectionPriority") ?? "BLE,CELLULAR"
        let parsed = raw.split(separator: ",").map { String($0) }
        let allowed = ["BLE", "CELLULAR"]
        let clean = parsed.filter { allowed.contains($0) }
        return clean.count == 2 && Set(clean).count == 2 ? clean : ["BLE", "CELLULAR"]
    }

    private func cloudRouteMatches(_ route: String, deviceID: String) -> Bool {
        guard cloudPathAvailable(for: deviceID), let state = vehicles[deviceID] else { return false }
        return state.internetRoute == route
    }

    @discardableResult
    private func sendByConfiguredPriority(_ command: VehicleCommand, to deviceID: String) -> Bool {
        guard !defaults.bool(forKey: "journey.demo.enabled") else { return false }

        // The FRESH bench firmware does not implement old JSON commands.
        // Never route old remote, OTA, or keyless actions to it or through cloud.
        if bluetooth.isFresh(to: deviceID) || freshStatuses[deviceID] != nil {
            lastError = JL("هذه نسخة FRESH للفحص ولا تدعم أوامر السيارة القديمة", "FRESH bench firmware does not support legacy vehicle commands")
            return false
        }

        // Proximity/keyless presence must stay local to prevent remote presence spoofing.
        if isKeylessAction(command.action) {
            guard bluetooth.isConnected(to: deviceID),
                  bluetooth.send(command, to: deviceID) else { return false }
            lastCommand = command.action
            lastCommandAt = Date()
            record(command.action)
            lastError = nil
            return true
        }

        // PARALLEL (2.4.85): send over every path that is up at the same time.
        // BLE goes straight to the ESP; the broker reaches it over its 4G.
        // The ESP runs each command id once (v12.89+), so whichever copy
        // arrives first wins and the other is ignored. This way a SIM without
        // Internet, or a dropped BLE link, never swallows a command.
        var sentBLE = false
        if bluetooth.isConnected(to: deviceID), bluetooth.send(command, to: deviceID) {
            sentBLE = true
            lastCommand = command.action
            lastCommandAt = Date()
            record(command.action)
            lastError = nil
        }
        let sentCloud = publishCloud(command, to: deviceID)
        if sentBLE || sentCloud { return true }
        lastError = JL("لا يوجد اتصال مؤكد بالسيارة عبر الإنترنت أو البلوتوث", "No confirmed vehicle connection over Internet or Bluetooth")
        return false
    }

    func saveConnectionPriority(_ order: [String], to deviceID: String) -> Bool {
        guard order.count == 2, Set(order) == Set(["BLE", "CELLULAR"]) else {
            lastError = JL("ترتيب الاتصال غير صحيح", "Invalid connection order")
            return false
        }
        defaults.set(order.joined(separator: ","), forKey: "journey.settings.connectionPriority")
        let command = VehicleCommand(
            action: .connectionPriority,
            connectionPriority: ESPConnectionPriority(order: order)
        )
        return sendByConfiguredPriority(command, to: deviceID)
    }

    @discardableResult
    private func publishCloud(_ command: VehicleCommand, to deviceID: String) -> Bool {
        guard !defaults.bool(forKey: "journey.demo.enabled") else { return false }
        guard cloudPathAvailable(for: deviceID), let client else { return false }
        do {
            let data = try JSONEncoder().encode(command)
            guard let json = String(data: data, encoding: .utf8) else { return false }
            client.publish(AppConfig.commandTopic(for: deviceID), withString: json, qos: .qos1, retained: false)
            lastCommand = command.action
            lastCommandAt = Date()
            record(command.action)
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    /// FRESH V0.1.1 uses authenticated local BLE only for owner operations.
    @discardableResult
    func freshStatusRequest(for deviceID: String) -> Bool {
        bluetooth.sendFresh("STATUS", to: deviceID)
    }

    @discardableResult
    func freshJoinRequest(for deviceID: String) -> Bool {
        bluetooth.sendFresh("JOIN|iPhone", to: deviceID)
    }

    @discardableResult
    func freshReviewRequest(token: String, approve: Bool, for deviceID: String) -> Bool {
        guard freshIdentities[deviceID]?.admin == true,
              token.count == 16,
              token.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789abcdefABCDEF").contains($0) }) else {
            freshMessages[deviceID] = JL("ليست لديك صلاحية الموافقة على الطلب", "You are not authorized to review this request")
            return false
        }
        let ok = bluetooth.sendFresh((approve ? "APPROVE|" : "REJECT|") + token, to: deviceID)
        if ok {
            freshMessages[deviceID] = JL("أُرسل القرار — بانتظار تأكيد البورد", "Decision sent — awaiting board confirmation")
        }
        return ok
    }

    /// Registers the selected ESP32 for BLE background reconnection.
    func prepareBluetooth(for deviceID: String) {
        guard !defaults.bool(forKey: "journey.demo.enabled") else { return }
        restoreCachedOwnerStateIfNeeded(for: deviceID)
        bluetooth.prepareConnection(to: deviceID)
    }

    /// Reconnect immediately when the app returns to the foreground. This is
    /// separate from sending a vehicle command, so the status becomes connected
    /// before the user touches any control.
    func resumeBluetooth(for deviceID: String) {
        guard !defaults.bool(forKey: "journey.demo.enabled") else { return }
        restoreCachedOwnerStateIfNeeded(for: deviceID)
        bluetooth.resumeConnection(to: deviceID)
    }

    @discardableResult
    func send(_ action: BenchAction, to deviceID: String) -> Bool {
        guard !UserDefaults.standard.bool(forKey: "journey.demo.enabled") else { return false }
        guard !deviceID.isEmpty else {
            lastError = JL("أضف سيارتك أولاً", "Add your car first")
            return false
        }
        let command = VehicleCommand(action: action)
        if sendByConfiguredPriority(command, to: deviceID) { return true }
        lastError = JL("لا يوجد مسار اتصال متاح حسب الأولوية المحددة", "No connection route is available in the selected order")
        return false
    }

    /// Saves the desired smart-entry behaviour in the ESP32.  The ESP32 must
    /// still enforce authenticated BLE and its own RSSI calibration.
    @discardableResult
    func sendKeylessConfig(_ config: KeylessEntryConfig, to deviceID: String) -> Bool {
        guard !UserDefaults.standard.bool(forKey: "journey.demo.enabled") else { return false }
        if bluetooth.isFresh(to: deviceID) || freshStatuses[deviceID] != nil {
            lastError = JL("الكيليس التلقائي غير مفعّل بإصدار FRESH التجريبي", "Automatic keyless is disabled in FRESH bench firmware")
            return false
        }
        bluetooth.configureKeyless(config, for: deviceID)
        let command = VehicleCommand(action: .keylessConfig, keyless: config)

        // Keyless configuration remains BLE-first by design.
        if bluetooth.isConnected(to: deviceID), bluetooth.send(command, to: deviceID) {
            lastCommand = .keylessConfig
            lastCommandAt = Date()
            record(.keylessConfig)
            lastError = nil
            return true
        }
        if publishCloud(command, to: deviceID) { return true }

        lastError = JL("تعذر إرسال إعدادات الدخول الذكي", "Could not send smart entry settings")
        return false
    }

    @discardableResult
    func sendESPSettings(_ settings: ESPRuntimeSettings, to deviceID: String) -> Bool {
        sendESPCommand(VehicleCommand(action: .espSettings, espSettings: settings), to: deviceID)
    }

    // MQTT OTA transport groundwork. Never transmit until the ESP explicitly
    // advertises support for this protocol; older KR17 builds cannot consume it.
    // A QoS1 broker receipt is not an ESP flash-write acknowledgement.
    struct FirmwareChunk: Encodable {
        let protocolVersion: Int
        let transferID: String
        let index: Int
        let total: Int
        let sha256: String
        let payloadHex: String
    }

    private func makeFirmwareChunks(_ firmware: Data, sha256: String) -> [FirmwareChunk]? {
        guard (262_144...3_145_728).contains(firmware.count),
              sha256.count == 64,
              sha256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        let transferID = UUID().uuidString
        let chunkSize = 128 // fits constrained modem MQTT packet buffers with envelope
        let count = (firmware.count + chunkSize - 1) / chunkSize
        return stride(from: 0, to: firmware.count, by: chunkSize).enumerated().map { index, offset in
            let end = min(offset + chunkSize, firmware.count)
            let hex = firmware[offset..<end].map { String(format: "%02x", $0) }.joined()
            return FirmwareChunk(protocolVersion: 1, transferID: transferID,
                                 index: index, total: count, sha256: sha256, payloadHex: hex)
        }
    }

    /// Preflight only. Transport remains disabled until the ESP has a matching
    /// receiver, per-chunk acknowledgements, rollback and hash verification.
    func preflightFirmwareTransfer(_ firmware: Data, sha256: String, to deviceID: String) -> String {
        guard connection == .connected, cloudPathAvailable(for: deviceID) else {
            return JL("مسار الإنترنت غير جاهز", "Cloud connection unavailable")
        }
        guard let chunks = makeFirmwareChunks(firmware, sha256: sha256) else {
            return JL("ملف التحديث أو SHA-256 غير صالح", "Invalid firmware or SHA-256")
        }
        return JL("الملف جاهز (\\(chunks.count) دفعة)، لكن مستقبل OTA على البورد غير مفعّل بعد",
                  "File ready (\\(chunks.count) chunks); board OTA receiver not yet enabled")
    }

    @discardableResult
    func sendFirmwareURL(_ url: String, to deviceID: String) -> Bool {
        sendESPCommand(VehicleCommand(action: .otaURL, firmwareURL: url), to: deviceID)
    }

    @discardableResult
    func sendESPCommand(_ command: VehicleCommand, to deviceID: String) -> Bool {
        guard !UserDefaults.standard.bool(forKey: "journey.demo.enabled") else { return false }
        if sendByConfiguredPriority(command, to: deviceID) {
            applyLocal(command.action, to: deviceID)
            return true
        }
        lastError = JL("تعذر الاتصال بالبورد حسب الأولوية المحددة", "Could not connect to the board using the selected order")
        return false
    }

    /// v12.37: commands never fake vehicle/remote state locally.
    /// The ESP state packet is authoritative, so the key icon and notifications
    /// change only when the real remote-power GPIO changes on the ESP.
    private func applyLocal(_ action: BenchAction, to deviceID: String) {
        // v12.38: intentionally no optimistic UI mutation. The ESP is the only
        // source of truth for connection, remote power and button feedback.
    }

    func isButtonActive(_ button: String, for deviceID: String) -> Bool {
        // A local tap or old event name cannot prove an active ESP output.
        guard let state = vehicles[deviceID], state.online,
              let receivedAt = lastFeedbackAt[deviceID],
              Date().timeIntervalSince(receivedAt) <= 1.5 else { return false }
        if let state = vehicles[deviceID] {
            switch button {
            case "lock": if state.feedbackLock { return true }
            case "unlock": if state.feedbackUnlock { return true }
            case "start": if state.feedbackStart { return true }
            case "alarm": if state.feedbackAlarm { return true }
            default: break
            }
        }
        return false
    }

    private func updateButtonFeedback(event: String, deviceID: String) {
        func set(_ button: String, active isActive: Bool) {
            var buttons = buttonFeedback[deviceID] ?? []
            let key = "\(deviceID)|\(button)"
            if isActive {
                buttons.insert(button)
                let token = UUID()
                feedbackGeneration[key] = token
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(2.2))
                    guard let self, self.feedbackGeneration[key] == token else { return }
                    var latest = self.buttonFeedback[deviceID] ?? []
                    latest.remove(button)
                    self.buttonFeedback[deviceID] = latest
                    self.feedbackGeneration.removeValue(forKey: key)
                }
            } else {
                buttons.remove(button)
                feedbackGeneration.removeValue(forKey: key)
            }
            buttonFeedback[deviceID] = buttons
        }

        switch event {
        case "remote_button_lock_on": set("lock", active: true)
        case "remote_button_lock_off": set("lock", active: false)
        case "remote_button_unlock_on": set("unlock", active: true)
        case "remote_button_unlock_off": set("unlock", active: false)
        case "remote_button_start_on": set("start", active: true)
        case "remote_button_start_off": set("start", active: false)
        case "remote_button_alarm_on": set("alarm", active: true)
        case "remote_button_alarm_off": set("alarm", active: false)
        default: break
        }
    }

    // Vehicle telemetry is cloud-authoritative. BLE stays a small, independent
    // control plane for owner enrolment, keyless state and local event delivery.
    // Older ESP firmware may still *transmit* telemetry over BLE until updated;
    // the iPhone intentionally does not decode/merge that into the dashboard.
    private enum VehicleTransport { case ble, cloud }

    private func receive(_ state: VehicleState, from deviceID: String, transport: VehicleTransport) {
        CarPresence.note(state, deviceID: deviceID)
        if transport == .ble {
            // 2.4.86: also accept the ESP health packet (chip temperature,
            // battery, firmware) and the cellular state over BLE, so the ESP
            // status screen works without Internet. Dashboard/OBD/body/GPS
            // streams stay cloud-only.
            let localControlPacket = state.ownerStatePacket || state.coreStatePacket || state.vehicleEventPacket
                || state.espHealthPacket || state.cellularStatePacket
                // 2.4.90: OBD/CAN telemetry too, so engine, doors, lights and
                // turn signals show in the car without Internet/MQTT.
                || state.obdTelemetryPacket
                // 2.4.93: and the CAN body packet (doors, lock, lights, signals).
                || state.bodyStatePacket
                // 2.4.118: and the 1 s GPS packet, so location works without Internet.
                || state.gpsStatePacket
            guard localControlPacket else { return }
        }
        defer { syncSelectedWidget() }
        if !state.partialState { lastFullAt[deviceID] = Date() }
        if state.lastEvent == "rejected_unknown_phone" && (state.coreStatePacket || !state.partialState) {
            remotePowerRejections[deviceID, default: 0] += 1
        }
        if state.feedbackStatePresent && (!state.partialState || state.coreStatePacket) {
            lastFeedbackAt[deviceID] = Date()
        }
        if state.remotePowerStatePresent && (!state.partialState || state.coreStatePacket) {
            remotePowerUpdates[deviceID, default: 0] += 1
        }
        let previous = vehicles[deviceID] ?? cachedOwnerState(for: deviceID)
        // Capture button edges before lastEvent is replaced by the following core packet.

        if state.vehicleEventPacket {

            if state.vehicleEventType == "engine_stopped_obd", (previous?.speedKph ?? 0) > 5 {
                if !state.vehicleEventId.isEmpty {
                    _ = sendESPCommand(
                        VehicleCommand(action: .eventAck, ownerTarget: state.vehicleEventId),
                        to: deviceID
                    )
                }
                lastStateAt[deviceID] = Date()
                return
            }

            if state.vehicleEventType == "engine_started_obd", (previous?.rpm ?? 0) > 300 {
                if !state.vehicleEventId.isEmpty {
                    _ = sendESPCommand(
                        VehicleCommand(action: .eventAck, ownerTarget: state.vehicleEventId),
                        to: deviceID
                    )
                }
                lastStateAt[deviceID] = Date()
                return
            }

            // BLE event delivery works without Internet. The ESP keeps this
            // event in NVS and replays it until this iPhone acknowledges it.
            let accepted = VehicleNotificationService.shared.notifyVehicleEvent(
                id: state.vehicleEventId,
                type: state.vehicleEventType,
                text: state.vehicleEventText,
                vehicleName: CarProfiles.name(deviceID),
                date: state.vehicleEventAgeSeconds.map { Date().addingTimeInterval(-$0) },
                deviceID: deviceID,
                currentCoolantC: previous?.coolantC
            )
            if accepted, !state.vehicleEventId.isEmpty {
                _ = sendESPCommand(
                    VehicleCommand(action: .eventAck, ownerTarget: state.vehicleEventId),
                    to: deviceID
                )
            }
            lastStateAt[deviceID] = Date()
            return
        }

        if state.espHealthPacket {
            var merged = previous ?? VehicleState()
            merged.online = true
            merged.firmwareVersion = state.firmwareVersion
            merged.espTemperatureC = state.espTemperatureC
            merged.bleTemperatureC = state.bleTemperatureC
            merged.bleFirmwareVersion = state.bleFirmwareVersion
            merged.espBatteryVoltage = state.espBatteryVoltage
            merged.espBatteryPercent = state.espBatteryPercent
            merged.espBatteryPowerState = state.espBatteryPowerState
            merged.espBatteryRate = state.espBatteryRate
            merged.espTempWarningC = state.espTempWarningC
            merged.espSeenRssi = state.espSeenRssi
            merged.espThermalLevel = state.espThermalLevel
            merged.espResetReason = state.espResetReason
            vehicles[deviceID] = merged
            lastHealthAt[deviceID] = Date()
            lastStateAt[deviceID] = Date()
            return
        }
        if !state.partialState { lastHealthAt[deviceID] = Date() }

        if state.ownerStatePacket {
            var merged = previous ?? VehicleState()
            merged.online = bluetooth.isConnected(to: deviceID) || state.online
            // A transient zero-owner packet must not downgrade an existing verified owner.
            // The ESP remains authoritative once a non-empty owner snapshot arrives.
            let previousHasOwner = (previous?.authorizedPhoneCount ?? 0) > 0
            let incomingOwnerEmpty = state.authorizedPhoneCount == 0 && !state.trustedPhoneConfigured
            if !(previousHasOwner && incomingOwnerEmpty) {
                merged.trustedPhoneConfigured = state.trustedPhoneConfigured
                merged.authorizedPhoneCount = state.authorizedPhoneCount
                if !state.ownerAdminPhone.isEmpty || incomingOwnerEmpty { merged.ownerAdminPhone = state.ownerAdminPhone }
            }
            if !state.ownerList.isEmpty { merged.ownerList = state.ownerList }
            merged.pendingOwnerPhone = state.pendingOwnerPhone
            // The device-list packet carries no event or uptime: keep the known ones.
            if !state.lastEvent.isEmpty { merged.lastEvent = state.lastEvent }
            if state.uptimeSeconds > 0 { merged.uptimeSeconds = state.uptimeSeconds }
            merged.ownerStateKnown = true
            if let rssi = bluetoothRSSIByDevice[deviceID] { merged.bluetoothRSSI = rssi }
            vehicles[deviceID] = merged
            persistOwnerState(merged, for: deviceID)
            lastStateAt[deviceID] = Date()
            return
        }

        // Packet freshness is separate from owner/keyless heartbeat freshness.
        if state.obdTelemetryPacket { lastObdAt[deviceID] = Date() }
        if state.bodyStatePacket { lastBodyAt[deviceID] = Date() }
        if !state.partialState {
            lastObdAt[deviceID] = Date()
            lastBodyAt[deviceID] = Date()
        }

        if state.partialState, var merged = previous {
            // v12.38: partial packets are typed. A keyless/core packet must never
            // erase OBD telemetry, and an OBD packet must never erase keyless state.
            if state.bodyStatePacket {
                lastBodyAt[deviceID] = Date()
                // 2.4.91: keep the last known reading. A stale (invalid) field in
                // this packet never wipes a value the car reported earlier.
                if state.doorsValid {
                    merged.doorOpenMask = state.doorOpenMask; merged.doorKnownMask = state.doorKnownMask
                    merged.doorsValid = true
                    merged.simulatedDoorsOpen = state.simulatedDoorsOpen
                    merged.simulatedLocked = state.simulatedLocked
                    // 2.4.92: the compact BLE body packet carries the CAN lock
                    // bit as "lk" with doors validity "dv" (both from 0x334).
                    merged.canLockValid = true
                    merged.canLocked = state.simulatedLocked
                }
                if state.canLockValid {
                    merged.canLockValid = true
                    merged.canLocked = state.canLocked
                }
                if merged.canLockValid { persistLock(merged, for: deviceID) }
                if state.lightsValid {
                    merged.lightsValid = true
                    merged.headlightsOn = state.headlightsOn
                    merged.lightsAuto = state.lightsAuto
                    merged.parkingLightsOn = state.parkingLightsOn; merged.parkingLightsValid = state.parkingLightsValid
                }
                merged.turnsValid = state.turnsValid
                merged.leftSignalOn = state.turnsValid && state.leftSignalOn
                merged.rightSignalOn = state.turnsValid && state.rightSignalOn
                merged.readDiagnostics = state.readDiagnostics
            } else if state.coreStatePacket {
                merged.online = bluetooth.isConnected(to: deviceID) || state.online
                if state.remotePowerStatePresent {
                    merged.remotePowered = state.remotePowered
                }
                // v12.51: some compact core packets can arrive while rp is stale/omitted.
                // The ESP event is authoritative for the real BD140 output, so keep
                // the remote-power button green from *_on until *_off.
                switch state.remotePowerStatePresent ? "" : state.lastEvent {
                case "remote_power_on", "remote_power_actual_on":
                    merged.remotePowered = true
                case "remote_power_off", "remote_power_actual_off":
                    merged.remotePowered = false
                default:
                    break
                }
                if !merged.doorsValid { merged.simulatedLocked = state.simulatedLocked }
                // Live body/engine fields are owned by their dedicated packets.
                // v12.66 body state is decoded by ESP from confirmed Journey CAN IDs.
                if transport == .cloud {
                    merged.bcmStateValid = state.bcmStateValid
                    if state.bcmStateValid && !merged.turnsValid && !merged.lightsValid {
                        merged.headlightsOn = state.headlightsOn
                        merged.leftSignalOn = state.leftSignalOn
                        merged.rightSignalOn = state.rightSignalOn
                    }
                }
                merged.feedbackLock = state.feedbackLock
                merged.feedbackUnlock = state.feedbackUnlock
                merged.feedbackStart = state.feedbackStart
                merged.feedbackAlarm = state.feedbackAlarm
                // Keep event-driven feedback authoritative. Compact packets from
                // older firmware omit these booleans and otherwise clear feedback instantly.
                if !state.lastEvent.isEmpty && state.lastEvent != "waiting" { merged.lastEvent = state.lastEvent }
            } else if state.cellularStatePacket {
                merged.cellularEnabled = state.cellularEnabled
                merged.cellularRegistered = state.cellularRegistered
                merged.cellularDataAttached = state.cellularDataAttached
                merged.cellularAPN = state.cellularAPN
                merged.cellularNetwork = state.cellularNetwork
                merged.cellularSignalDBm = state.cellularSignalDBm
                merged.cellularStatus = state.cellularStatus
                merged.hotspotEnabled = state.hotspotEnabled
                merged.hotspotRunning = state.hotspotRunning
                merged.hotspotSSID = state.hotspotSSID
                merged.internetRoute = state.internetRoute
            } else if state.wifiStatePacket {
                // Wi-Fi was removed from the ESP; older firmware may still
                // send this packet. Keep only the cloud flag it carries.
                merged.cloudConnected = state.cloudConnected
            } else if state.obdTelemetryPacket {
                lastObdAt[deviceID] = Date()
                merged.obdConnected = state.obdConnected
                merged.obdStatus = state.obdStatus
                merged.obdResponseRate = state.obdResponseRate
                merged.obdTotalResponses = state.obdTotalResponses
                merged.obdScanProgress = state.obdScanProgress
                merged.obdScannedPids = state.obdScannedPids
                merged.obdSupportedPids = state.obdSupportedPids
                merged.obdStandardScanComplete = state.obdStandardScanComplete
                merged.obdCurrentPid = state.obdCurrentPid
                if !state.obdAdapterName.isEmpty { merged.obdAdapterName = state.obdAdapterName }
                // Zero is a real live value for RPM/speed; never discard it.
                // 2.4.91: only a valid reading replaces the last known one.
                if state.rpmValid { merged.rpm = state.rpm; merged.rpmValid = true }
                // 2.4.94: OBD adapter gone (car switched off or out of range):
                // RPM/speed/engine are no longer known, so never freeze them on
                // the last idle value. Battery keeps its last reading.
                if !state.obdConnected {
                    merged.rpmValid = false; merged.rpm = 0
                    merged.speedValid = false; merged.speedKph = 0
                    merged.simulatedEngineRunning = false
                    // 2.4.95: coolant too; a frozen hot reading after switch-off misleads.
                    merged.coolantValid = false
                }
                if state.speedValid { merged.speedKph = state.speedKph; merged.speedValid = true }
                if state.coolantValid { merged.coolantC = state.coolantC; merged.coolantValid = true }
                // 2.4.106: keep the last fuel reading when a packet has none.
                if state.fuelLevelValid { merged.fuelLevelPercent = state.fuelLevelPercent; merged.fuelLevelValid = true }
                if let raw = state.fuelCandidateRaw { merged.fuelCandidateRaw = raw }
                if state.tirePsi.count == 4 { merged.tirePsi = state.tirePsi }
                if let t = state.outsideTempC { merged.outsideTempC = t }
                if let t = state.cabinTempC { merged.cabinTempC = t }
                // 2.4.146: keep the last temperatures across launches; never blank them.
                let keep = UserDefaults.standard
                if let t = merged.outsideTempC { keep.set(t, forKey: CarKey.k("last.outsideTemp", deviceID)) }
                else if keep.object(forKey: CarKey.k("last.outsideTemp", deviceID)) != nil { merged.outsideTempC = keep.integer(forKey: CarKey.k("last.outsideTemp", deviceID)) }
                if let t = merged.cabinTempC { keep.set(t, forKey: CarKey.k("last.cabinTemp", deviceID)) }
                else if keep.object(forKey: CarKey.k("last.cabinTemp", deviceID)) != nil { merged.cabinTempC = keep.double(forKey: CarKey.k("last.cabinTemp", deviceID)) }
                if let r = state.rangeKm { merged.rangeKm = r }
                if state.batteryVoltage > 0 { merged.batteryVoltage = state.batteryVoltage }
                merged.canAwake = state.canAwake
                merged.ignitionState = state.ignitionState
                if state.rpmValid { merged.simulatedEngineRunning = state.rpm > 0 }
                // 2.4.195: no gear reading (or the OBD link is gone) means unknown, so the
                // card shows P instead of a gear left over from the last drive.
                merged.gearSelectorValid = state.obdConnected && state.gearSelectorValid && !state.gearSelector.isEmpty
                if merged.gearSelectorValid { merged.gearSelector = state.gearSelector }
            } else if state.gpsStatePacket {
                // 2.4.117: the ESP's 1 s location packet was ignored here, so the
                // iPhone kept "GPS unavailable" while Android showed the fix.
                merged.gpsValid = state.gpsValid
                if state.gpsValid {
                    merged.latitude = state.latitude; merged.longitude = state.longitude
                    merged.gpsSpeed = state.gpsSpeed; merged.gpsCourse = state.gpsCourse; merged.gpsTime = state.gpsTime
                    merged.roadLimit = state.roadLimit
                }
            } else {
                // Discovery-only partial packets.
                if state.obdDiscoveryKind == "BLE" {
                    if state.obdDiscoveryReset { merged.obdDiscoveredAdapters = "" }
                    if !state.obdDiscoveredAdapters.isEmpty {
                        let current = Set(merged.obdDiscoveredAdapters.components(separatedBy: " | ").filter { !$0.isEmpty })
                        let additions = state.obdDiscoveredAdapters.components(separatedBy: " | ").filter { !$0.isEmpty && !current.contains($0) }
                        if !additions.isEmpty {
                            if !merged.obdDiscoveredAdapters.isEmpty { merged.obdDiscoveredAdapters += " | " }
                            merged.obdDiscoveredAdapters += additions.joined(separator: " | ")
                        }
                    }
                } else if state.obdDiscoveryKind == "WIFI" {
                    if state.obdDiscoveryReset { merged.obdDiscoveredWifiNetworks = "" }
                    if !state.obdDiscoveredWifiNetworks.isEmpty { merged.obdDiscoveredWifiNetworks = state.obdDiscoveredWifiNetworks }
                }
            }
            if let rssi = bluetoothRSSIByDevice[deviceID] { merged.bluetoothRSSI = rssi }
            vehicles[deviceID] = merged
            lastStateAt[deviceID] = Date()
            // v12.51: keyless/core updates are partial packets too. They previously
            // returned before notification processing, so approach/departure events
            // were visible in state but produced no local notification.
            if state.coreStatePacket {
                VehicleNotificationService.shared.notifyChanges(
                    from: previous,
                    to: merged,
                    vehicleName: CarProfiles.name(deviceID),
                    deviceID: deviceID
                )
            }
            syncAlertLimits(deviceID)
            return
        }

        var merged = state
        // 2.4.123: the full state has no canLockValid/canLocked fields, so every
        // full packet (about once a second over the server) reset the lock to
        // "unknown" and the next body packet set it again: the lock came and went.
        // Its lock bit is the same 0x334 reading when doors are valid; otherwise
        // keep the last known lock.
        if state.doorsValid {
            merged.canLockValid = true
            merged.canLocked = state.simulatedLocked
        } else if let previous, previous.canLockValid {
            merged.canLockValid = true
            merged.canLocked = previous.canLocked
        } else {
            // No CAN reading since the app started (bus asleep): use the ESP's
            // own last lock state until the car reports again.
            merged.canLockValid = true
            merged.canLocked = state.simulatedLocked
        }
        // A fresh full state received from the broker proves the ESP is reachable
        // through the Internet even when BLE is out of range.
        if connection == .connected && !bluetooth.isConnected(to: deviceID) {
            merged.online = true
            merged.cloudConnected = true
        }
        // Full telemetry is not always an owner roster. Keep the last verified
        // owner snapshot when the ESP temporarily omits owner fields.
        if merged.authorizedPhoneCount == 0 && !merged.trustedPhoneConfigured,
           let previous, previous.ownerStateKnown, previous.authorizedPhoneCount > 0 {
            merged.authorizedPhoneCount = previous.authorizedPhoneCount
            merged.trustedPhoneConfigured = previous.trustedPhoneConfigured
            merged.ownerAdminPhone = previous.ownerAdminPhone
            merged.pendingOwnerPhone = previous.pendingOwnerPhone
        }
        if merged.ownerList.isEmpty, let previous { merged.ownerList = previous.ownerList }
        // A phone without the maps right never keeps the car's position.
        if !OwnerEntry.mapsAllowed(merged.ownerList) {
            merged.latitude = 0
            merged.longitude = 0
            merged.gpsValid = false
        }
        merged.ownerStateKnown = true
        if let rssi = bluetoothRSSIByDevice[deviceID] { merged.bluetoothRSSI = rssi }
        vehicles[deviceID] = merged
        persistOwnerState(merged, for: deviceID)
        lastStateAt[deviceID] = Date()
        VehicleNotificationService.shared.notifyChanges(
            from: previous,
            to: merged,
            vehicleName: CarProfiles.name(deviceID),
            deviceID: deviceID
        )
        syncAlertLimits(deviceID)
    }

    private var sentAlertLimits: [String: String] = [:]
    private var alertLimitsTriedAt = Date.distantPast

    /// 2.4.215: the board keeps the alert limits, so it needs them once after a
    /// change. A phone where they were never touched sends nothing.
    private func syncAlertLimits(_ deviceID: String) {
        let store = UserDefaults.standard
        guard store.object(forKey: CarKey.k("journey.alert.roadLimit", deviceID)) != nil
                || store.object(forKey: CarKey.k("journey.alert.coolantLimit", deviceID)) != nil
                || store.object(forKey: CarKey.k("journey.alert.rpmLimit", deviceID)) != nil else { return }
        let notices = VehicleNotificationService.shared
        let wanted = "\(notices.coolantLimit(deviceID)),\(notices.rpmLimit(deviceID)),\(notices.roadLimitOn(deviceID) ? 1 : 0)"
        guard sentAlertLimits[deviceID] != wanted, Date().timeIntervalSince(alertLimitsTriedAt) > 10 else { return }
        alertLimitsTriedAt = Date()
        if sendESPCommand(VehicleCommand(action: .alertLimits, ownerTarget: wanted), to: deviceID) {
            sentAlertLimits[deviceID] = wanted
        }
    }

    private func ownerCacheKey(for deviceID: String) -> String {
        "journey.owner.snapshot.\(deviceID)"
    }

    private func persistOwnerState(_ state: VehicleState, for deviceID: String) {
        // Never overwrite a verified owner snapshot with a disconnected/default 0/10 packet.
        guard state.ownerStateKnown else { return }
        if state.authorizedPhoneCount == 0,
           let previous = cachedOwnerState(for: deviceID),
           previous.authorizedPhoneCount > 0 { return }
        // Keep the saved lock when this state has none.
        let cachedLock = defaults.data(forKey: ownerCacheKey(for: deviceID))
            .flatMap { try? JSONDecoder().decode(OwnerSnapshot.self, from: $0) }
        let snapshot = OwnerSnapshot(
            trustedPhoneConfigured: state.trustedPhoneConfigured,
            authorizedPhoneCount: state.authorizedPhoneCount,
            ownerAdminPhone: state.ownerAdminPhone,
            pendingOwnerPhone: state.pendingOwnerPhone,
            ownerList: state.ownerList,
            uptimeSeconds: state.uptimeSeconds,
            lockKnown: state.canLockValid ? true : cachedLock?.lockKnown,
            locked: state.canLockValid ? state.canLocked : cachedLock?.locked
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: ownerCacheKey(for: deviceID))
        }
    }

    private func cachedOwnerState(for deviceID: String) -> VehicleState? {
        guard let data = defaults.data(forKey: ownerCacheKey(for: deviceID)),
              let snapshot = try? JSONDecoder().decode(OwnerSnapshot.self, from: data)
        else { return nil }
        var state = VehicleState()
        state.trustedPhoneConfigured = snapshot.trustedPhoneConfigured
        state.authorizedPhoneCount = snapshot.authorizedPhoneCount
        state.ownerAdminPhone = snapshot.ownerAdminPhone
        state.pendingOwnerPhone = snapshot.pendingOwnerPhone
        state.ownerList = snapshot.ownerList ?? ""
        state.uptimeSeconds = snapshot.uptimeSeconds ?? 0
        state.ownerStateKnown = true
        if snapshot.lockKnown == true, let locked = snapshot.locked {
            state.canLockValid = true
            state.canLocked = locked
            state.simulatedLocked = locked
        }
        return state
    }

    private func restoreCachedOwnerStateIfNeeded(for deviceID: String) {
        guard vehicles[deviceID] == nil, let cached = cachedOwnerState(for: deviceID) else { return }
        vehicles[deviceID] = cached
    }

    func stateAge(for deviceID: String) -> TimeInterval? {
        lastStateAt[deviceID].map { Date().timeIntervalSince($0) }
    }

    private func record(_ action: BenchAction) {
        commandHistory.insert(BenchEvent(action: action), at: 0)
        commandHistory = Array(commandHistory.prefix(20))
    }

    private func readPassword() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConfig.keychainService,
            kSecAttrAccount as String: passwordAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else { return "" }
        return value
    }

    private func savePassword(_ password: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConfig.keychainService,
            kSecAttrAccount as String: passwordAccount
        ]
        SecItemDelete(base as CFDictionary)
        guard !password.isEmpty else { return }
        var item = base
        item[kSecValueData as String] = Data(password.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}
