import SwiftUI
import CoreLocation

/// 2.4.278: search for a place, keep favourites, and pick where to go.
struct PlaceSearchView: View {
    @Environment(\.dismiss) private var dismiss
    let near: CLLocationCoordinate2D?
    let pick: (MapPlace) -> Void

    @AppStorage(PlaceService.keyName) private var typedKey = ""
    @State private var text = ""
    @State private var results: [MapPlace] = []
    @State private var saved = PlaceService.saved
    @State private var status = ""

    var body: some View {
        NavigationStack {
            List {
                if OfflineMaps.shared.online && (PlaceService.key.isEmpty || !status.isEmpty) {
                    Section(JL("مفتاح البحث (Geoapify)", "Search key (Geoapify)")) {
                        SecureField(JL("الصق المفتاح هنا", "Paste the key here"), text: $typedKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text(JL("مفتاح مجاني من geoapify.com، يلزم للبحث ورسم الطريق.", "A free key from geoapify.com, needed for search and routes."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !status.isEmpty { Text(status).font(.footnote).foregroundStyle(.orange) }
                if text.isEmpty {
                    NavigationLink { OfflineMapsView() } label: {
                        Label(JL("خرائط بدون نت", "Offline maps"), systemImage: "arrow.down.circle")
                    }
                    Section(JL("الأماكن المحفوظة", "Saved places")) {
                        if saved.isEmpty {
                            Text(JL("ابحث عن مكان واضغط النجمة حتى ينحفظ.", "Search for a place and tap the star to keep it."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(saved) { row($0) }
                            .onDelete { saved.remove(atOffsets: $0); PlaceService.saved = saved }
                    }
                } else {
                    Section(JL("النتائج", "Results")) { ForEach(results) { row($0) } }
                }
            }
            .navigationTitle(JL("وين تريد تروح؟", "Where to?"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: JL("اسم المكان أو الشارع", "Place or street name"))
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(JL("إغلاق", "Close")) { dismiss() } } }
            // A short pause after typing, so each letter is not a request.
            .task(id: text) {
                let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard wanted.count >= 3 else { results = []; status = ""; return }
                // The extra places are in the app and answer at once.
                let local = ExtraPlaces.search(wanted, near: near) + OfflineMaps.shared.search(wanted, near: near)
                results = PlaceService.nearestFirst(local, near: near)
                guard OfflineMaps.shared.online, !PlaceService.key.isEmpty else {
                    status = !OfflineMaps.shared.online && local.isEmpty ? OfflineMaps.shared.nothingFound : ""
                    return
                }
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                let found = await PlaceService.search(wanted, near: near)
                guard !Task.isCancelled else { return }
                results = PlaceService.nearestFirst((found ?? []) + local, near: near)
                status = found == nil ? JL("ما كدر يوصل للخدمة، تأكد من النت والمفتاح.", "The service did not answer; check the network and the key.")
                    : (results.isEmpty ? JL("ماكو نتائج", "No results") : "")
            }
        }
    }

    private func row(_ place: MapPlace) -> some View {
        HStack {
            Button {
                pick(place)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).foregroundStyle(.primary)
                    Text(place.detail).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            Button {
                if let i = saved.firstIndex(where: { $0.id == place.id }) { saved.remove(at: i) } else { saved.append(place) }
                PlaceService.saved = saved
            } label: {
                Image(systemName: saved.contains { $0.id == place.id } ? "star.fill" : "star").foregroundStyle(.yellow)
            }
            .buttonStyle(.borderless)
        }
    }
}
