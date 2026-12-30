import SwiftUI
import MapKit

// 2.4.251: what the home page tells you by itself (did the command arrive, are
// the readings old, where is the car) and the order of its parts.

/// "Sending…" after a button, then whether the board said it pressed it.
struct CommandStatusBanner: View {
    @EnvironmentObject private var mqtt: MQTTService
    let deviceID: String
    @State private var shown: Phase?
    @State private var key = ""
    @State private var token = UUID()

    private enum Phase { case sending, arrived, unknown }

    /// The board reports the remote's button being pressed, for these four.
    private var confirmed: Bool {
        guard !key.isEmpty else { return false }
        if mqtt.buttonFeedback[deviceID]?.contains(key) == true { return true }
        return mqtt.isButtonActive(key, for: deviceID)
    }

    var body: some View {
        Group {
            if let shown {
                Label(text(shown), systemImage: icon(shown))
                    .font(.subheadline.bold())
                    .foregroundStyle(color(shown))
                    .frame(maxWidth: .infinity)
                    .padding(10)
                    .background(color(shown).opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                    .transition(.opacity)
            }
        }
        .onChange(of: mqtt.lastCommandAt, initial: false) { _, _ in
            switch mqtt.lastCommand {
            case .lock: key = "lock"
            case .unlock: key = "unlock"
            case .start: key = "start"
            case .horn: key = "alarm"
            default: return
            }
            let mine = UUID()
            token = mine
            withAnimation { shown = .sending }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(8))
                guard token == mine else { return }
                if shown == .sending { withAnimation { shown = .unknown } }
                try? await Task.sleep(for: .seconds(5))
                guard token == mine else { return }
                withAnimation { shown = nil }
                key = ""
            }
        }
        .onChange(of: confirmed) { _, done in
            guard done, shown != nil else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            let mine = UUID()
            token = mine
            withAnimation { shown = .arrived }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(4))
                guard token == mine else { return }
                withAnimation { shown = nil }
                key = ""
            }
        }
    }

    private func text(_ p: Phase) -> String {
        switch p {
        case .sending: return JL("دنرسل الأمر…", "Sending…")
        case .arrived: return JL("وصل الأمر ✓", "The car got it ✓")
        case .unknown: return JL("ما وصل تأكيد من السيارة", "No confirmation from the car")
        }
    }
    private func icon(_ p: Phase) -> String {
        switch p {
        case .sending: return "paperplane.fill"
        case .arrived: return "checkmark.circle.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }
    private func color(_ p: Phase) -> Color {
        switch p {
        case .sending: return JourneyTheme.accent
        case .arrived: return .green
        case .unknown: return .orange
        }
    }
}

/// Says so when what is on screen is not from now.
struct StaleDataBanner: View {
    @EnvironmentObject private var mqtt: MQTTService
    let deviceID: String
    let online: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let text = message(context.date) {
                Label(text, systemImage: "clock.badge.exclamationmark.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private func message(_ now: Date) -> String? {
        guard !deviceID.isEmpty else { return nil }
        guard let at = mqtt.lastStateAt[deviceID] else {
            return online ? nil : JL("ما وصلت معلومات من فتحت التطبيق", "Nothing received since the app opened")
        }
        let minutes = Int(now.timeIntervalSince(at) / 60)
        if online && minutes < 10 { return nil }
        if minutes < 1 { return JL("القطعة غير متصلة هسه", "The board is offline") }
        if minutes < 60 { return JL("المعلومات قديمة: آخر تحديث قبل \(minutes) دقيقة", "Old readings: updated \(minutes) min ago") }
        return JL("المعلومات قديمة: آخر تحديث قبل \(minutes / 60) ساعة", "Old readings: updated \(minutes / 60) h ago")
    }
}

/// Walking directions to where the car was last seen. The position is kept on
/// the phone, so it is still there in a car park with no GPS.
struct FindCarCard: View {
    let deviceID: String
    let state: VehicleState
    @AppStorage private var saved: String

    init(deviceID: String, state: VehicleState) {
        self.deviceID = deviceID
        self.state = state
        _saved = AppStorage(wrappedValue: "", "journey.lastspot.\(deviceID)")
    }

    private var live: String {
        guard state.gpsValid, state.latitude != 0 || state.longitude != 0 else { return "" }
        return "\(state.latitude),\(state.longitude),\(Int(Date().timeIntervalSince1970))"
    }
    private var spot: (coordinate: CLLocationCoordinate2D, at: Date)? {
        let p = saved.split(separator: ",").compactMap { Double($0) }
        guard p.count == 3 else { return nil }
        return (CLLocationCoordinate2D(latitude: p[0], longitude: p[1]), Date(timeIntervalSince1970: p[2]))
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: "figure.walk")
                    .font(.title3.bold())
                    .foregroundStyle(JourneyTheme.accent)
                    .frame(width: 42, height: 42)
                    .background(JourneyTheme.accent.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(JL("وديني للسيارة", "Take me to the car")).font(.headline)
                    Group {
                        if let spot {
                            Text(JL("آخر موقع ", "Last seen ") + spot.at.formatted(.relative(presentation: .named)))
                        } else {
                            Text(JL("بعد ما وصل موقع من السيارة", "No position from the car yet"))
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.triangle.turn.up.right.diamond.fill").foregroundStyle(JourneyTheme.accent)
            }
            .padding(14)
            .background(JourneyTheme.card, in: RoundedRectangle(cornerRadius: 18))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(spot == nil)
        .onChange(of: live, initial: true) { _, now in
            if !now.isEmpty { saved = now }
        }
    }

    private func open() {
        guard let spot else { return }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: spot.coordinate))
        item.name = JL("سيارتي", "My car")
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking])
    }
}

/// The parts of the home page, in the order the owner likes.
enum HomeSection: String, CaseIterable, Identifiable {
    case shortcuts, main, findCar, readings, keyless, health, owners

    static let orderKey = "journey.home.order"
    static let hiddenKey = "journey.home.hidden"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .shortcuts: return JL("الأزرار العلوية (الفحص، البورد…)", "Top shortcuts")
        case .main: return JL("السيارة والأوامر", "Car and commands")
        case .findCar: return JL("وديني للسيارة", "Take me to the car")
        case .readings: return JL("بيانات السيارة (الثيم الأصلي)", "Car readings (classic theme)")
        case .keyless: return JL("الدخول الذكي", "Smart entry")
        case .health: return JL("صحة النظام", "System health")
        case .owners: return JL("المالكين والأجهزة", "Owners and devices")
        }
    }

    /// The saved order, with any part it does not name added at the end.
    static func ordered(_ saved: String) -> [HomeSection] {
        var list = saved.split(separator: ",").compactMap { HomeSection(rawValue: String($0)) }
        for s in allCases where !list.contains(s) { list.append(s) }
        return list
    }

    static func hidden(_ saved: String) -> Set<HomeSection> {
        // The commands can be moved, never hidden.
        Set(saved.split(separator: ",").compactMap { HomeSection(rawValue: String($0)) }).subtracting([.main])
    }
}

struct HomeLayoutView: View {
    @AppStorage(HomeSection.orderKey) private var order = ""
    @AppStorage(HomeSection.hiddenKey) private var hidden = ""

    var body: some View {
        List { Group {
            Section {
                ForEach(HomeSection.ordered(order)) { section in
                    Toggle(section.title, isOn: Binding(
                        get: { !HomeSection.hidden(hidden).contains(section) },
                        set: { on in
                            var set = HomeSection.hidden(hidden)
                            if on { set.remove(section) } else { set.insert(section) }
                            hidden = set.map(\.rawValue).joined(separator: ",")
                        }))
                    .disabled(section == .main)
                }
                .onMove { from, to in
                    var list = HomeSection.ordered(order)
                    list.move(fromOffsets: from, toOffset: to)
                    order = list.map(\.rawValue).joined(separator: ",")
                }
            } footer: {
                Text(JL("اسحب من المقبض حتى ترتب، وطفّي اللي ما تريده.", "Drag the handles to reorder; switch off what you do not want."))
            }
            Button(JL("رجّع الترتيب الأصلي", "Restore the original order")) { order = ""; hidden = "" }
        }
.listRowBackground(JourneyRowBackground())
}
        .environment(\.editMode, .constant(.active))
        .journeyThemedList()
        .navigationTitle(JL("ترتيب الرئيسية", "Arrange home"))
    }
}
