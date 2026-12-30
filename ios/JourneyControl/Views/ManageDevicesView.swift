import SwiftUI
import PhotosUI

struct ManageDevicesView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var devices: DeviceStore
    @EnvironmentObject private var proximity: ProximityMonitor
    @State private var showingAdd = false
    @State private var linking: DeviceProfile?
    @State private var editing: DeviceProfile?

    var body: some View {
        NavigationStack {
            List { Group {
                Section {
                    ForEach(devices.devices) { device in
                        Button {
                            devices.selectedID = device.id
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(device.name).foregroundStyle(.primary)
                                    Text([device.make, device.model, device.year > 0 ? String(device.year) : ""]
                                            .filter { !$0.isEmpty }.joined(separator: " "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !device.isLinked {
                                    Button(JL("ربط الجهاز", "Link the device")) { linking = device }
                                        .font(.caption.bold())
                                        .buttonStyle(.borderless)
                                }
                                if device.id == devices.selectedID {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(JourneyTheme.icon(.blue))
                                }
                                Button { editing = device } label: { Image(systemName: "pencil.circle") }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                    .onDelete(perform: devices.delete)
                } header: {
                    Text(JL("سياراتي", "My cars"))
                } footer: {
                    Text(JL("ضيف السيارة أولاً وبعدين اربط جهازها.",
                            "Add the car first, then link its device."))
                }
            }
.listRowBackground(JourneyRowBackground())
}
            .journeyThemedList()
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
                AddCarView()
                    .environmentObject(devices)
            }
            .sheet(item: $linking) { car in
                LinkDeviceView(car: car)
                    .environmentObject(devices)
                    .environmentObject(proximity)
            }
            .sheet(item: $editing) { car in
                EditCarView(car: car).environmentObject(devices)
            }
            // Nothing added yet: go straight to the car form.
            .onAppear { if devices.devices.isEmpty { showingAdd = true } }
        }
    }
}

/// Step 1 of adding: brand, model, year, colour, plate. No photo, no board.
private struct AddCarView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var devices: DeviceStore
    @State private var brand = ""
    @State private var modelKey = ""
    @State private var year = 0
    @State private var color = "white"
    @State private var plate = ""
    @State private var name = ""
    @State private var otherMake = ""
    @State private var otherModel = ""
    @State private var errorText: String?

    private static let other = "other"
    private var models: [CarCatalogModel] { CarCatalog.models.filter { $0.brand == brand } }
    private var chosen: CarCatalogModel? { models.first { $0.key == modelKey } }
    private var ready: Bool {
        brand == Self.other ? !otherMake.trimmingCharacters(in: .whitespaces).isEmpty : chosen != nil && year > 0
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section(JL("السيارة", "Car")) {
                    Picker(JL("الماركة", "Brand"), selection: $brand) {
                        Text(JL("اختار", "Choose")).tag("")
                        ForEach(CarCatalog.brands) { b in Text(JL(b.brandAr, b.brand)).tag(b.brand) }
                        Text(JL("غير ذلك", "Other")).tag(Self.other)
                    }
                    if brand == Self.other {
                        TextField(JL("الشركة", "Make"), text: $otherMake).autocorrectionDisabled()
                        TextField(JL("الموديل", "Model"), text: $otherModel).autocorrectionDisabled()
                    } else if !brand.isEmpty {
                        Picker(JL("النوع", "Model"), selection: $modelKey) {
                            Text(JL("اختار", "Choose")).tag("")
                            ForEach(models) { m in Text(JL(m.modelAr, m.model)).tag(m.key) }
                        }
                        if let chosen {
                            Picker(JL("سنة الصنع", "Year"), selection: $year) {
                                Text(JL("اختار", "Choose")).tag(0)
                                ForEach(chosen.years, id: \.self) { y in Text(String(y)).tag(y) }
                            }
                        }
                    }
                }
                Section(JL("لون السيارة", "Car colour")) {
                    CarPaintPicker(selection: $color)
                }
                Section {
                    TextField(JL("رقم السيارة (اختياري)", "Plate number (optional)"), text: $plate).autocorrectionDisabled()
                    TextField(JL("اسم السيارة (اختياري)", "Car name (optional)"), text: $name)
                }
                if let errorText {
                    Section { Text(JLStored(errorText)).foregroundStyle(.red) }
                }
            }
.listRowBackground(JourneyRowBackground())
}
            .journeyThemedList()
            .navigationTitle(JL("إضافة سيارة", "Add a car"))
            .onChange(of: brand) { _, _ in modelKey = ""; year = 0 }
            .onChange(of: modelKey) { _, _ in year = 0 }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(JL("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(JL("إضافة", "Add")) {
                        let custom = brand == Self.other
                        if let error = devices.addCar(
                            name: name, plate: plate,
                            make: custom ? otherMake : brand,
                            model: custom ? otherModel : chosen?.model ?? "",
                            year: custom ? 0 : year,
                            shape: custom ? "" : chosen?.shapeKey(year) ?? "",
                            color: color) {
                            errorText = error
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(!ready)
                }
            }
        }
    }
}

/// Step 2 of adding: find the board over Bluetooth and give it to this car.
struct LinkDeviceView: View {
    let car: DeviceProfile
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var devices: DeviceStore
    @EnvironmentObject private var proximity: ProximityMonitor
    @State private var deviceID = ""
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List { Group {
                Section {
                    if proximity.discoveredDevices.isEmpty {
                        HStack {
                            ProgressView().opacity(proximity.isScanning ? 1 : 0)
                            Text(proximity.isScanning ? JL("جاري البحث عن البوردات…", "Searching for boards…") : JL("اضغط بحث للعثور على البوردات", "Tap Search to find boards"))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(proximity.discoveredDevices) { found in
                            Button { link(found.deviceID) } label: {
                                HStack {
                                    Image(systemName: "dot.radiowaves.left.and.right")
                                    VStack(alignment: .leading) {
                                        Text(found.deviceID).foregroundStyle(.primary)
                                        Text("\(found.rssi) dBm").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "link")
                                }
                            }
                        }
                    }
                    Button { proximity.start() } label: {
                        Label(JL("بحث بالبلوتوث", "Search Bluetooth"), systemImage: "arrow.clockwise")
                    }
                } header: {
                    Text(car.name)
                } footer: {
                    Text(JL("اقعد يم السيارة والجهاز مشتغل.", "Stay near the car with the device powered."))
                }
                Section(JL("أو اكتب معرّف الجهاز", "Or type the device ID")) {
                    TextField(JL("معرّف الجهاز", "Device ID"), text: $deviceID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(JL("ربط", "Link")) { link(deviceID) }
                        .disabled(deviceID.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let errorText {
                    Section { Text(JLStored(errorText)).foregroundStyle(.red) }
                }
            }
.listRowBackground(JourneyRowBackground())
}
            .journeyThemedList()
            .navigationTitle(JL("ربط الجهاز", "Link the device"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(JL("بعدين", "Later")) { dismiss() } }
            }
            .onAppear { proximity.start() }
            .onDisappear { proximity.stop() }
        }
    }

    private func link(_ id: String) {
        if let error = devices.link(car.id, to: id) { errorText = error } else { dismiss() }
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
            Form { Group {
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
                    .disabled(working || !car.isLinked)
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
                    LabeledContent(JL("معرّف الجهاز", "Device ID"), value: car.isLinked ? car.deviceID : JL("غير مربوط", "Not linked"))
                } footer: {
                    Text(JL("إذا ما اخترت صورة: الدودج جورني تطلع بصورتها، وباقي السيارات بالمجسم باللون اللي تختاره.",
                            "Without a photo, a Dodge Journey shows its own picture and other cars the drawn car in your colour."))
                }
            }
.listRowBackground(JourneyRowBackground())
}
            .journeyThemedList()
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
