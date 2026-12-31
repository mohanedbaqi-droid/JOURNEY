import Foundation
import SwiftUI
import UserNotifications

/// 2.4.160: every notification the app posts is also kept here, so the user
/// can read the ones that came earlier (tap "SAYARTI IQ" at the top of the
/// home page). Kept on the phone, newest first, at most 200.
struct LoggedNotification: Codable, Identifiable, Hashable {
    var id: String
    var date: Date
    var title: String
    var subtitle: String
    var body: String
    var thread: String
    // 2.4.167: which refuel this is about, so it can be answered inside the app.
    var refuelCar: String? = nil
    var refuelTS: Double? = nil
}

/// 2.4.167: the petrol choice shown inside the app (tapping the notification or
/// its line in the list), not only as press-and-hold buttons.
struct RefuelRequest: Identifiable {
    let car: String
    let ts: TimeInterval
    var id: String { "\(car).\(ts)" }
}

final class RefuelPrompt: ObservableObject {
    static let shared = RefuelPrompt()
    @Published var request: RefuelRequest?

    @MainActor static func apply(_ kind: String, _ r: RefuelRequest) {
        let care = CarCareStore.shared
        switch kind {
        case "journey.refuel.regular": care.setFuelPrice(r.car, ts: r.ts, price: care.pricePerLiter)
        case "journey.refuel.premium": care.setFuelPrice(r.car, ts: r.ts, price: CarCareStore.premiumPrice)
        case "journey.refuel.none": care.deleteFuel(r.car, ts: r.ts)
        default: return
        }
        care.saveNow()
    }
}

extension View {
    func refuelChoice(_ request: Binding<RefuelRequest?>) -> some View {
        alert(JL("شنو نوع البانزين؟", "Which petrol?"),
              isPresented: Binding(get: { request.wrappedValue != nil }, set: { if !$0 { request.wrappedValue = nil } }),
              presenting: request.wrappedValue) { r in
            Button(JL("عادي", "Regular")) { Task { @MainActor in RefuelPrompt.apply("journey.refuel.regular", r) } }
            Button(JL("محسن", "Premium")) { Task { @MainActor in RefuelPrompt.apply("journey.refuel.premium", r) } }
            Button(JL("ما فولت", "I did not refuel"), role: .destructive) { Task { @MainActor in RefuelPrompt.apply("journey.refuel.none", r) } }
            Button(JL("إلغاء", "Cancel"), role: .cancel) {}
        }
    }
}

final class NotificationLog: ObservableObject {
    static let shared = NotificationLog()
    private let key = "journey.notificationLog"
    private let seenKey = "journey.notificationLog.seenAt"
    private let maxItems = 200

    @Published private(set) var items: [LoggedNotification] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([LoggedNotification].self, from: data) {
            items = list
        }
    }

    /// Items newer than the last time the list was opened.
    var unreadCount: Int {
        let seen = UserDefaults.standard.double(forKey: seenKey)
        return items.filter { $0.date.timeIntervalSince1970 > seen }.count
    }

    func markSeen() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: seenKey)
        DispatchQueue.main.async { self.objectWillChange.send() }
    }

    func record(_ request: UNNotificationRequest) {
        let c = request.content
        let entry = LoggedNotification(id: UUID().uuidString, date: Date(), title: c.title, subtitle: c.subtitle,
                                       body: c.body, thread: c.threadIdentifier,
                                       refuelCar: c.userInfo["journey.refuel.car"] as? String,
                                       refuelTS: c.userInfo["journey.refuel.ts"] as? Double)
        DispatchQueue.main.async {
            self.items.insert(entry, at: 0)
            if self.items.count > self.maxItems { self.items.removeLast(self.items.count - self.maxItems) }
            self.save()
        }
    }

    func remove(_ item: LoggedNotification) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        items = []
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: key) }
    }
}

extension UNUserNotificationCenter {
    /// Same as `add(_:)`, and also writes the notification to the in-app list.
    func addLogged(_ request: UNNotificationRequest) {
        let tagged = CarTag.stamp(request)
        NotificationLog.shared.record(tagged)
        add(tagged)
    }
}

/// 2.4.268: the sections of the notification list. A line is sorted by its
/// words, so the ones saved before this version are sorted too.
enum NotificationSection: String, CaseIterable, Identifiable {
    case all, security, fuel, care, car
    var id: String { rawValue }

    var name: String {
        switch self {
        case .all: return JL("الكل", "All")
        case .security: return JL("الأمان", "Security")
        case .fuel: return JL("البانزين", "Fuel")
        case .care: return JL("الصيانة", "Service")
        case .car: return JL("السيارة", "Car")
        }
    }

    static func of(_ item: LoggedNotification) -> NotificationSection {
        let title = item.title.lowercased()
        let text = title + " " + item.body.lowercased()
        func has(_ s: String, _ words: [String]) -> Bool { words.contains { s.contains($0) } }
        if title.contains("🚨") || title.contains("🅿️") { return .security }
        if has(title, ["⛽", "بانزين", "تعبئة", "fuel", "refuel", "trip cost", "كلفة المشوار"]) { return .fuel }
        let care = ["صيانة", "📄", "تقرير شهر", "بطارية", "البطارية", "خطأ", "أعطال", "maintenance", "service", "monthly report", "battery", "check engine", "fault", "weak engine start"]
        if has(title, care) { return .care }
        if has(text, ["سرقة", "تحركت", "الباب", "بيبان", "الصندوق", "مقفول", "قفل", "انفتح", "مفتاح", "theft", "door", "trunk", "lock", "moved", "key"]) { return .security }
        if has(text, ["بانزين", "fuel"]) { return .fuel }
        if has(text, care) { return .care }
        return .car
    }
}

struct NotificationCenterView: View {
    @ObservedObject private var log = NotificationLog.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false
    @State private var refuel: RefuelRequest?
    @State private var section: NotificationSection = .all

    private var shown: [LoggedNotification] {
        section == .all ? log.items : log.items.filter { NotificationSection.of($0) == section }
    }

    private var sectionBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(NotificationSection.allCases) { s in
                    let count = s == .all ? log.items.count : log.items.filter { NotificationSection.of($0) == s }.count
                    Button { section = s } label: {
                        Text("\(s.name) \(count)")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(section == s ? Color.accentColor : Color.secondary.opacity(0.18), in: Capsule())
                            .foregroundStyle(section == s ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal).padding(.vertical, 8)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if log.items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "bell.slash").font(.system(size: 40)).foregroundStyle(.secondary)
                        Text(JL("ما اجت أي إشعارات بعد.", "No notifications yet.")).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 0) {
                    sectionBar
                    if shown.isEmpty {
                        Text(JL("ماكو إشعارات بهذا القسم.", "Nothing in this section."))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                    List {
                        ForEach(shown) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(alignment: .firstTextBaseline) {
                                    Image(systemName: icon(item.thread)).foregroundStyle(tint(item.thread))
                                    Text(item.title).font(.subheadline.bold())
                                    Spacer()
                                    Text(relative(item.date)).font(.caption2).foregroundStyle(.secondary)
                                }
                                if !item.subtitle.isEmpty {
                                    Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                                Text(item.body).font(.footnote)
                                Text(absolute(item.date)).font(.caption2).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 3)
                            .contentShape(Rectangle())
                            .onTapGesture { refuel = refuelRequest(item) }
                            .swipeActions {
                                Button(role: .destructive) { log.remove(item) } label: { Label(JL("حذف", "Delete"), systemImage: "trash") }
                            }
                        }
                    }
                    }
                    }
                }
            }
            .navigationTitle(JL("مركز الإشعارات", "Notifications"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(JL("إغلاق", "Close")) { dismiss() } }
                if !shown.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button(section == .all ? JL("مسح الكل", "Clear all") : JL("مسح القسم", "Clear section"), role: .destructive) { confirmClear = true }
                    }
                }
            }
            .confirmationDialog(section == .all ? JL("مسح كل الإشعارات؟", "Clear all notifications?") : JL("مسح إشعارات هذا القسم؟", "Clear this section?"), isPresented: $confirmClear, titleVisibility: .visible) {
                Button(JL("مسح", "Clear"), role: .destructive) {
                    if section == .all { log.clear() } else { shown.forEach { log.remove($0) } }
                }
            }
        }
        .onAppear { log.markSeen() }
        .refuelChoice($refuel)
    }

    @MainActor private func refuelRequest(_ item: LoggedNotification) -> RefuelRequest? {
        if let car = item.refuelCar, let ts = item.refuelTS { return RefuelRequest(car: car, ts: ts) }
        // Lines saved before 2.4.167 carry no id: take the fill logged at that time.
        guard item.title == "تعبئة بانزين" || item.title == "Refuel" else { return nil }
        let car = CarKey.selectedID
        return CarCareStore.shared.refuelTS(car, near: item.date).map { RefuelRequest(car: car, ts: $0) }
    }

    private func icon(_ thread: String) -> String {
        switch thread {
        case "journey.care": return "wrench.and.screwdriver.fill"
        case "journey.keyless": return "key.fill"
        default: return "car.fill"
        }
    }
    private func tint(_ thread: String) -> Color {
        switch thread {
        case "journey.care": return .orange
        case "journey.keyless": return .green
        default: return .cyan
        }
    }
    private func relative(_ d: Date) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: d, relativeTo: Date())
    }
    private func absolute(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f.string(from: d)
    }
}

/// 2.4.257: with more than one car saved, every alert says which car it is
/// about, by name and by its ID.
enum CarTag {
    static func stamp(_ request: UNNotificationRequest) -> UNNotificationRequest {
        let cars = CarProfiles.all
        guard cars.count > 1, let content = request.content.mutableCopy() as? UNMutableNotificationContent else { return request }
        let told = content.userInfo["journey.car"] as? String ?? content.userInfo["journey.refuel.car"] as? String
        // Otherwise the car is named in the alert's identifier or its title.
        let car = cars.first { $0.deviceID == told }
            ?? cars.first { !$0.deviceID.isEmpty && request.identifier.contains($0.deviceID) }
            ?? cars.first { !$0.name.isEmpty && (content.title == $0.name || content.title == "🚨 " + $0.name) }
        guard let car else { return request }
        let name = CarProfiles.name(car.deviceID)
        content.subtitle = content.title.contains(name) ? car.deviceID : name + " · " + car.deviceID
        return UNNotificationRequest(identifier: request.identifier, content: content, trigger: request.trigger)
    }
}
