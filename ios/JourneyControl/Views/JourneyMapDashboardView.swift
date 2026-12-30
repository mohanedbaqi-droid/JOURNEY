import SwiftUI
import MapKit

/// 2.4.125: the Map tab now uses the trip history the ESP stores on the main
/// board (TripStore, synced over MQTT). The old HTTPS "trip server" and the
/// app-only local history were removed.
struct JourneyMapDashboardView: View {
    @EnvironmentObject private var mqtt: MQTTService
    @ObservedObject private var store = TripStore.shared
    let vehicle: VehicleState
    let vehicleName: String
    let deviceID: String?

    @State private var selection: Section = .live
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var selectedTrip: Trip?
    @State private var selectedStop: TripStop?
    @State private var tripCamera: MapCameraPosition = .automatic

    private enum Section: CaseIterable, Identifiable {
        case live, trips, stops, statistics
        var id: Self { self }
        var title: String {
            switch self {
            case .live: return JL("مباشر", "Live")
            case .trips: return JL("الرحلات", "Trips")
            case .stops: return JL("الوقفات", "Stops")
            case .statistics: return JL("الإحصائيات", "Stats")
            }
        }
    }

    private var key: String { deviceID ?? "" }

    // MARK: - Header

    private var stateColor: Color {
        guard vehicle.online else { return .gray }
        if vehicle.gpsValid && vehicle.gpsSpeed >= 5 { return .green }
        guard vehicle.rpmValid else { return .gray }
        return vehicle.simulatedEngineRunning ? .green : .yellow
    }

    private var stateText: String {
        guard vehicle.online else { return JL("غير متصل", "Offline") }
        if vehicle.gpsValid && vehicle.gpsSpeed >= 5 { return JL("تتحرك", "Moving") }
        guard vehicle.rpmValid else { return JL("واقفة", "Parked") }
        return vehicle.simulatedEngineRunning ? JL("المحرك يعمل", "Engine on") : JL("واقفة", "Parked")
    }

    private var speedNow: Int {
        if vehicle.speedValid { return vehicle.speedKph }
        return vehicle.gpsValid ? Int(vehicle.gpsSpeed.rounded()) : 0
    }

    var body: some View {
        if OwnerEntry.mapsAllowed(vehicle.ownerList) {
            dashboard
        } else {
            MapsBlockedView()
        }
    }

    private var dashboard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Circle().fill(stateColor).frame(width: 10, height: 10)
                Text(stateText).font(.subheadline.bold())
                Spacer()
                Text("\(speedNow) " + JL("كم/س", "km/h"))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(speedNow > 0 ? .primary : .secondary)
                Image(systemName: vehicle.gpsValid ? "location.fill" : "location.slash")
                    .foregroundStyle(vehicle.gpsValid ? .green : .secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.ultraThinMaterial)

            Picker(JL("القسم", "Section"), selection: $selection) {
                ForEach(Section.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 10).padding(.vertical, 8)

            Group {
                switch selection {
                case .live:
                    VStack(spacing: 0) {
                        VehicleMapView(vehicle: vehicle, vehicleName: vehicleName, deviceID: deviceID)
                            .environmentObject(mqtt)
                        todayStrip
                    }
                case .trips:
                    tripsPage
                case .stops:
                    stopsPage
                case .statistics:
                    statsPage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { if HomeTheme.current == .classic { Color.black } else { ThemedHomeBackground(theme: HomeTheme.current) } }
        .onAppear { if let first = days.first, !days.contains(day) { day = first }; mqtt.refreshTrack(key) }
        .onChange(of: day) { _ in selectedTrip = nil; selectedStop = nil; tripCamera = .automatic }
    }

    // MARK: - Data

    private var days: [Date] {
        _ = store.revision
        var list = store.days(key)
        let today = Calendar.current.startOfDay(for: Date())
        if !list.contains(today) { list.insert(today, at: 0) }
        return list
    }

    private var dayPoints: [TrackPoint] {
        _ = store.revision
        return store.points(key, on: day)
    }

    private var analysis: (trips: [Trip], stops: [TripStop]) { store.analyse(dayPoints) }

    // 2.4.133: share the car's location (Apple Maps + Google Maps links).
    private var carShareText: String? {
        var lat = vehicle.latitude, lon = vehicle.longitude
        var at: Date? = vehicle.gpsValid ? Date() : nil
        if !(vehicle.gpsValid && (abs(lat) > 0.0001 || abs(lon) > 0.0001)), let last = store.allPoints(key).last {
            lat = last.lat; lon = last.lon; at = Date(timeIntervalSince1970: last.t)
        }
        guard abs(lat) > 0.0001 || abs(lon) > 0.0001 else { return nil }
        return CarLocationShare.text(name: vehicleName, latitude: lat, longitude: lon, at: at)
    }

    // MARK: - Shared pieces

    private var dayBar: some View {
        HStack {
            Picker(JL("اليوم", "Day"), selection: $day) {
                ForEach(days, id: \.self) { Text(Self.dayText($0)).tag($0) }
            }
            .pickerStyle(.menu)
            Spacer()
            if !store.syncStatus.isEmpty {
                Text(store.syncStatus).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            if let share = carShareText {
                ShareLink(item: share) { Image(systemName: "square.and.arrow.up") }
            }
            Button { mqtt.requestTrackSync(key) } label: { Image(systemName: "arrow.clockwise") }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
    }

    private func dayMap(trips: [Trip], stops: [TripStop]) -> some View {
        Map(position: $tripCamera) {
            ForEach(trips) { trip in
                if trip.points.count > 1 {
                    MapPolyline(coordinates: trip.points.map(\.coordinate))
                        .stroke(selectedTrip == nil || selectedTrip == trip ? Color.orange : Color.orange.opacity(0.25),
                                style: StrokeStyle(lineWidth: selectedTrip == trip ? 6 : 4, lineCap: .round, lineJoin: .round))
                }
            }
            if let trip = selectedTrip, let first = trip.points.first, let last = trip.points.last {
                Annotation("", coordinate: first.coordinate) {
                    Circle().fill(.green).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2))
                }
                Annotation("", coordinate: last.coordinate) {
                    Circle().fill(.red).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
            ForEach(stops) { stop in
                Annotation(selectedStop == stop ? Self.durationText(stop.duration) : "", coordinate: stop.coordinate, anchor: .bottom) {
                    Image(systemName: "parkingsign.circle.fill")
                        .font(selectedStop == stop ? .title : .title3)
                        .foregroundStyle(.white, JourneyTheme.icon(.blue))
                }
            }
            if vehicle.gpsValid {
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: vehicle.latitude, longitude: vehicle.longitude)) {
                    Image(systemName: "car.fill").font(.caption).foregroundStyle(.white)
                        .padding(6).background(Circle().fill(JourneyTheme.highlight))
                }
            }
        }
        .mapControls { MapCompass() }
        .frame(height: 260)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal, 12)
    }

    private func focus(on coordinates: [CLLocationCoordinate2D]) {
        guard !coordinates.isEmpty else { return }
        let lats = coordinates.map(\.latitude), lons = coordinates.map(\.longitude)
        let center = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2,
                                            longitude: (lons.min()! + lons.max()!) / 2)
        let span = MKCoordinateSpan(latitudeDelta: max((lats.max()! - lats.min()!) * 1.4, 0.004),
                                    longitudeDelta: max((lons.max()! - lons.min()!) * 1.4, 0.004))
        withAnimation { tripCamera = .region(MKCoordinateRegion(center: center, span: span)) }
    }

    private func emptyState(_ title: String, _ detail: String, _ symbol: String) -> some View {
        ContentUnavailableView(title, systemImage: symbol, description: Text(detail))
            .frame(maxWidth: .infinity, minHeight: 180)
    }

    /// 2.4.252: speed, and what was driven today.
    private var todayStrip: some View {
        _ = store.revision
        let trips = store.analyse(store.points(key, on: Calendar.current.startOfDay(for: Date()))).trips
        return BigStats(items: [
            ("\(speedNow)", JL("كم/س", "km/h")),
            (Self.distanceText(trips.reduce(0) { $0 + $1.distance }), JL("اليوم", "Today")),
            ("\(trips.count)", JL("الرحلات", "Trips")),
            (Self.durationText(trips.reduce(0) { $0 + $1.duration }), JL("وقت القيادة", "Driving")),
        ])
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 18).fill(JourneyTheme.card))
        .padding(.horizontal, 8).padding(.bottom, 6)
    }

    // MARK: - Trips

    private var tripsPage: some View {
        let a = analysis
        return ScrollView {
            VStack(spacing: 10) {
                dayBar
                dayMap(trips: a.trips, stops: [])
                HStack {
                    summary(JL("الرحلات", "Trips"), "\(a.trips.count)")
                    summary(JL("المسافة", "Distance"), Self.distanceText(a.trips.reduce(0) { $0 + $1.distance }))
                    summary(JL("وقت القيادة", "Driving"), Self.durationText(a.trips.reduce(0) { $0 + $1.duration }))
                }
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: HomeTheme.current.cornerRadius * 0.6).fill(JourneyTheme.card))
                .padding(.horizontal, 12)

                if !a.trips.isEmpty {
                    TripStatsBar(deviceID: key, trips: selectedTrip.map { [$0] } ?? a.trips)
                        .padding(.horizontal, 12)
                }

                if a.trips.isEmpty {
                    emptyState(JL("لا رحلات بهذا اليوم", "No trips this day"),
                               JL("الرحلات تنحفظ بالسيارة وتوصل هنا أول ما يتصل التطبيق.", "Trips are stored in the car and arrive when the app connects."),
                               "car.side")
                }
                ForEach(a.trips.reversed()) { trip in
                    Button {
                        selectedTrip = selectedTrip == trip ? nil : trip
                        focus(on: selectedTrip.map { $0.points.map(\.coordinate) } ?? a.trips.flatMap { $0.points.map(\.coordinate) })
                    } label: {
                        tripRow(trip)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 90)
        }
    }

    private func tripRow(_ trip: Trip) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill")
                .font(.title3).foregroundStyle(.orange)
                .frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(Self.timeText(trip.start)) ← \(Self.timeText(trip.end))")
                    .font(.subheadline.bold().monospacedDigit())
                Text("\(Self.distanceText(trip.distance)) • \(Self.durationText(trip.duration)) • " +
                     JL("أعلى", "max") + " \(Int(trip.maxSpeed.rounded())) " + JL("كم/س", "km/h"))
                    .font(.caption).foregroundStyle(.secondary)
                Text(JL("الكلفة تقريباً ", "About ") + CarCareFormat.money(CarCareStore.shared.tripLiters(key, trip) * CarCareStore.shared.estimatePrice))
                    .font(.caption.bold()).foregroundStyle(JourneyTheme.highlight)
            }
            Spacer()
            if selectedTrip == trip { Image(systemName: "checkmark.circle.fill").foregroundStyle(.orange) }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: HomeTheme.current.cornerRadius * 0.6).fill(selectedTrip == trip ? JourneyTheme.highlight.opacity(0.22) : JourneyTheme.card))
        .padding(.horizontal, 12)
    }

    // MARK: - Stops

    private var stopsPage: some View {
        let a = analysis
        return ScrollView {
            VStack(spacing: 10) {
                dayBar
                dayMap(trips: a.trips, stops: a.stops)
                if a.stops.isEmpty {
                    emptyState(JL("لا وقفات بهذا اليوم", "No stops this day"),
                               JL("أي وقفة ٣ دقائق أو أكثر تطلع هنا.", "Any stop of 3 minutes or more shows here."),
                               "parkingsign.circle")
                }
                ForEach(a.stops.reversed()) { stop in
                    Button {
                        selectedStop = selectedStop == stop ? nil : stop
                        if let s = selectedStop {
                            withAnimation {
                                tripCamera = .region(MKCoordinateRegion(center: s.coordinate,
                                                                        span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)))
                            }
                        } else { tripCamera = .automatic }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "parkingsign.circle.fill")
                                .font(.title2).foregroundStyle(.white, JourneyTheme.icon(.blue)).frame(width: 34)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("\(Self.timeText(stop.start)) ← \(Self.timeText(stop.end))")
                                    .font(.subheadline.bold().monospacedDigit())
                                Text(JL("مدة الوقوف ", "Stopped ") + Self.durationText(stop.duration))
                                    .font(.caption).foregroundStyle(.secondary)
                                if let line = IdleText.line(key, from: stop.start, to: stop.end) {
                                    Text(line).font(.caption.bold()).foregroundStyle(.orange)
                                }
                            }
                            Spacer()
                            Button {
                                let item = MKMapItem(placemark: MKPlacemark(coordinate: stop.coordinate))
                                item.name = JL("وقفة Sayarti IQ", "Sayarti IQ stop")
                                item.openInMaps()
                            } label: { Image(systemName: "map").foregroundStyle(JourneyTheme.highlight) }
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: HomeTheme.current.cornerRadius * 0.6).fill(selectedStop == stop ? JourneyTheme.highlight.opacity(0.22) : JourneyTheme.card))
                        .padding(.horizontal, 12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 90)
        }
    }

    // MARK: - Statistics (last 7 days)

    private struct DayStat: Identifiable {
        let id: Date
        let distance: CLLocationDistance
        let driving: TimeInterval
        let trips: Int
        let maxSpeed: Double
    }

    private var weekStats: [DayStat] {
        _ = store.revision
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<7).compactMap { cal.date(byAdding: .day, value: -$0, to: today) }.map { d in
            let a = store.analyse(store.points(key, on: d))
            return DayStat(id: d,
                           distance: a.trips.reduce(0) { $0 + $1.distance },
                           driving: a.trips.reduce(0) { $0 + $1.duration },
                           trips: a.trips.count,
                           maxSpeed: a.trips.map(\.maxSpeed).max() ?? 0)
        }
    }

    private var statsPage: some View {
        let week = weekStats
        let maxDistance = max(week.map(\.distance).max() ?? 0, 1)
        return ScrollView {
            VStack(spacing: 12) {
                Text(JL("آخر ٧ أيام", "Last 7 days")).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.top, 6)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    statTile(JL("المسافة", "Distance"), Self.distanceText(week.reduce(0) { $0 + $1.distance }), "road.lanes")
                    statTile(JL("الرحلات", "Trips"), "\(week.reduce(0) { $0 + $1.trips })", "car.side")
                    statTile(JL("وقت القيادة", "Driving"), Self.durationText(week.reduce(0) { $0 + $1.driving }), "clock")
                    statTile(JL("أعلى سرعة", "Top speed"), "\(Int((week.map(\.maxSpeed).max() ?? 0).rounded())) " + JL("كم/س", "km/h"), "speedometer")
                }
                .padding(.horizontal, 12)

                VStack(spacing: 8) {
                    ForEach(week) { d in
                        HStack(spacing: 10) {
                            Text(Self.dayText(d.id)).font(.caption).frame(width: 92, alignment: .leading)
                            GeometryReader { g in
                                RoundedRectangle(cornerRadius: 4).fill(Color.orange)
                                    .frame(width: max(g.size.width * d.distance / maxDistance, d.distance > 0 ? 4 : 0))
                            }
                            .frame(height: 10)
                            Text(Self.distanceText(d.distance)).font(.caption.monospacedDigit())
                                .frame(width: 62, alignment: .trailing)
                        }
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: HomeTheme.current.cornerRadius * 0.6).fill(JourneyTheme.card))
                .padding(.horizontal, 12)

                HStack {
                    Text(JL("آخر مزامنة ويه السيارة", "Last sync with the car"))
                    Spacer()
                    let t = store.lastSynced(key)
                    Text(t == 0 ? "—" : Self.timeText(Date(timeIntervalSince1970: TimeInterval(t))))
                        .monospacedDigit()
                    Button { mqtt.requestTrackSync(key) } label: { Image(systemName: "arrow.clockwise") }
                }
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 14)
            }
            .padding(.bottom, 90)
        }
    }

    private func statTile(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(.orange)
            Text(value).font(.title3.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: HomeTheme.current.cornerRadius * 0.6).fill(JourneyTheme.card))
    }

    private func summary(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit())
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Formatting

    static func dayText(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return JL("اليوم", "Today") }
        if Calendar.current.isDateInYesterday(d) { return JL("أمس", "Yesterday") }
        let f = DateFormatter(); f.dateFormat = "EEEE d MMM"
        return f.string(from: d)
    }

    static func timeText(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "h:mm a"
        return f.string(from: d)
    }

    static func distanceText(_ m: CLLocationDistance) -> String {
        m >= 1000 ? String(format: JL("%.1f كم", "%.1f km"), m / 1000) : String(format: JL("%.0f م", "%.0f m"), m)
    }

    static func durationText(_ s: TimeInterval) -> String { TripsSheet.durationText(s) }
}
