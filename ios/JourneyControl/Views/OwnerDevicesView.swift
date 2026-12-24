import SwiftUI

/// What one registered phone may do. Mirrors the bits in the car's firmware.
struct OwnerRights: OptionSet, Hashable {
    let rawValue: Int
    static let locks = OwnerRights(rawValue: 1)
    static let start = OwnerRights(rawValue: 2)
    static let keyless = OwnerRights(rawValue: 4)
    static let horn = OwnerRights(rawValue: 8)
    static let maps = OwnerRights(rawValue: 16)
    static let all = OwnerRights(rawValue: 31)
}

/// One phone in the car's list: the first 8 characters of its id and its rights.
struct OwnerEntry: Identifiable, Hashable {
    let id: String
    let rights: OwnerRights

    /// The car sends "XXXXXXXXpp" per phone, the administrator first.
    static func parse(_ text: String) -> [OwnerEntry] {
        let chars = Array(text)
        guard chars.count % 10 == 0 else { return [] }
        return stride(from: 0, to: chars.count, by: 10).compactMap { i in
            guard let value = Int(String(chars[(i + 8)..<(i + 10)]), radix: 16) else { return nil }
            return OwnerEntry(id: String(chars[i..<(i + 8)]), rights: OwnerRights(rawValue: value))
        }
    }

    /// Maps are hidden only when the car lists this phone without that right.
    static func mapsAllowed(_ ownerList: String) -> Bool {
        let mine = String(AppConfig.phoneID.prefix(8))
        guard let me = parse(ownerList).first(where: { $0.id == mine }) else { return true }
        return me.rights.contains(.maps)
    }
}

struct MapsBlockedView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "location.slash.fill").font(.largeTitle).foregroundStyle(.secondary)
            Text(JL("المدير أوقف الخرائط لهذا الجهاز", "The administrator turned maps off for this device"))
                .font(.headline)
                .multilineTextAlignment(.center)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The registered phones, one card each. Only the administrator sees it.
struct OwnerDeviceList: View {
    let entries: [OwnerEntry]
    let send: (BenchAction, String) -> Void

    @State private var names: [String: String] = [:]
    @State private var renaming: OwnerEntry?
    @State private var newName = ""
    @State private var removing: OwnerEntry?
    @State private var promoting: OwnerEntry?

    private var mine: String { String(AppConfig.phoneID.prefix(8)) }
    private func key(_ id: String) -> String { "journey.owner.name.\(id)" }
    private func name(_ entry: OwnerEntry) -> String {
        if entry.id == mine { return JL("هذا الآيفون", "This iPhone") }
        return names[entry.id] ?? UserDefaults.standard.string(forKey: key(entry.id))
            ?? JL("جهاز \(entry.id.prefix(4))", "Device \(entry.id.prefix(4))")
    }

    var body: some View {
        VStack(spacing: 10) {
            ForEach(entries) { entry in
                card(entry, isAdmin: entry.id == entries.first?.id)
            }
        }
        .alert(JL("اسم الجهاز", "Device name"), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { entry in
            TextField(JL("الاسم", "Name"), text: $newName)
            Button(JL("حفظ", "Save")) {
                UserDefaults.standard.set(newName, forKey: key(entry.id))
                names[entry.id] = newName
            }
            Button(JL("إلغاء", "Cancel"), role: .cancel) {}
        }
        .alert(JL("حذف الجهاز؟", "Remove device?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { entry in
            Button(JL("حذف", "Remove"), role: .destructive) { send(.ownerRemove, entry.id) }
            Button(JL("إلغاء", "Cancel"), role: .cancel) {}
        } message: { entry in
            Text(name(entry))
        }
        .alert(JL("نقل المدير؟", "Transfer administrator?"), isPresented: Binding(get: { promoting != nil }, set: { if !$0 { promoting = nil } }), presenting: promoting) { entry in
            Button(JL("نقل", "Transfer"), role: .destructive) { send(.ownerTransfer, entry.id) }
            Button(JL("إلغاء", "Cancel"), role: .cancel) {}
        } message: { entry in
            Text(JL("«\(name(entry))» يصير المدير، وهذا الآيفون يبقى مالكاً عادياً.", "\"\(name(entry))\" becomes the administrator. This iPhone stays an ordinary owner."))
        }
    }

    private func card(_ entry: OwnerEntry, isAdmin: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(name(entry), systemImage: "iphone").font(.subheadline.bold())
                if entry.id != mine {
                    Button {
                        newName = name(entry)
                        renaming = entry
                    } label: { Image(systemName: "pencil") }
                    .buttonStyle(.borderless)
                }
                Spacer()
                Text(isAdmin ? JL("المدير", "Admin") : JL("مالك", "Owner"))
                    .font(.caption.bold())
                    .foregroundStyle(isAdmin ? Color.green : JourneyTheme.accent)
            }
            Text(JL("معرّف \(entry.id)", "ID \(entry.id)"))
                .font(.caption2.monospaced()).foregroundStyle(.secondary)
            if isAdmin {
                Text(JL("كل الصلاحيات", "All permissions")).font(.caption).foregroundStyle(.secondary)
            } else {
                right(entry, .locks, JL("فتح وقفل الأبواب", "Lock and unlock"))
                right(entry, .start, JL("تشغيل السيارة", "Start the car"))
                right(entry, .keyless, JL("الدخول بدون مفتاح (كيلس)", "Keyless entry"))
                right(entry, .horn, JL("الإنذار", "Alarm"))
                right(entry, .maps, JL("الخرائط وموقع السيارة", "Maps and car location"))
                HStack {
                    Button(JL("اجعله المدير", "Make administrator")) { promoting = entry }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button(JL("حذف الجهاز", "Remove"), role: .destructive) { removing = entry }
                        .buttonStyle(.bordered)
                }
                .font(.caption)
            }
        }
        .padding(12)
        .background(JourneyTheme.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
    }

    private func right(_ entry: OwnerEntry, _ right: OwnerRights, _ title: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { entry.rights.contains(right) },
            set: { on in
                var rights = entry.rights
                if on { rights.insert(right) } else { rights.remove(right) }
                send(.ownerPerm, entry.id + String(format: "%02X", rights.rawValue))
            }
        ))
        .font(.subheadline)
    }
}
