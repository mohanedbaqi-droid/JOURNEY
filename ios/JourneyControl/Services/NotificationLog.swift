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
                                       body: c.body, thread: c.threadIdentifier)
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
        NotificationLog.shared.record(request)
        add(request)
    }
}

struct NotificationCenterView: View {
    @ObservedObject private var log = NotificationLog.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false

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
                    List {
                        ForEach(log.items) { item in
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
                            .swipeActions {
                                Button(role: .destructive) { log.remove(item) } label: { Label(JL("حذف", "Delete"), systemImage: "trash") }
                            }
                        }
                    }
                }
            }
            .navigationTitle(JL("مركز الإشعارات", "Notifications"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(JL("إغلاق", "Close")) { dismiss() } }
                if !log.items.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button(JL("مسح الكل", "Clear all"), role: .destructive) { confirmClear = true }
                    }
                }
            }
            .confirmationDialog(JL("مسح كل الإشعارات؟", "Clear all notifications?"), isPresented: $confirmClear, titleVisibility: .visible) {
                Button(JL("مسح الكل", "Clear all"), role: .destructive) { log.clear() }
            }
        }
        .onAppear { log.markSeen() }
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
