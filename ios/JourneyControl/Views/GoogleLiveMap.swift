import SwiftUI
import CoreLocation
import GoogleMaps

/// 2.4.216: the live map drawn by Google, with traffic. Used only after the user
/// pastes their own Maps SDK key in the settings; without it Apple's map stays.
/// Apple's walking route is not drawn here (MapKit data stays on Apple's map).
struct GoogleLiveMap: UIViewRepresentable {
    static let keyName = "journey.google.mapsKey"
    /// Written into Info.plist by the build from the GOOGLE_MAPS_KEY secret.
    static let builtInKey = Bundle.main.object(forInfoDictionaryKey: "GoogleMapsKey") as? String ?? ""

    let apiKey: String
    let car: CLLocationCoordinate2D?
    let course: Double
    let moving: Bool
    let tint: UIColor
    let trips: [[CLLocationCoordinate2D]]
    let stops: [CLLocationCoordinate2D]
    let selected: Bool
    let follow: Bool
    /// The other saved cars: name and place.
    let others: [(String, CLLocationCoordinate2D)]

    // The SDK takes one key per launch.
    @MainActor private static var provided = false

    final class Coordinator {
        var drawn = ""
        var centred = ""
        var carMarker: GMSMarker?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> GMSMapView {
        if !Self.provided { Self.provided = GMSServices.provideAPIKey(apiKey) }
        let options = GMSMapViewOptions()
        options.camera = GMSCameraPosition(latitude: car?.latitude ?? 30.5154, longitude: car?.longitude ?? 47.8213, zoom: 15)
        let map = GMSMapView(options: options)
        map.isTrafficEnabled = true
        map.isMyLocationEnabled = true
        map.settings.myLocationButton = true
        map.settings.compassButton = true
        return map
    }

    func updateUIView(_ map: GMSMapView, context: Context) {
        let memory = context.coordinator
        // Trails and stops only change now and then; do not redraw them every second.
        let drawing = "\(selected)-\(trips.map(\.count))-\(stops.count)-" + others.map { "\($0.0),\($0.1.latitude),\($0.1.longitude)" }.joined(separator: ";")
        if drawing != memory.drawn {
            memory.drawn = drawing
            map.clear()
            memory.carMarker = nil
            for points in trips {
                let path = GMSMutablePath()
                points.forEach { path.add($0) }
                let line = GMSPolyline(path: path)
                line.strokeWidth = 5
                line.strokeColor = selected ? .systemPurple : .systemOrange
                line.map = map
            }
            for stop in stops {
                let marker = GMSMarker(position: stop)
                marker.icon = GMSMarker.markerImage(with: .systemBlue)
                marker.map = map
            }
            for other in others {
                let marker = GMSMarker(position: other.1)
                marker.title = other.0
                marker.icon = GMSMarker.markerImage(with: .systemPurple)
                marker.map = map
            }
        }
        if let car {
            let marker = memory.carMarker ?? GMSMarker()
            marker.position = car
            marker.icon = GMSMarker.markerImage(with: tint)
            marker.isFlat = true
            marker.rotation = moving ? course : 0
            marker.map = map
            memory.carMarker = marker
        }
        if selected, let first = trips.first?.first {
            let target = "trip-\(first.latitude),\(first.longitude)"
            guard memory.centred != target else { return }
            memory.centred = target
            var bounds = GMSCoordinateBounds(coordinate: first, coordinate: first)
            trips.joined().forEach { bounds = bounds.includingCoordinate($0) }
            map.animate(with: GMSCameraUpdate.fit(bounds, withPadding: 50))
        } else if !follow, !others.isEmpty, let first = car ?? others.first?.1 {
            // All the cars in one view, once; after that the driver moves the map.
            let target = "all-\(others.count)"
            guard memory.centred != target, !memory.centred.hasPrefix("trip-") else { return }
            memory.centred = target
            var bounds = GMSCoordinateBounds(coordinate: first, coordinate: first)
            others.forEach { bounds = bounds.includingCoordinate($0.1) }
            map.animate(with: GMSCameraUpdate.fit(bounds, withPadding: 60))
        } else if follow, let car {
            let target = "\(car.latitude),\(car.longitude)"
            guard memory.centred != target else { return }
            memory.centred = target
            // The zoom stays as the driver left it; the map turns with the car.
            map.animate(to: GMSCameraPosition(target: car, zoom: map.camera.zoom,
                                              bearing: moving ? course : map.camera.bearing,
                                              viewingAngle: map.camera.viewingAngle))
        }
    }
}
