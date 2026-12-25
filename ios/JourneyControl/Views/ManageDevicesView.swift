import SwiftUI
import PhotosUI

struct ManageDevicesView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var devices: DeviceStore
    @EnvironmentObject private var proximity: ProximityMonitor
    @State private var showingAdd = false
    @State private var editing: DeviceProfile?
    @State private var discoveryError: String?

    var body: some View {
        NavigationStack {
            List {
                Section(JL("إضافة من البلوتوث", "Add via Bluetooth")) {
                    if proximity.discoveredDevices.isEmpty {
                        HStack {
                            ProgressView().opacity(proximity.isScanning ? 1 : 0)
                            Text(proximity.isScanning ? JL("جاري البحث عن البوردات…", "Searching for boards…") : JL("اضغط بحث للعثور على البوردات", "Tap Search to find boards"))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(proximity.discoveredDevices) { found in
                            Button {
                                addDiscovered(found)
                            } label: {
                                HStack {
                                    Image(systemName: "dot.radiowaves.left.and.right")
                                    VStack(alignment: .leading) {
                                        Text(found.deviceID).foregroundStyle(.primary)
                                        Text("\(found.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if devices.devices.contains(where: { $0.deviceID == found.deviceID }) {
                                        Text(JL("مضاف", "Added")).font(.caption).foregroundStyle(.green)
                                    } else {
                                        Image(systemName: "plus.circle")
                                    }
                                }
                            }
                        }
                    }

                    Button {
                        proximity.start()
                    } label: {
                        Label(JL("بحث بالبلوتوث", "Search Bluetooth"), systemImage: "arrow.clockwise")
                    }

                    if let discoveryError {
                        Text(discoveryError).font(.footnote).foregroundStyle(.red)
                    }
                }

                Section(JL("الأجهزة المحفوظة", "Saved devices")) {
                    ForEach(devices.devices) { device in
                        Button {
                            devices.selectedID = device.id
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(device.name).foregroundStyle(.primary)
                                    Text([[device.make, device.model].filter { !$0.isEmpty }.joined(separator: " "), device.deviceID]
                                            .filter { !$0.isEmpty }.joined(separator: " • "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if device.id == devices.selectedID {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.blue)
                                }
                                Button { editing = device } label: { Image(systemName: "pencil.circle") }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                    .onDelete(perform: devices.delete)
                }
            }
            .navigationTitle(JL("السيارات", "Cars"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(JL("تم", "Done")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { showingAdd = true } label: { Image(systemName: "plus") }
                }
            }
            .sheet(isPresented: $showingAdd) {
                AddDeviceView()
                    .environmentObject(devices)
            }
            .sheet(item: $editing) { car in
                EditCarView(car: car).environmentObject(devices)
            }
            .onAppear { proximity.start() }
            .onDisappear { proximity.stop() }
        }
    }

    private func addDiscovered(_ found: ProximityMonitor.DiscoveredDevice) {
        if let existing = devices.devices.first(where: { $0.deviceID == found.deviceID }) {
            devices.selectedID = existing.id
            dismiss()
            return
        }

        if let error = devices.add(name: found.deviceID, deviceID: found.deviceID) {
            discoveryError = error
        } else {
            dismiss()
        }
    }
}

private struct AddDeviceView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var devices: DeviceStore
    @State private var name = ""
    @State private var deviceID = ""
    @State private var plate = ""
    @State private var make = ""
    @State private var model = ""
    @State private var color = "white"
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(JL("معلومات الجهاز", "Device details")) {
                    TextField(JL("مثال: جورني أبو سيف", "Example: Abu Saif's Journey"), text: $name)
                    TextField(JL("مثال: journey-02", "Example: journey-02"), text: $deviceID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Section(JL("السيارة", "Car")) {
                    TextField(JL("الشركة، مثال: Toyota", "Make, e.g. Toyota"), text: $make).autocorrectionDisabled()
                    TextField(JL("الموديل، مثال: Camry", "Model, e.g. Camry"), text: $model).autocorrectionDisabled()
                    TextField(JL("رقم السيارة (اختياري)", "Plate number (optional)"), text: $plate).autocorrectionDisabled()
                }
                Section(JL("لون السيارة", "Car colour")) {
                    CarPaintPicker(selection: $color)
                }
                Section {
                    Text(JL("معرّف الجهاز لازم يطابق DEVICE_ID المكتوب داخل config.h لذلك البورد.", "The device ID must match DEVICE_ID in that board's config.h."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let errorText {
                    Section { Text(JLStored(errorText)).foregroundStyle(.red) }
                }
            }
            .navigationTitle(JL("إضافة جهاز", "Add device"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(JL("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(JL("إضافة", "Add")) {
                        if let error = devices.add(name: name, deviceID: deviceID, plate: plate, make: make, model: model, color: color) {
                            errorText = error
                        } else {
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

/// 2.4.151: change a car's name, plate and model.
private struct EditCarView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var devices: DeviceStore
    @State var car: DeviceProfile
    @State private var pick: PhotosPickerItem?
    @State private var photo: UIImage?
    @State private var working = false
    @State private var photoError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section(JL("السيارة", "Car")) {
                    TextField(JL("الاسم", "Name"), text: $car.name)
                    TextField(JL("الشركة", "Make"), text: $car.make).autocorrectionDisabled()
                    TextField(JL("الموديل", "Model"), text: $car.model).autocorrectionDisabled()
                    TextField(JL("رقم السيارة (اختياري)", "Plate number (optional)"), text: $car.plate).autocorrectionDisabled()
                }
                Section(JL("لون السيارة", "Car colour")) {
                    CarPaintPicker(selection: $car.color)
                    if car.hasJourneyPhoto {
                        Toggle(JL("اعرض المجسم بدل صورة الجورني", "Show the drawn car instead of the Journey photo"), isOn: $car.drawn)
                    }
                }
                Section {
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFit().frame(maxHeight: 160).frame(maxWidth: .infinity)
                    }
                    if working {
                        HStack { ProgressView(); Text(JL("دا أشيل الخلفية…", "Removing the background…")).foregroundStyle(.secondary) }
                    }
                    PhotosPicker(selection: $pick, matching: .images) {
                        Label(photo == nil ? JL("اختار صورة السيارة", "Choose a car photo") : JL("بدّل الصورة", "Change photo"), systemImage: "photo")
                    }
                    .disabled(working)
                    if photo != nil {
                        Button(role: .destructive) {
                            CarPhotoStore.remove(car.deviceID); photo = nil
                        } label: { Label(JL("شيل الصورة", "Remove photo"), systemImage: "trash") }
                    }
                    if let photoError { Text(photoError).font(.footnote).foregroundStyle(.red) }
                } header: {
                    Text(JL("صورة السيارة", "Car photo"))
                } footer: {
                    Text(JL("صوّر السيارة من الأمام أو الجنب. التطبيق يشيل الخلفية وحده، وتطلع الصورة بالصفحة الرئيسية.",
                            "Take the photo from the front or side. The app removes the background and shows it on the home screen."))
                }
                Section {
                    LabeledContent(JL("معرّف الجهاز", "Device ID"), value: car.deviceID)
                } footer: {
                    Text(JL("إذا ما اخترت صورة: الدودج جورني تطلع بصورتها، وباقي السيارات بالمجسم باللون اللي تختاره.",
                            "Without a photo, a Dodge Journey shows its own picture and other cars the drawn car in your colour."))
                }
            }
            .navigationTitle(car.name)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { photo = CarPhotoStore.image(car.deviceID) }
            .onChange(of: pick) { _, item in
                guard let item else { return }
                working = true; photoError = nil
                Task {
                    defer { working = false; pick = nil }
                    guard let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) else {
                        photoError = JL("ما انفتحت الصورة.", "Could not open the photo."); return
                    }
                    if let cut = await CarPhotoStore.removeBackground(img) {
                        CarPhotoStore.save(cut, for: car.deviceID); photo = cut
                    } else {
                        photoError = JL("ما لكيت السيارة بالصورة. جرّب صورة أوضح والسيارة كاملة بيها.", "No car found in the photo. Try a clearer photo with the whole car.")
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(JL("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(JL("حفظ", "Save")) {
                        car.name = car.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        car.plate = car.plate.trimmingCharacters(in: .whitespacesAndNewlines)
                        devices.update(car)
                        dismiss()
                    }
                    .disabled(car.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
