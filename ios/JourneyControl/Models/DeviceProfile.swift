import Foundation

struct DeviceProfile: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var deviceID: String
    // 2.4.151: per-car details for more than one car.
    var plate: String = ""          // shown on the car picture, e.g. "27 A 77884"
    var make: String = ""           // e.g. "Dodge"
    var model: String = ""          // e.g. "Journey"
    var color: String = ""          // paint of the drawn car, a CarPaint id
    var drawn: Bool = false         // show the drawn car instead of the bundled photo
    var year: Int = 0               // model year, 0 = not given
    var shape: String = ""          // drawing for this make/model/year (CarCatalog)

    /// Added by its owner but no board linked yet.
    var isLinked: Bool { !deviceID.isEmpty }

    init(id: UUID = UUID(), name: String, deviceID: String, plate: String = "", make: String = "", model: String = "", color: String = "") {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.deviceID = deviceID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.plate = plate.trimmingCharacters(in: .whitespacesAndNewlines)
        self.make = make.trimmingCharacters(in: .whitespacesAndNewlines)
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.color = color
    }

    private enum CodingKeys: String, CodingKey { case id, name, deviceID, plate, make, model, color, drawn, year, shape }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        deviceID = try c.decode(String.self, forKey: .deviceID)
        plate = try c.decodeIfPresent(String.self, forKey: .plate) ?? ""
        make = try c.decodeIfPresent(String.self, forKey: .make) ?? ""
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? ""
        drawn = try c.decodeIfPresent(Bool.self, forKey: .drawn) ?? false
        year = try c.decodeIfPresent(Int.self, forKey: .year) ?? 0
        shape = try c.decodeIfPresent(String.self, forKey: .shape) ?? ""
    }

    /// The bundled photos are of the owner's white Dodge Journey.
    var hasJourneyPhoto: Bool {
        make.lowercased().contains("dodge") && model.lowercased().contains("journey")
    }
}

/// Reads the selected car straight from what DeviceStore saved, for views
/// (car picture, CarPlay) that are not given the DeviceStore object.
enum CarProfiles {
    /// Every saved car, read straight from storage (safe off the main actor).
    static var all: [DeviceProfile] {
        guard let data = UserDefaults.standard.data(forKey: "journey.devices.v1"),
              let list = try? JSONDecoder().decode([DeviceProfile].self, from: data) else { return [] }
        return list
    }

    /// The car's own name for notification titles.
    static func name(_ deviceID: String) -> String {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: "journey.devices.v1"),
              let list = try? JSONDecoder().decode([DeviceProfile].self, from: data),
              let car = list.first(where: { $0.deviceID == deviceID }), !car.name.isEmpty else { return "Sayarti IQ" }
        return car.name
    }

    static var selected: DeviceProfile? {
        let d = UserDefaults.standard
        guard let data = d.data(forKey: "journey.devices.v1"),
              let list = try? JSONDecoder().decode([DeviceProfile].self, from: data), !list.isEmpty else { return nil }
        if let s = d.string(forKey: "journey.selected-device.v1"), let id = UUID(uuidString: s),
           let p = list.first(where: { $0.id == id }) { return p }
        return list.first
    }
}

/// 2.4.152: settings and readings kept separately for each car.
enum CarKey {
    static func k(_ base: String, _ id: String) -> String { id.isEmpty ? base : "\(base).\(id)" }
    static var selectedID: String { CarProfiles.selected?.deviceID ?? "" }
    static func sel(_ base: String) -> String { k(base, selectedID) }

    /// Before 2.4.152 these were saved once for the whole app.
    static let perCarKeys = [
        "care.lastFuelPct", "care.lastFuelAt", "care.tankLiters", "care.manualConsumption",
        "last.outsideTemp", "last.cabinTemp", "journey.care.startlog",
        "journey.alert.lowFuel", "journey.alert.harshBrake", "journey.alert.harshAccel", "journey.alert.speedLimit", "journey.alert.roadLimit", "journey.alert.coolantLimit", "journey.alert.rpmLimit", "journey.alert.cabinHot",
        "journey.alert.zoneRadius", "journey.alert.zoneLat", "journey.alert.zoneLon",
        "journey.sched.enabled", "journey.sched.hour", "journey.sched.minute", "journey.sched.days",
    ]

    /// Copies the old app-wide values to the owner's car, once.
    static func migrate(to id: String) {
        let d = UserDefaults.standard
        guard !id.isEmpty, !d.bool(forKey: "journey.percar.migrated.v1") else { return }
        for base in perCarKeys where d.object(forKey: k(base, id)) == nil {
            if let v = d.object(forKey: base) { d.set(v, forKey: k(base, id)) }
        }
        d.set(true, forKey: "journey.percar.migrated.v1")
    }
}
