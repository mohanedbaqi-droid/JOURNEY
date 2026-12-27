import SwiftUI

private enum JourneyCarAppearance: String, CaseIterable, Identifiable {
    case front, angled

    var id: String { rawValue }
    var title: String {
        switch self {
        case .front: return JL("أمامي — بيبان وأضواء متحركة", "Front — animated doors and lights")
        case .angled: return JL("زاوية جانبية — باب السايق والأضواء", "Angled — driver door and lights")
        }
    }
    var asset: String { self == .front ? "JourneyLayerBody" : "JourneyLEDClosed" }
}

struct JourneySelectedCarView: View {
    let state: VehicleState
    @AppStorage("journey.settings.carAppearance") private var selection = "front"
    @AppStorage(CarPhotoStore.revisionKey) private var photoRev = 0
    @AppStorage("journey.demo.enabled") private var demoEnabled = false
    // Redraw when a car's colour or plate is edited.
    @AppStorage("journey.devices.v1") private var savedCars = Data()

    var body: some View {
        if CarDemoView<AnyView>.available {
            CarDemoView(state: state, normal: AnyView(car))
        } else {
            car
        }
    }

    @ViewBuilder private var car: some View {
        let _ = (photoRev, savedCars)
        if let car = CarProfiles.selected, let photo = CarPhotoStore.image(car.deviceID) {
            CustomCarPhotoView(state: state, profile: car, image: photo)
        } else if let car = CarProfiles.selected, car.drawn || !car.hasJourneyPhoto,
                  let figure = CarFigure.load(car.shape) {
            // The drawing made for this make, model and year.
            FigureCarView(state: state, shape: car.shape, figure: figure, color: car.color, plate: car.plate,
                          title: "\(car.make) \(car.model)" + (car.year > 0 ? " \(car.year)" : ""))
        } else if CarProfiles.selected?.drawn == true || !(CarProfiles.selected?.hasJourneyPhoto ?? demoEnabled) {
            // No car yet, or a car with no photo: the generic picture.
            GenericCarView(state: state, profile: CarProfiles.selected)
        } else if JourneyCarAppearance(rawValue: selection) == .angled {
            JourneyAngledCarView(state: state)
        } else {
            CarVisualView(state: state)
        }
    }
}

