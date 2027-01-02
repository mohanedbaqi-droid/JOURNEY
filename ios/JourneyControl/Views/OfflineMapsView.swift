import SwiftUI

/// 2.4.288: choose the governorates to keep on the phone, or all of Iraq.
struct OfflineMapsView: View {
    @ObservedObject private var store = OfflineMaps.shared

    private func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    var body: some View {
        List {
            Section {
                Text(JL("نزّل محافظتك أو العراق كله، وتشتغل الخريطة والبحث والتوجيه بدون نت. خلي التطبيق مفتوح أثناء التحميل. موقع السيارة والأوامر يبقى يحتاج نت.",
                        "Download a governorate or all of Iraq; the map, search and routes then work without the internet. Keep the app open while downloading. The car's position and commands still need the internet."))
                    .font(.caption).foregroundStyle(.secondary)
                if !store.error.isEmpty { Text(store.error).font(.footnote).foregroundStyle(.orange) }
            }
            Section {
                if store.regions.isEmpty && store.error.isEmpty { ProgressView() }
                ForEach(store.regions) { region in row(region) }
            }
        }
        .navigationTitle(JL("خرائط بدون نت", "Offline maps"))
        .task { await store.refresh() }
    }

    private func row(_ region: OfflineMaps.Region) -> some View {
        let have = store.installed.contains { $0.code == region.code }
        // All of Iraq holds every governorate already.
        let inside = !have && region.code != "IQ" && store.installed.contains { $0.code == "IQ" }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(region.title).font(region.code == "IQ" ? .headline : .body)
                    Text(inside ? JL("محمّلة ضمن العراق كله", "Downloaded with all of Iraq")
                         : size(region.bytes) + (have ? " • " + JL("محمّلة", "downloaded") : ""))
                        .font(.caption).foregroundStyle(have || inside ? .green : .secondary)
                }
                Spacer()
                if store.busy == region.code {
                    Button(JL("إلغاء", "Cancel")) { store.cancel() }.buttonStyle(.borderless)
                } else if have {
                    Button(JL("حذف", "Delete"), role: .destructive) { store.delete(region.code) }.buttonStyle(.borderless)
                } else if inside {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button(JL("تحميل", "Download")) { store.start(region) }.buttonStyle(.borderless).disabled(store.busy != nil)
                }
            }
            if store.busy == region.code { ProgressView(value: min(1, store.progress)) }
        }
    }
}
