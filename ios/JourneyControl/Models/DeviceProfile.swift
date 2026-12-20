import Foundation

struct DeviceProfile: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var deviceID: String
    // 2.4.151: per-car details for more than one car.
    var plate: String = ""          // shown on the car picture, e.g. "27 A 77884"
    var make: String = ""           // e.g. "Dodge"
    var model: String = ""          // e.g. "Journey"

    init(id: UUID = UUID(), name: String, deviceID: String, plate: String = "", make: String = "", model: String = "") {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.deviceID = deviceID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.plate = plate.trimmingCharacters(in: .whitespacesAndNewlines)
        self.make = make.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum CodingKeys: String, CodingKey { case id, name, deviceID, plate, make, model }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        deviceID = try c.decode(String.self, forKey: .deviceID)
        plate = try c.decodeIfPresent(String.self, forKey: .plate) ?? ""
        make = try c.decodeIfPresent(String.self, forKey: .make) ?? ""
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
    }

    /// The bundled photos are of the owner's white Dodge Journey.
    var hasJourneyPhoto: Bool {
        (make.isEmpty && model.isEmpty) ||
        (make.lowercased().contains("dodge") && model.lowercased().contains("journey"))
    }
}

/// Reads the selected car straight from what DeviceStore saved, for views
/// (car picture, CarPlay) that are not given the DeviceStore object.
enum CarProfiles {
    static var selected: DeviceProfile? {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: "journey.devices.v1"),
              let list = try? JSONDecoder().decode([DeviceProfile].self, from: data), !list.isEmpty else { return nil }
        if let s = d.string(forKey: "journey.selected-device.v1"), let id = UUID(uuidString: s),
           let p = list.first(where: { $0.id == id }) { return p }
        return list.first
    }
}
