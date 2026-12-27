@preconcurrency import CoreBluetooth
import Combine
import Foundation
import UIKit

final class ProximityMonitor: NSObject, ObservableObject, CBCentralManagerDelegate {
    struct DiscoveredDevice: Identifiable, Hashable {
        let id: UUID
        let deviceID: String
        var rssi: Int
    }

    enum Zone: String {
        case unavailable, near, middle, far

        var title: String {
            switch self {
            case .unavailable: return JL("غير متاح", "Unavailable")
            case .near: return JL("قريب", "Near")
            case .middle: return JL("متوسط", "Medium")
            case .far: return JL("بعيد", "Far")
            }
        }
    }

    @Published private(set) var zone: Zone = .unavailable
    @Published private(set) var averageRSSI: Int?
    @Published private(set) var isScanning = false
    @Published private(set) var discoveredDevices: [DiscoveredDevice] = []

    private var central: CBCentralManager!
    private var samples: [Int] = []
    private lazy var service = CBUUID(string: AppConfig.bleServiceUUID)
    // Discovery scanning is only for the "add board" screen. It must not start
    // by itself at launch and run next to the vehicle connection: a permanent
    // duplicate scan keeps the iPhone radio busy and makes the ESP answer
    // extra scan requests.
    private var scanRequested = false

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            if scanRequested { beginScan() }
        } else {
            isScanning = false
            zone = .unavailable
        }
    }

    func start() {
        scanRequested = true
        beginScan()
    }

    func stop() {
        scanRequested = false
        if central.state == .poweredOn { central.stopScan() }
        isScanning = false
    }

    private func beginScan() {
        guard central.state == .poweredOn else { return }
        samples.removeAll()
        discoveredDevices.removeAll()
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        isScanning = true
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let value = RSSI.intValue
        guard value < 0 && value > -120 else { return }

        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let detectedID = (advertisedName ?? peripheral.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if detectedID == "JOURNEY HID" || detectedID.range(of: "^[A-Za-z0-9_-]{3,40}$", options: .regularExpression) != nil {
            let found = DiscoveredDevice(id: peripheral.identifier, deviceID: detectedID == "JOURNEY HID" ? "27A77884" : detectedID, rssi: value)
            if let index = discoveredDevices.firstIndex(where: { $0.deviceID == detectedID }) {
                discoveredDevices[index] = found
            } else {
                discoveredDevices.append(found)
            }
            discoveredDevices.sort { $0.rssi > $1.rssi }
        }

        samples.append(value)
        if samples.count > 8 { samples.removeFirst() }
        let average = samples.reduce(0, +) / samples.count
        averageRSSI = average

        // RSSI ليس قياس أمتار دقيقاً؛ هذه مناطق عرض تقريبية فقط.
        if average >= -58 { zone = .near }
        else if average >= -75 { zone = .middle }
        else { zone = .far }
    }
}

/// Direct local control transport for the ESP32.  It uses the same JSON
/// command and state payloads as MQTT, so the UI does not need a second set of
/// buttons when the car has no SIM card or data connection.
final class BluetoothVehicleService: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published private(set) var isReady = false
    @Published private(set) var status = JL("غير متصل", "Disconnected")

    var onState: ((String, VehicleState) -> Void)?
    var onDiagnosticChunk: ((String, String) -> Void)?
    var onRSSI: ((String, Int) -> Void)?
    var onFreshStatus: ((String, JourneyFreshStatus) -> Void)?
    var onFreshOwnerEvent: ((String, JourneyFreshOwnerEvent) -> Void)?

    private var central: CBCentralManager!
    private var peripherals: [String: CBPeripheral] = [:]
    private var lastScanAt: [String: Date] = [:]
    private var deviceIDs: [UUID: String] = [:]
    private var commandCharacteristic: CBCharacteristic?
    private var freshEventCharacteristic: CBCharacteristic?
    private var freshPeripheralIDs = Set<UUID>()
    private var pending: (command: VehicleCommand, deviceID: String)?
    // Serialize confirmed GATT writes. CoreBluetooth accepts writeValue calls faster
    // than the ESP command task can drain them when OBD connect/discovery is busy.
    private var bleWriteInFlight = false
    private var bleWriteQueue: [Data] = []
    private var preferredDeviceID: String?
    private var demoSuspended = UserDefaults.standard.bool(forKey: "journey.demo.enabled")
    private var keylessConfigs: [String: KeylessEntryConfig] = [:]
    private var nearSince: [String: Date] = [:]
    private var farSince: [String: Date] = [:]
    private var unlockedByKeyless: Set<String> = []
    private var lastPresenceSent: [String: Date] = [:]
    private var reconnectScheduled = false
    /// Smoothed RSSI per device for the on-screen signal indicator.
    private var smoothedRSSI: [String: Double] = [:]
    private var reconnectFailures = 0
    private var disconnectGeneration = 0
    private let defaults = UserDefaults.standard
    private let service = CBUUID(string: AppConfig.bleServiceUUID)
    private let commandUUID = CBUUID(string: AppConfig.bleCommandCharacteristicUUID)
    private let stateUUID = CBUUID(string: AppConfig.bleStateCharacteristicUUID)
    private let freshEventUUID = CBUUID(string: AppConfig.bleFreshEventCharacteristicUUID)

    override init() {
        super.init()
        preferredDeviceID = defaults.string(forKey: "journey.ble.preferredDevice")
        central = CBCentralManager(
            delegate: self,
            queue: .main,
            options: [CBCentralManagerOptionRestoreIdentifierKey: "com.sayarti.iq.ble"]
        )
    }

    /// Suspend all local BLE traffic while the app is in isolated demo mode.
    func suspendForDemo() {
        demoSuspended = true
        pending = nil
        bleWriteQueue.removeAll()
        bleWriteInFlight = false
        commandCharacteristic = nil
        freshEventCharacteristic = nil
        nearSince.removeAll()
        farSince.removeAll()
        unlockedByKeyless.removeAll()
        if central.isScanning { central.stopScan() }
        for peripheral in peripherals.values where peripheral.state == .connected || peripheral.state == .connecting {
            central.cancelPeripheralConnection(peripheral)
        }
        status = JL("BLE متوقف بوضع الديمو", "BLE suspended in demo mode")
    }

    func resumeFromDemo() {
        demoSuspended = false
        reconnectPreferredDevice(forceScanFallback: true)
    }

    /// Keeps the known Journey ESP32 connected in the background.  iOS can
    /// restore this central manager after it suspends the app normally.
    func prepareConnection(to deviceID: String) {
        // A car with no board yet leaves the linked car's Bluetooth alone.
        guard !demoSuspended, !deviceID.isEmpty else { return }
        preferredDeviceID = deviceID
        defaults.set(deviceID, forKey: "journey.ble.preferredDevice")
        loadKeylessConfig(for: deviceID)
        reconnectPreferredDevice(forceScanFallback: true)
    }

    /// Called whenever the app becomes active again. `onAppear` is not
    /// guaranteed to run when iOS only backgrounds/foregrounds the existing
    /// view hierarchy, so explicitly wake the BLE reconnect path here.
    func resumeConnection(to deviceID: String) {
        // A car with no board yet leaves the linked car's Bluetooth alone.
        guard !demoSuspended, !deviceID.isEmpty else { return }
        preferredDeviceID = deviceID
        defaults.set(deviceID, forKey: "journey.ble.preferredDevice")
        loadKeylessConfig(for: deviceID)
        reconnectPreferredDevice(forceScanFallback: true)
    }

    /// Stores the owner's keyless policy locally. RSSI is evaluated while the
    /// authenticated app keeps a BLE connection to the selected ESP32.
    func configureKeyless(_ config: KeylessEntryConfig, for deviceID: String) {
        keylessConfigs[deviceID] = config
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: "journey.keyless.config.\(deviceID)")
        }
        if !config.enabled {
            nearSince[deviceID] = nil
            farSince[deviceID] = nil
            unlockedByKeyless.remove(deviceID)
            lastPresenceSent[deviceID] = nil
        }
    }

    /// Confirms the local ESP command channel is ready, not merely MQTT.
    func isConnected(to deviceID: String) -> Bool {
        guard let peripheral = peripherals[deviceID], peripheral.state == .connected else {
            return false
        }
        return commandCharacteristic != nil
    }

    /// Queues the command while the app connects, then writes it without MQTT.
    @discardableResult
    func send(_ action: BenchAction, to deviceID: String) -> Bool {
        send(VehicleCommand(action: action), to: deviceID)
    }

    /// Sends the same complete JSON envelope used by MQTT, including settings
    /// payloads such as the smart-entry configuration.
    @discardableResult
    func send(_ command: VehicleCommand, to deviceID: String) -> Bool {
        guard !demoSuspended else { return false }
        guard !isFresh(to: deviceID) else {
            status = JL("فيرموير FRESH للفحص: أوامر السيارة معطلة", "FRESH bench firmware: vehicle commands disabled")
            return false
        }
        pending = (command, deviceID)
        guard central.state == .poweredOn else {
            status = JL("فعّل البلوتوث", "Enable Bluetooth")
            return false
        }
        if let peripheral = peripherals[deviceID], peripheral.state == .connected,
           let commandCharacteristic {
            write(command, to: peripheral, characteristic: commandCharacteristic)
            return true
        }
        status = JL("جاري اتصال BLE", "Connecting BLE")
        // Reuse the preferred/cached peripheral first. Do not start a second
        // overlapping scan/connect cycle for every button press.
        preferredDeviceID = deviceID
        defaults.set(deviceID, forKey: "journey.ble.preferredDevice")
        reconnectPreferredDevice(forceScanFallback: true)
        return true
    }

    func isFresh(to deviceID: String) -> Bool {
        guard let peripheral = peripherals[deviceID] else { return false }
        return freshPeripheralIDs.contains(peripheral.identifier)
    }

    /// FRESH V0.1.1 uses a strict small ASCII command protocol, not legacy JSON.
    @discardableResult
    func sendFresh(_ message: String, to deviceID: String) -> Bool {
        guard !demoSuspended, message.utf8.count < 380,
              message == "STATUS" || message.hasPrefix("JOIN|") || message.hasPrefix("APPROVE|") || message.hasPrefix("REJECT|"),
              let peripheral = peripherals[deviceID], peripheral.state == .connected,
              freshPeripheralIDs.contains(peripheral.identifier),
              let commandCharacteristic else {
            status = JL("قناة FRESH غير جاهزة", "FRESH GATT is not ready")
            return false
        }
        enqueueBLEWrite(Data(message.utf8), to: peripheral, characteristic: commandCharacteristic)
        return true
    }

    private func enqueueBLEWrite(_ data: Data, to peripheral: CBPeripheral, characteristic: CBCharacteristic) {
        if bleWriteInFlight {
            if bleWriteQueue.count < 12 { bleWriteQueue.append(data) }
            return
        }
        bleWriteInFlight = true
        peripheral.writeValue(data, for: characteristic, type: .withResponse)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        isReady = central.state == .poweredOn
        status = isReady ? JL("جاهز للبلوتوث", "Bluetooth ready") : JL("فعّل البلوتوث", "Enable Bluetooth")
        if isReady && !demoSuspended { reconnectPreferredDevice(forceScanFallback: true) }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        if demoSuspended {
            for peripheral in (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? [] {
                central.cancelPeripheralConnection(peripheral)
            }
            return
        }
        guard let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] else { return }
        for peripheral in restored {
            guard let deviceID = preferredDeviceID else { continue }
            peripherals[deviceID] = peripheral
            deviceIDs[peripheral.identifier] = deviceID
            peripheral.delegate = self
            if peripheral.state == .connected { peripheral.discoverServices([service]) }
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        guard !demoSuspended else { return }
        let name = ((advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let wantedID = pending?.deviceID ?? preferredDeviceID
        guard let wantedID, name == wantedID || name == "JOURNEY-\(wantedID)" || name == "JOURNEY HID" else { return }
        if name == "JOURNEY HID" { freshPeripheralIDs.insert(peripheral.identifier) }
        if let old = peripherals[wantedID], old.identifier != peripheral.identifier {
            // A different board with this car's name is advertising (the ESP was
            // replaced or re-flashed). Drop the pending connect to the old one.
            if old.state == .connected { return }
            central.cancelPeripheralConnection(old)
        }
        peripherals[wantedID] = peripheral
        deviceIDs[peripheral.identifier] = wantedID
        defaults.set(peripheral.identifier.uuidString, forKey: "journey.ble.peripheral.\(wantedID)")
        peripheral.delegate = self
        central.stopScan()
        // Duplicate advertisements must never issue overlapping connect calls.
        if peripheral.state == .disconnected {
            central.connect(peripheral)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard !demoSuspended else { central.cancelPeripheralConnection(peripheral); return }
        if central.isScanning { central.stopScan() }
        if peripheral.name == "JOURNEY HID" { freshPeripheralIDs.insert(peripheral.identifier) }
        reconnectFailures = 0
        reconnectScheduled = false
        disconnectGeneration += 1
        Task { @MainActor in VehicleNotificationService.shared.clearKeylessDepartureNotice() }
        status = JL("BLE متصل", "BLE connected")
        peripheral.discoverServices([service])
        peripheral.readRSSI()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        status = JL("فشل اتصال BLE", "BLE connection failed")
        reconnectFailures = min(reconnectFailures + 1, 6)
        reconnectNow(peripheral)
        reconnectAfterDelay()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if demoSuspended {
            commandCharacteristic = nil
            freshEventCharacteristic = nil
            bleWriteInFlight = false
            bleWriteQueue.removeAll()
            status = JL("BLE متوقف بوضع الديمو", "BLE suspended in demo mode")
            return
        }
        bleWriteInFlight = false
        bleWriteQueue.removeAll()
        // No link, no signal: drop the indicator to zero instead of leaving
        // the last strength on screen.
        if let deviceID = deviceIDs[peripheral.identifier] {
            smoothedRSSI[deviceID] = nil
            onRSSI?(deviceID, -127)
        }
        status = JL("انقطع BLE — إعادة اتصال", "BLE disconnected — reconnecting")
        let duration = Int(Date().timeIntervalSince1970)
        NSLog("[JOURNEY BLE] didDisconnect peripheral=%@ error=%@ timestamp=%d", peripheral.identifier.uuidString, error?.localizedDescription ?? "nil", duration)
        reconnectFailures = min(reconnectFailures + 1, 6)
        disconnectGeneration += 1
        // A transient BLE link loss is not physical departure. Keep the
        // proximity history intact and let authenticated distance samples
        // drive departure/lock notifications.
        if let deviceID = deviceIDs[peripheral.identifier] {
            loadKeylessConfig(for: deviceID)
        }
        commandCharacteristic = nil
        freshEventCharacteristic = nil
        reconnectNow(peripheral)
        reconnectAfterDelay()
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard !demoSuspended else { return }
        guard error == nil, let services = peripheral.services else { return }
        for service in services where service.uuid == self.service {
            peripheral.discoverCharacteristics([commandUUID, stateUUID, freshEventUUID], for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard !demoSuspended else { return }
        guard error == nil, let characteristics = service.characteristics else { return }
        var discoveredStateCharacteristic: CBCharacteristic?
        for characteristic in characteristics {
            if characteristic.uuid == commandUUID { commandCharacteristic = characteristic }
            if characteristic.uuid == stateUUID { discoveredStateCharacteristic = characteristic }
            if characteristic.uuid == freshEventUUID { freshEventCharacteristic = characteristic }
        }
        if let freshEventCharacteristic {
            peripheral.setNotifyValue(true, for: freshEventCharacteristic)
        }
        if let stateCharacteristic = discoveredStateCharacteristic {
            // Do not request owner state until notifications are actually enabled.
            // On iOS setNotifyValue() is asynchronous; sending owner_status here
            // could make the ESP notify before the CCCD subscription completed.
            peripheral.setNotifyValue(true, for: stateCharacteristic)
            peripheral.readValue(for: stateCharacteristic)
        }
        if let pending, let commandCharacteristic, !freshPeripheralIDs.contains(peripheral.identifier) {
            write(pending.command, to: peripheral, characteristic: commandCharacteristic)
        } else if freshPeripheralIDs.contains(peripheral.identifier) {
            pending = nil
        }
    }


    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard !demoSuspended else { return }
        guard error == nil, characteristic.isNotifying else { return }
        if characteristic.uuid == freshEventUUID {
            if let deviceID = deviceIDs[peripheral.identifier] { _ = sendFresh("STATUS", to: deviceID) }
            return
        }
        guard characteristic.uuid == stateUUID, let commandCharacteristic else { return }
        if freshPeripheralIDs.contains(peripheral.identifier) {
            peripheral.readValue(for: characteristic)
            return
        }

        // Notification subscription is confirmed now, so the ESP owner reply
        // cannot be lost during app relaunch/reconnect.
        write(VehicleCommand(action: .ownerStatus), to: peripheral, characteristic: commandCharacteristic)
        peripheral.readValue(for: characteristic)

        // Re-send the persisted keyless policy after every reconnect.  This
        // keeps the ESP-side departure lock armed after firmware updates or a
        // power cycle without requiring the user to reopen Keyless Settings.
        if let deviceID = deviceIDs[peripheral.identifier] {
            loadKeylessConfig(for: deviceID)
            if let config = keylessConfigs[deviceID] {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak peripheral] in
                    guard let self, let peripheral, peripheral.state == .connected,
                          let characteristic = self.commandCharacteristic, !self.demoSuspended else { return }
                    self.write(
                        VehicleCommand(action: .keylessConfig, keyless: config),
                        to: peripheral,
                        characteristic: characteristic
                    )
                }
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value,
              let deviceID = deviceIDs[peripheral.identifier] else { return }
        if characteristic.uuid == freshEventUUID {
            if let event = JourneyFreshOwnerEvent(data: data) { onFreshOwnerEvent?(deviceID, event) }
            return
        }
        guard characteristic.uuid == stateUUID else { return }
        if let fresh = JourneyFreshStatus(data: data) {
            let firstFreshMessage = !freshPeripheralIDs.contains(peripheral.identifier)
            freshPeripheralIDs.insert(peripheral.identifier)
            pending = nil
            onFreshStatus?(deviceID, fresh)
            // iOS may return a nameless restored peripheral. Detect the real
            // FRESH protocol from STATE and fetch identity once EVENT is subscribed.
            if firstFreshMessage && freshEventCharacteristic?.isNotifying == true {
                _ = sendFresh("STATUS", to: deviceID)
            }
            return
        }
        // Diagnostic chunks are not VehicleState messages.
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           object["ds"] != nil, object["di"] != nil,
           object["dn"] != nil, object["dx"] != nil {
            onDiagnosticChunk?(deviceID, String(decoding: data, as: UTF8.self))
            return
        }
        if let state = try? JSONDecoder().decode(VehicleState.self, from: data) {
            onState?(deviceID, state)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard !demoSuspended else { return }
        // Keep polling once a second while connected, even after a failed
        // read, so the signal indicator never freezes on an old value.
        defer {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak peripheral] in
                guard let peripheral, peripheral.state == .connected else { return }
                peripheral.readRSSI()
            }
        }
        guard error == nil, peripheral.state == .connected,
              let deviceID = deviceIDs[peripheral.identifier]
        else { return }
        let rssi = RSSI.intValue
        // 127 is CoreBluetooth's "not available" value; 0 is never real.
        guard rssi < 0, rssi > -127 else { return }
        // Smooth the raw reading (it jumps by several dB between reads) so the
        // indicator follows real distance changes without flickering.
        let previous = smoothedRSSI[deviceID] ?? Double(rssi)
        let smoothed = previous + 0.35 * (Double(rssi) - previous)
        smoothedRSSI[deviceID] = smoothed
        status = JL("BLE متصل \(rssi) dBm", "BLE connected \(rssi) dBm")
        onRSSI?(deviceID, Int(smoothed.rounded()))
        if !freshPeripheralIDs.contains(peripheral.identifier) {
            evaluateKeyless(rssi: rssi, deviceID: deviceID)
        }
    }

    private func write(_ command: VehicleCommand, to peripheral: CBPeripheral, characteristic: CBCharacteristic) {
        guard !demoSuspended, !freshPeripheralIDs.contains(peripheral.identifier) else { return }
        guard let data = try? JSONEncoder().encode(command) else {
            status = JL("تعذر تجهيز أمر BLE", "Could not prepare BLE command")
            return
        }
        guard characteristic.properties.contains(.write) else {
            status = JL("خاصية أوامر BLE غير متاحة", "BLE command characteristic unavailable")
            return
        }
        pending = nil
        // Only one .withResponse write may be outstanding. Queue the rest locally
        // instead of flooding the ESP FreeRTOS queue. Keep a hard ceiling so a
        // stale background session can never build an unbounded backlog.
        status = JL("جاري تأكيد أمر BLE (\(data.count) بايت)", "Confirming BLE command (\(data.count) bytes)")
        enqueueBLEWrite(data, to: peripheral, characteristic: characteristic)
    }

    private func sendNextBleWrite(on peripheral: CBPeripheral, characteristic: CBCharacteristic) {
        guard !demoSuspended else { bleWriteQueue.removeAll(); bleWriteInFlight = false; return }
        guard peripheral.state == .connected else {
            bleWriteInFlight = false
            bleWriteQueue.removeAll()
            return
        }
        guard !bleWriteQueue.isEmpty else {
            bleWriteInFlight = false
            return
        }
        let data = bleWriteQueue.removeFirst()
        bleWriteInFlight = true
        status = JL("جاري تأكيد أمر BLE (\(data.count) بايت)", "Confirming BLE command (\(data.count) bytes)")
        peripheral.writeValue(data, for: characteristic, type: .withResponse)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard !demoSuspended else { return }
        guard characteristic.uuid == commandUUID else { return }
        if let error {
            status = JL("فشل إرسال أمر BLE: \(error.localizedDescription)", "BLE command failed: \(error.localizedDescription)")
            bleWriteInFlight = false
            bleWriteQueue.removeAll()
            return
        }
        status = JL("تم تأكيد أمر BLE", "BLE command confirmed")
        bleWriteInFlight = false
        sendNextBleWrite(on: peripheral, characteristic: characteristic)
    }

    private func reconnectPreferredDevice(forceScanFallback: Bool = false) {
        guard !demoSuspended else { return }
        guard central.state == .poweredOn, let deviceID = preferredDeviceID else { return }

        // First reuse an already-connected Journey peripheral when iOS kept it
        // alive while the app was in the background.
        if let connected = central.retrieveConnectedPeripherals(
            withServices: [service, CBUUID(string: "1812")]
        ).first(where: {
            $0.identifier == peripherals[deviceID]?.identifier ||
            $0.identifier.uuidString == defaults.string(forKey: "journey.ble.peripheral.\(deviceID)") ||
            $0.name == "JOURNEY HID"
        }) {
            if connected.name == "JOURNEY HID" {
                freshPeripheralIDs.insert(connected.identifier)
            }
            peripherals[deviceID] = connected
            deviceIDs[connected.identifier] = deviceID
            defaults.set(connected.identifier.uuidString, forKey: "journey.ble.peripheral.\(deviceID)")
            connected.delegate = self
            // A peripheral returned by retrieveConnectedPeripherals is linked
            // at the SYSTEM level (e.g. the ESP's HID service paired in
            // Settings), not to this app. The app must call connect() itself;
            // it completes at once over the existing link and didConnect then
            // discovers services. Calling discoverServices() without it does
            // nothing, which left the app "not connected" after a relaunch.
            if connected.state == .connected {
                status = JL("BLE متصل — مزامنة", "BLE connected — synchronizing")
                connected.discoverServices([service])
                connected.readRSSI()
            } else {
                status = JL("جاري اتصال BLE", "Connecting BLE")
                central.connect(connected)
            }
            return
        }

        if let peripheral = peripherals[deviceID] {
            peripheral.delegate = self
            switch peripheral.state {
            case .connected:
                status = JL("BLE متصل — مزامنة", "BLE connected — synchronizing")
                peripheral.discoverServices([service])
                peripheral.readRSSI()
                return
            case .connecting:
                status = JL("جاري اتصال BLE", "Connecting BLE")
            default:
                status = JL("جاري اتصال BLE", "Connecting BLE")
                central.connect(peripheral)
            }
            if forceScanFallback { scheduleScanFallback(for: deviceID) }
            return
        }

        let key = "journey.ble.peripheral.\(deviceID)"
        if let value = defaults.string(forKey: key), let identifier = UUID(uuidString: value),
           let peripheral = central.retrievePeripherals(withIdentifiers: [identifier]).first {
            peripherals[deviceID] = peripheral
            deviceIDs[peripheral.identifier] = deviceID
            peripheral.delegate = self
            status = JL("جاري اتصال BLE", "Connecting BLE")
            central.connect(peripheral)
            if forceScanFallback { scheduleScanFallback(for: deviceID) }
        } else {
            startPreferredScan(deviceID: deviceID)
        }
    }

    private func startPreferredScan(deviceID: String) {
        guard !demoSuspended else { return }
        guard central.state == .poweredOn, preferredDeviceID == deviceID else { return }
        // Only a live link stops the scan. A pending connect() to a saved board
        // never times out, so waiting on it would hide a replaced ESP for ever.
        if let p = peripherals[deviceID], p.state == .connected { return }
        // 2.4.128: a known board is re-linked by iOS through the pending
        // connect() as soon as it is in range, even with the app closed.
        // Scan at most once every 5 minutes for it (a replaced board).
        if let known = peripherals[deviceID] {
            if known.state == .disconnected { central.connect(known) }
            if let last = lastScanAt[deviceID], Date().timeIntervalSince(last) < 300 {
                status = JL("بانتظار السيارة", "Waiting for the car")
                return
            }
        }
        lastScanAt[deviceID] = Date()
        status = JL("جاري البحث عن البورد", "Searching for the board")
        if central.isScanning { central.stopScan() }
        // Scan all BLE advertisements here instead of filtering by service UUID.
        // Some ESP32 advertising payloads omit the service UUID even though the
        // GATT service is available after connection. Name matching below keeps
        // this scan targeted to the selected JOURNEY ESP.
        // Note: iOS returns no results for a nil-service scan while the app is
        // in the background; there the pending connect() is what reconnects.
        // Coalesced reports are enough to find the board (no duplicates).
        central.scanForPeripherals(withServices: nil, options: nil)
        // Bounded scan: stop after 15 s instead of re-scanning every 4 s for
        // ever. Retry later only while the app is in the foreground.
        DispatchQueue.main.asyncAfter(deadline: .now() + 15.0) { [weak self] in
            guard let self, self.preferredDeviceID == deviceID, !self.isConnected(to: deviceID) else { return }
            if self.central.isScanning { self.central.stopScan() }
            self.status = JL("بانتظار السيارة", "Waiting for the car")
            guard UIApplication.shared.applicationState == .active else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 15.0) { [weak self] in
                guard let self, self.preferredDeviceID == deviceID, !self.isConnected(to: deviceID),
                      UIApplication.shared.applicationState == .active else { return }
                self.reconnectPreferredDevice(forceScanFallback: true)
            }
        }
    }

    /// Re-arms the connection synchronously inside the CoreBluetooth callback.
    /// iOS gives a backgrounded app only a few seconds after a disconnect
    /// event and timers do not fire while it is suspended, so the delayed
    /// (back-off) reconnect may never run. A pending `connect()` has no
    /// timeout: iOS completes it by itself when the ESP is back in range,
    /// even in the background or after state restoration.
    private func reconnectNow(_ peripheral: CBPeripheral) {
        guard !demoSuspended, central.state == .poweredOn,
              let deviceID = deviceIDs[peripheral.identifier] ?? preferredDeviceID,
              deviceID == preferredDeviceID
        else { return }
        peripherals[deviceID] = peripheral
        deviceIDs[peripheral.identifier] = deviceID
        peripheral.delegate = self
        if peripheral.state == .disconnected {
            central.connect(peripheral)
        }
    }

    private func scheduleScanFallback(for deviceID: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self,
                  self.preferredDeviceID == deviceID,
                  self.central.state == .poweredOn
            else { return }
            if self.isConnected(to: deviceID) { return }

            // A cached CBPeripheral can become stale after app suspension.
            // Do not wait for the user to press a command; scan for the ESP now.
            self.startPreferredScan(deviceID: deviceID)
        }
    }

    private func reconnectAfterDelay() {
        guard !reconnectScheduled, !demoSuspended else { return }
        reconnectScheduled = true
        let delay = min(2.0 * pow(2.0, Double(max(0, reconnectFailures - 1))), 30.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.reconnectScheduled = false
            guard !self.demoSuspended else { return }
            self.reconnectPreferredDevice(forceScanFallback: true)
        }
    }

    private func loadKeylessConfig(for deviceID: String) {
        guard keylessConfigs[deviceID] == nil,
              let data = defaults.data(forKey: "journey.keyless.config.\(deviceID)"),
              var config = try? JSONDecoder().decode(KeylessEntryConfig.self, from: data)
        else { return }
        // 2.4.128: one-time move to the faster departure lock (3 s after the
        // ESP confirms the phone is far), as the owner asked.
        let migrateKey = "journey.migrate.lockDelay3.\(deviceID)"
        if !defaults.bool(forKey: migrateKey) {
            defaults.set(true, forKey: migrateKey)
            if config.lockDelaySeconds > 3 {
                config.lockDelaySeconds = 3
                if let encoded = try? JSONEncoder().encode(config) {
                    defaults.set(encoded, forKey: "journey.keyless.config.\(deviceID)")
                }
            }
            if defaults.double(forKey: "journey.keyless.lockDelay") > 3 {
                defaults.set(3.0, forKey: "journey.keyless.lockDelay")
            }
        }
        keylessConfigs[deviceID] = config
    }

    private func evaluateKeyless(rssi: Int, deviceID: String) {
        guard !demoSuspended else { return }
        loadKeylessConfig(for: deviceID)
        guard let config = keylessConfigs[deviceID], config.enabled,
              let peripheral = peripherals[deviceID], !freshPeripheralIDs.contains(peripheral.identifier), peripheral.state == .connected,
              let characteristic = commandCharacteristic
        else { return }

        // Log-distance estimate only; the wide unlock/lock gap provides
        // hysteresis because RSSI is not a precise distance sensor.
        let distance = pow(10.0, (-59.0 - Double(rssi)) / 22.0)
        let now = Date()
        if distance <= config.unlockDistanceMeters {
            farSince[deviceID] = nil
            Task { @MainActor in VehicleNotificationService.shared.clearKeylessDepartureNotice() }
            let started = nearSince[deviceID] ?? now
            nearSince[deviceID] = started
            if !unlockedByKeyless.contains(deviceID),
               now.timeIntervalSince(started) >= Double(config.unlockHoldSeconds) {
                unlockedByKeyless.insert(deviceID)
                sendPresence(nearby: true, rssi: rssi, deviceID: deviceID, peripheral: peripheral, characteristic: characteristic)
                status = JL("تم فتح الدخول الذكي", "Smart entry unlocked")
            } else if unlockedByKeyless.contains(deviceID) {
                sendPresence(nearby: true, rssi: rssi, deviceID: deviceID, peripheral: peripheral, characteristic: characteristic)
            }
        } else if distance >= config.lockDistanceMeters {
            nearSince[deviceID] = nil
            farSince[deviceID] = now
            if unlockedByKeyless.contains(deviceID) {
                unlockedByKeyless.remove(deviceID)
                sendPresence(nearby: false, rssi: rssi, deviceID: deviceID, peripheral: peripheral, characteristic: characteristic, force: true)
                Task { @MainActor in
                    VehicleNotificationService.shared.notifyKeylessDeparture(
                        vehicleName: CarProfiles.name(deviceID),
                        lockDelaySeconds: config.lockDelaySeconds
                    )
                }
                status = JL("تم تسجيل ابتعاد الدخول الذكي", "Smart entry departure recorded")
            }
        } else {
            nearSince[deviceID] = nil
            farSince[deviceID] = nil
            if unlockedByKeyless.contains(deviceID) {
                sendPresence(nearby: true, rssi: rssi, deviceID: deviceID, peripheral: peripheral, characteristic: characteristic)
            }
        }
    }

    private func sendPresence(
        nearby: Bool,
        rssi: Int,
        deviceID: String,
        peripheral: CBPeripheral,
        characteristic: CBCharacteristic,
        force: Bool = false
    ) {
        let now = Date()
        if !force, let last = lastPresenceSent[deviceID], now.timeIntervalSince(last) < 5 { return }
        lastPresenceSent[deviceID] = now
        write(
            VehicleCommand(action: .keylessPresence, presence: KeylessPresence(nearby: nearby, rssi: rssi)),
            to: peripheral,
            characteristic: characteristic
        )
    }
}
