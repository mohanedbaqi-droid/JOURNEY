import SwiftUI
import CoreLocation
import MapLibre

/// 2.4.278: the live map drawn by MapLibre from OpenFreeMap's OpenStreetMap
/// tiles, the same map on both phones.
struct VectorLiveMap: UIViewRepresentable {
    let car: CLLocationCoordinate2D?
    let carName: String
    let course: Double
    let moving: Bool
    let tint: UIColor
    let trips: [[CLLocationCoordinate2D]]
    let stops: [(String, CLLocationCoordinate2D)]
    let selected: Bool
    let follow: Bool
    /// The other saved cars: name and place.
    let others: [(String, CLLocationCoordinate2D)]
    /// Road route to a searched place, or on foot from the phone to the car.
    let route: [CLLocationCoordinate2D]
    let destination: MapPlace?
    /// Bumped by the car and phone buttons.
    let carRequest: Int
    let phoneRequest: Int
    let dark: Bool
    let compassTop: CGFloat
    let onUserMove: () -> Void
    /// 2.4.283: while driving a route the map stays with the driver.
    var driver: CLLocationCoordinate2D? = nil
    var heading: Double = 0
    /// 2.4.288: without internet the downloaded map is drawn.
    @ObservedObject var offline = OfflineMaps.shared

    /// 2.4.281: always the light style; names on the dark one could not be read.
    @MainActor
    static func style(dark: Bool, near: CLLocationCoordinate2D? = nil) -> URL {
        if !OfflineMaps.shared.online, let saved = OfflineMaps.shared.styleURL(near: near) { return saved }
        return URL(string: "https://tiles.openfreemap.org/styles/liberty")!
    }

    final class Pin: MLNPointAnnotation {
        var symbol = "car.fill"
        var color = UIColor.systemBlue
        var turn = 0.0
        var size: CGFloat = 38
    }

    final class Line: MLNPolyline {}

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var onUserMove: () -> Void = {}
        var drawn = ""
        var lines: [MLNAnnotation] = []
        var colors: [ObjectIdentifier: UIColor] = [:]
        var widths: [ObjectIdentifier: CGFloat] = [:]
        var carPin: Pin?
        var carLook = ""
        var centred = ""
        var carRequest = 0
        var phoneRequest = 0
        var painted: HomeTheme?

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            painted = HomeTheme.current
            MapPaint.apply(style, theme: HomeTheme.current)
            // 2.4.292: lines handed over before the map was ready showed only
            // at the next change, so put them on again now that it is.
            if !lines.isEmpty {
                mapView.removeAnnotations(lines)
                mapView.addAnnotations(lines)
            }
        }

        /// A new theme loads the map afresh, then paints it.
        func repaintIfNeeded(_ mapView: MLNMapView) {
            guard let painted, painted != HomeTheme.current else { return }
            self.painted = nil
            mapView.reloadStyle(nil)
        }

        func mapView(_ mapView: MLNMapView, viewFor annotation: MLNAnnotation) -> MLNAnnotationView? {
            guard let pin = annotation as? Pin else { return nil }
            let view = MLNAnnotationView(annotation: pin, reuseIdentifier: nil)
            view.frame = CGRect(x: 0, y: 0, width: pin.size, height: pin.size)
            view.backgroundColor = pin.color
            view.layer.cornerRadius = pin.size / 2
            view.layer.borderColor = UIColor.white.cgColor
            view.layer.borderWidth = 2
            let image = UIImageView(image: UIImage(systemName: pin.symbol))
            image.tintColor = .white
            image.contentMode = .scaleAspectFit
            image.frame = view.bounds.insetBy(dx: pin.size * 0.24, dy: pin.size * 0.24)
            image.transform = CGAffineTransform(rotationAngle: CGFloat(pin.turn * .pi / 180))
            view.addSubview(image)
            return view
        }

        func mapView(_ mapView: MLNMapView, annotationCanShowCallout annotation: MLNAnnotation) -> Bool {
            annotation.title??.isEmpty == false
        }
        func mapView(_ mapView: MLNMapView, strokeColorForShapeAnnotation annotation: MLNShape) -> UIColor {
            colors[ObjectIdentifier(annotation)] ?? .systemOrange
        }
        func mapView(_ mapView: MLNMapView, lineWidthForPolylineAnnotation annotation: MLNPolyline) -> CGFloat {
            widths[ObjectIdentifier(annotation)] ?? 5
        }

        /// A finger on the map stops the following.
        func mapView(_ mapView: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            let gestures: MLNCameraChangeReason = [.gesturePan, .gesturePinch, .gestureRotate, .gestureZoomIn, .gestureZoomOut, .gestureOneFingerZoom]
            if !reason.intersection(gestures).isEmpty { DispatchQueue.main.async { self.onUserMove() } }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: CGRect(x: 0, y: 0, width: 320, height: 320), styleURL: Self.style(dark: dark, near: car))
        map.delegate = context.coordinator
        map.showsUserLocation = true
        map.logoView.isHidden = true
        map.attributionButtonPosition = .bottomLeft
        map.attributionButtonMargins = CGPoint(x: 10, y: 66)
        map.compassViewPosition = .topRight
        context.coordinator.carRequest = carRequest
        context.coordinator.phoneRequest = phoneRequest
        map.setCenter(car ?? CLLocationCoordinate2D(latitude: 30.5154, longitude: 47.8213), zoomLevel: 14.5, animated: false)
        return map
    }

    private func line(_ points: [CLLocationCoordinate2D], _ color: UIColor, _ memory: Coordinator) -> MLNAnnotation? {
        guard points.count > 1 else { return nil }
        var coordinates = points
        let shape = Line(coordinates: &coordinates, count: UInt(coordinates.count))
        memory.colors[ObjectIdentifier(shape)] = color
        return shape
    }

    private func pin(_ at: CLLocationCoordinate2D, _ title: String, _ symbol: String, _ color: UIColor, _ size: CGFloat) -> Pin {
        let p = Pin()
        p.coordinate = at
        p.title = title
        p.symbol = symbol
        p.color = color
        p.size = size
        return p
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        let memory = context.coordinator
        memory.onUserMove = onUserMove
        let style = Self.style(dark: dark, near: car)
        if map.styleURL != style { map.styleURL = style }
        memory.repaintIfNeeded(map)
        map.compassViewMargins = CGPoint(x: 18, y: compassTop)

        // Trails, stops and the other cars only change now and then.
        let drawing = "\(selected)-\(trips.map(\.count))-\(stops.count)-\(stops.last?.0 ?? "")-\(route.count)-\(route.last?.latitude ?? 0)-\(destination?.id ?? "")-"
            + others.map { "\($0.0),\($0.1.latitude),\($0.1.longitude)" }.joined(separator: ";")
        if drawing != memory.drawn {
            memory.drawn = drawing
            map.removeAnnotations(memory.lines)
            memory.colors = [:]
            var items: [MLNAnnotation] = trips.compactMap { line($0, selected ? .systemPurple : .systemOrange, memory) }
            if let road = line(route, .systemBlue, memory) { items.append(road) }
            if selected, let first = trips.first?.first { items.append(pin(first, "", "flag.fill", .systemGreen, 24)) }
            items += stops.map { pin($0.1, $0.0, "parkingsign", .systemBlue, 26) }
            items += others.map { pin($0.1, $0.0, "car.fill", .systemPurple, 36) }
            if let destination { items.append(pin(destination.coordinate, destination.name, "mappin", .systemRed, 36)) }
            memory.lines = items
            map.addAnnotations(items)
        }

        // The car marker is rebuilt when its look changes and only moved otherwise.
        let turn = moving ? course - map.direction : 0
        let look = "\(moving)-\(Int(turn / 10))-\(tint.description)"
        if let car {
            if let marker = memory.carPin, memory.carLook == look {
                marker.coordinate = car
            } else {
                if let old = memory.carPin { map.removeAnnotation(old) }
                let marker = pin(car, carName, moving ? "location.north.fill" : "car.fill", tint, 40)
                marker.turn = turn
                memory.carPin = marker
                memory.carLook = look
                map.addAnnotation(marker)
            }
        } else if let old = memory.carPin {
            map.removeAnnotation(old)
            memory.carPin = nil
        }

        if phoneRequest != memory.phoneRequest {
            memory.phoneRequest = phoneRequest
            if let me = map.userLocation?.location?.coordinate, CLLocationCoordinate2DIsValid(me) {
                map.setCenter(me, zoomLevel: max(map.zoomLevel, 15), animated: true)
            }
            return
        }
        if carRequest != memory.carRequest {
            memory.carRequest = carRequest
            memory.centred = ""
            if let car { map.setCenter(car, zoomLevel: max(map.zoomLevel, 15), animated: true) }
            return
        }
        if let driver {
            let target = "drive-\(driver.latitude),\(driver.longitude),\(Int(heading / 10))"
            guard memory.centred != target else { return }
            memory.centred = target
            map.setCenter(driver, zoomLevel: max(map.zoomLevel, 16.5), direction: heading, animated: true)
            return
        }
        if selected, let first = trips.first?.first {
            let target = "trip-\(first.latitude),\(first.longitude)"
            guard memory.centred != target else { return }
            memory.centred = target
            fit(map, trips.flatMap { $0 })
        } else if let destination, route.count > 1, !follow {
            let target = "route-\(destination.id)"
            guard memory.centred != target else { return }
            memory.centred = target
            fit(map, route)
        } else if !follow, !others.isEmpty, memory.centred.isEmpty {
            memory.centred = "all"
            fit(map, others.map(\.1) + (car.map { [$0] } ?? []))
        } else if follow, let car {
            let target = "\(car.latitude),\(car.longitude)"
            guard memory.centred != target else { return }
            memory.centred = target
            // The zoom stays as the driver left it; the map turns with the car.
            map.setCenter(car, zoomLevel: map.zoomLevel, direction: moving ? course : map.direction, animated: true)
        }
    }

    private func fit(_ map: MLNMapView, _ points: [CLLocationCoordinate2D]) {
        guard points.count > 1 else {
            if let one = points.first { map.setCenter(one, zoomLevel: 15, animated: true) }
            return
        }
        var coordinates = points
        map.setVisibleCoordinates(&coordinates, count: UInt(coordinates.count),
                                  edgePadding: UIEdgeInsets(top: 70, left: 40, bottom: 110, right: 40), animated: true)
    }
}

/// 2.4.280: a map of given lines and pins: the small home map, the day's trips.
struct VectorPlainMap: UIViewRepresentable {
    struct Path {
        let points: [CLLocationCoordinate2D]
        let color: UIColor
        var width: CGFloat = 4
    }
    struct Spot {
        let at: CLLocationCoordinate2D
        var title = ""
        let symbol: String
        let color: UIColor
        var size: CGFloat = 28
    }

    var paths: [Path] = []
    var spots: [Spot] = []
    /// What the view should hold; one point is shown close up.
    let focus: [CLLocationCoordinate2D]
    var dark = true
    @ObservedObject var offline = OfflineMaps.shared

    func makeCoordinator() -> VectorLiveMap.Coordinator { VectorLiveMap.Coordinator() }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: CGRect(x: 0, y: 0, width: 320, height: 250), styleURL: VectorLiveMap.style(dark: dark, near: focus.first))
        map.delegate = context.coordinator
        map.logoView.isHidden = true
        map.attributionButtonPosition = .bottomLeft
        map.setCenter(focus.first ?? CLLocationCoordinate2D(latitude: 30.5154, longitude: 47.8213), zoomLevel: 14, animated: false)
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        let memory = context.coordinator
        let style = VectorLiveMap.style(dark: dark, near: focus.first)
        if map.styleURL != style { map.styleURL = style }
        memory.repaintIfNeeded(map)

        let drawing = paths.map { "\($0.points.count),\($0.points.first?.latitude ?? 0),\($0.color.description),\($0.width)" }.joined()
            + spots.map { "\($0.at.latitude),\($0.at.longitude),\($0.title),\($0.size)" }.joined()
        if drawing != memory.drawn {
            memory.drawn = drawing
            map.removeAnnotations(memory.lines)
            memory.colors = [:]
            memory.widths = [:]
            var items: [MLNAnnotation] = []
            for path in paths where path.points.count > 1 {
                var coordinates = path.points
                let shape = VectorLiveMap.Line(coordinates: &coordinates, count: UInt(coordinates.count))
                memory.colors[ObjectIdentifier(shape)] = path.color
                memory.widths[ObjectIdentifier(shape)] = path.width
                items.append(shape)
            }
            for spot in spots {
                let pin = VectorLiveMap.Pin()
                pin.coordinate = spot.at
                pin.title = spot.title
                pin.symbol = spot.symbol
                pin.color = spot.color
                pin.size = spot.size
                items.append(pin)
            }
            memory.lines = items
            map.addAnnotations(items)
        }

        let target = "\(focus.count),\(focus.first?.latitude ?? 0),\(focus.first?.longitude ?? 0),\(focus.last?.latitude ?? 0)"
        guard target != memory.centred else { return }
        let first = memory.centred.isEmpty
        memory.centred = target
        if focus.count > 1 {
            var coordinates = focus
            map.setVisibleCoordinates(&coordinates, count: UInt(coordinates.count),
                                      edgePadding: UIEdgeInsets(top: 30, left: 30, bottom: 30, right: 30), animated: !first)
        } else if let only = focus.first {
            map.setCenter(only, zoomLevel: 15.5, animated: !first)
        }
    }
}
