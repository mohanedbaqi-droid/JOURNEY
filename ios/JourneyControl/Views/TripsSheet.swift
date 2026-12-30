import SwiftUI
import CoreLocation

/// 2.4.122: trips by day, with the stops between them, like a tracker app.
struct TripsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var mqtt: MQTTService
    @ObservedObject private var store = TripStore.shared
    let deviceID: String
    @Binding var selected: Trip?
    @State private var day = Calendar.current.startOfDay(for: Date())

    var body: some View {
        NavigationStack {
            List { Group {
                Section {
                    Picker(JL("اليوم", "Day"), selection: $day) {
                        ForEach(days, id: \.self) { d in Text(dayText(d)).tag(d) }
                    }
                    let a = analysis
                    HStack {
                        summary(JL("الرحلات", "Trips"), "\(a.trips.count)")
                        Divider()
                        summary(JL("المسافة", "Distance"), distanceText(a.trips.reduce(0) { $0 + $1.distance }))
                        Divider()
                        summary(JL("وقت القيادة", "Driving"), Self.durationText(a.trips.reduce(0) { $0 + $1.duration }))
                        Divider()
                        summary(JL("البانزين", "Fuel"), dayFuelCost(a.trips))
                    }
                    .frame(maxWidth: .infinity)
                    if !store.syncStatus.isEmpty {
                        Label(store.syncStatus, systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                let items = timeline
                if items.isEmpty {
                    Section {
                        Text(JL("ما اكو رحلات مسجلة بهذا اليوم", "No trips recorded this day"))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section(JL("الخط الزمني", "Timeline")) {
                        ForEach(items) { item in
                            switch item.kind {
                            case .trip(let trip):
                                Button {
                                    selected = trip
                                    dismiss()
                                } label: { tripRow(trip) }
                            case .stop(let stop):
                                stopRow(stop)
                            }
                        }
                    }
                }
            }
.listRowBackground(JourneyRowBackground())
}
            .journeyThemedList()
            .navigationTitle(JL("الرحلات والوقفات", "Trips & stops"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(JL("إغلاق", "Close")) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { mqtt.requestTrackSync(deviceID) } label: { Image(systemName: "arrow.clockwise") }
                }
            }
            .onAppear {
                if let first = days.first, !days.contains(day) { day = first }
                mqtt.refreshTrack(deviceID)
            }
        }
    }

    private var days: [Date] {
        _ = store.revision
        var list = store.days(deviceID)
        let today = Calendar.current.startOfDay(for: Date())
        if !list.contains(today) { list.insert(today, at: 0) }
        return list
    }

    private var analysis: (trips: [Trip], stops: [TripStop]) {
        _ = store.revision
        return store.analyse(store.points(deviceID, on: day))
    }

    private struct Item: Identifiable {
        enum Kind { case trip(Trip), stop(TripStop) }
        let id: String
        let time: Date
        let kind: Kind
    }

    private var timeline: [Item] {
        let a = analysis
        let trips = a.trips.map { Item(id: "t\($0.id)", time: $0.start, kind: .trip($0)) }
        let stops = a.stops.map { Item(id: "s\($0.id)", time: $0.start, kind: .stop($0)) }
        return (trips + stops).sorted { $0.time > $1.time }
    }

    private func tripRow(_ trip: Trip) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "car.fill")
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(JourneyTheme.icon(.purple), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text("\(timeText(trip.start)) ← \(timeText(trip.end))")
                    .font(.subheadline.bold().monospacedDigit())
                Text("\(distanceText(trip.distance)) • \(Self.durationText(trip.duration)) • \(JL("أعلى سرعة", "max")) \(Int(trip.maxSpeed)) \(JL("كم/س", "km/h"))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(tripFuelLine(trip))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "map").foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
    }

    private func dayFuelCost(_ trips: [Trip]) -> String {
        let liters: Double = trips.reduce(0) { $0 + CarCareStore.shared.tripLiters(deviceID, $1) }
        return CarCareFormat.money(liters * CarCareStore.shared.estimatePrice)
    }

    private func tripFuelLine(_ trip: Trip) -> String {
        let km: Double = trip.distance / 1000
        let hours: Double = trip.duration / 3600
        let avg: Int = hours > 0 ? Int(km / hours) : 0
        let liters: Double = CarCareStore.shared.tripLiters(deviceID, trip)
        let cost: String = CarCareFormat.money(liters * CarCareStore.shared.estimatePrice)
        let speed: String = JL("معدل ", "avg ") + "\(avg) " + JL("كم/س", "km/h")
        return speed + " • ~" + CarCareFormat.liters(liters) + " • " + cost
    }

    private func stopRow(_ stop: TripStop) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "parkingsign")
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(JourneyTheme.icon(.blue), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                if let line = IdleText.line(deviceID, from: stop.start, to: stop.end) {
                    Text(line).font(.caption.bold()).foregroundStyle(.orange)
                }
                Text(JL("وقوف", "Stopped") + " \(Self.durationText(stop.duration))")
                    .font(.subheadline.bold())
                Text("\(timeText(stop.start)) ← \(timeText(stop.end))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func summary(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.headline.monospacedDigit())
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func dayText(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return JL("اليوم", "Today") }
        if Calendar.current.isDateInYesterday(d) { return JL("أمس", "Yesterday") }
        let f = DateFormatter(); f.dateFormat = "EEEE d MMM"
        return f.string(from: d)
    }

    private func timeText(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "h:mm a"
        return f.string(from: d)
    }

    private func distanceText(_ m: CLLocationDistance) -> String {
        m >= 1000 ? String(format: JL("%.1f كم", "%.1f km"), m / 1000) : String(format: JL("%.0f م", "%.0f m"), m)
    }

    static func durationText(_ s: TimeInterval) -> String {
        let minutes = Int(s / 60)
        if minutes < 60 { return "\(max(minutes, 1)) " + JL("د", "min") }
        return "\(minutes / 60) " + JL("س", "h") + " \(minutes % 60) " + JL("د", "min")
    }
}

/// Distance, speed, engine temperature and fuel for the trip(s) drawn on a map.
struct TripStatsBar: View {
    let deviceID: String
    let trips: [Trip]

    var body: some View {
        let km = trips.reduce(0) { $0 + $1.distance } / 1000
        let hours = trips.reduce(0) { $0 + $1.duration } / 3600
        let top = trips.map(\.maxSpeed).max() ?? 0
        let temp = trips.compactMap(\.maxTemp).max()
        let rpm = trips.compactMap(\.maxRpm).max()
        let liters = km * CarCareStore.shared.consumptionOrDefault(deviceID) / 100
        let kmh = JL("كم/س", "km/h")
        VStack(spacing: 6) {
            HStack {
                cell(JL("المسافة", "Distance"), String(format: JL("%.1f كم", "%.1f km"), km))
                cell(JL("معدل السرعة", "Average speed"), "\(hours > 0 ? Int(km / hours) : 0) \(kmh)")
                cell(JL("أعلى سرعة", "Max speed"), "\(Int(top.rounded())) \(kmh)")
            }
            HStack {
                cell(JL("أعلى RPM", "Max RPM"), rpm.map { "\($0)" } ?? "—")
                cell(JL("حرارة المحرك", "Engine temperature"), temp.map { "\($0) °C" } ?? "—")
                cell(JL("البانزين", "Fuel"), "~" + CarCareFormat.liters(liters))
                cell(JL("الكلفة", "Cost"), "~" + CarCareFormat.money(liters * CarCareStore.shared.estimatePrice))
            }
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func cell(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.subheadline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// "Engine on 12 min, about 110 IQD" for a stop where the engine kept running.
@MainActor
enum IdleText {
    static func line(_ id: String, from: Date, to: Date) -> String? {
        let seconds = TripStore.shared.idleSeconds(id, from: from.timeIntervalSince1970, to: to.timeIntervalSince1970)
        guard seconds >= 60 else { return nil }
        let care = CarCareStore.shared
        let liters = care.idleLiters(id, seconds: seconds)
        let cost = liters > 0 ? " • ~" + CarCareFormat.money(liters * care.estimatePrice) : ""
        return JL("المحرك شغال ", "Engine on ") + "\(Int(seconds / 60)) " + JL("دقيقة", "min") + cost
    }
}
