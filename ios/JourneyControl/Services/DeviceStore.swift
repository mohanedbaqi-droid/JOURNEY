import Combine
import Foundation

@MainActor
final class DeviceStore: ObservableObject {
    @Published var devices: [DeviceProfile] {
        didSet { saveDevices() }
    }

    @Published var selectedID: UUID? {
        didSet { saveSelection() }
    }

    private let devicesKey = "journey.devices.v1"
    private let selectionKey = "journey.selected-device.v1"
    private static let productionDeviceID = "27A77884"

    init() {
        if let data = UserDefaults.standard.data(forKey: devicesKey),
           let decoded = try? JSONDecoder().decode([DeviceProfile].self, from: data) {
            devices = decoded
        } else {
            // 2.4.152: a new install starts with no car; the add-car screen opens.
            devices = []
        }

        // Migrate only the old placeholder used by earlier build packages.
        if let index = devices.firstIndex(where: { $0.deviceID == "demo-local" || $0.deviceID == "journey-bench-01" || $0.deviceID == "journey-esp32s3-01" }) {
            devices[index].name = JL("سيارة جورني", "Journey vehicle")
            devices[index].deviceID = Self.productionDeviceID
        }

        // 2.4.151: the owner's car gets its plate and model once.
        for i in devices.indices where devices[i].deviceID == Self.productionDeviceID && devices[i].plate.isEmpty {
            devices[i].plate = "27 A 77884"
            if devices[i].make.isEmpty { devices[i].make = "Dodge"; devices[i].model = "Journey" }
        }

        CarKey.migrate(to: (devices.first { $0.deviceID == Self.productionDeviceID } ?? devices.first)?.deviceID ?? "")

        if let value = UserDefaults.standard.string(forKey: selectionKey) {
            selectedID = UUID(uuidString: value)
        } else {
            selectedID = devices.first?.id
        }

        if selectedDevice == nil { selectedID = devices.first?.id }
    }

    var selectedDevice: DeviceProfile? {
        devices.first { $0.id == selectedID }
    }

    func update(_ profile: DeviceProfile) {
        guard let i = devices.firstIndex(where: { $0.id == profile.id }) else { return }
        devices[i] = profile
    }

    func add(name: String, deviceID: String, plate: String = "", make: String = "", model: String = "", color: String = "") -> String? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanID = deviceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanID.isEmpty else { return JL("أدخل الاسم ومعرّف الجهاز", "Enter a name and device ID") }
        guard cleanID.range(of: "^[A-Za-z0-9_-]{3,40}$", options: .regularExpression) != nil else {
            return JL("المعرّف يقبل حروف إنكليزية وأرقام و - أو _ فقط", "Use English letters, numbers, - or _ for the ID")
        }
        guard !devices.contains(where: { $0.deviceID.caseInsensitiveCompare(cleanID) == .orderedSame }) else {
            return JL("هذا المعرّف مضاف مسبقاً", "This device ID is already added")
        }

        let profile = DeviceProfile(name: cleanName, deviceID: cleanID, plate: plate, make: make, model: model, color: color)
        devices.append(profile)
        selectedID = profile.id
        return nil
    }

    func delete(at offsets: IndexSet) {
        let selectedWasDeleted = offsets.contains { devices[$0].id == selectedID }
        for index in offsets.sorted(by: >) { devices.remove(at: index) }
        if selectedWasDeleted { selectedID = devices.first?.id }
    }

    private func saveDevices() {
        if let data = try? JSONEncoder().encode(devices) {
            UserDefaults.standard.set(data, forKey: devicesKey)
        }
    }

    private func saveSelection() {
        UserDefaults.standard.set(selectedID?.uuidString, forKey: selectionKey)
        // DeviceStore is constructed when a widget deep link opens JOURNEY.
        // Never let its live-device placeholder overwrite the active demo
        // snapshot and temporarily make the Home Screen widget look offline.
        guard !UserDefaults.standard.bool(forKey: "journey.demo.enabled") else { return }
        var snapshot = JourneyWidgetSnapshot()
        if let device = selectedDevice { snapshot.deviceID = device.deviceID; snapshot.name = device.name }
        _ = JourneyWidgetStore.write(snapshot, force: true)
    }
}
