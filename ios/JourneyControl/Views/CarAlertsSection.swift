import SwiftUI

/// 2.4.147: car alerts (low fuel, speed, saved place, hot cabin) and the
/// scheduled remote start. Shown as two sections in the settings screen.
struct CarAlertsSection: View {
    let deviceID: String
    let vehicle: VehicleState

    // 2.4.152: every setting belongs to this car.
    @AppStorage private var lowFuel: Bool
    @AppStorage private var harshBrake: Bool
    @AppStorage private var harshAccel: Bool
    @AppStorage private var speedLimit: Int
    @AppStorage private var roadLimit: Bool
    @AppStorage(GoogleLiveMap.keyName) private var googleKey = ""
    @AppStorage private var cabinHot: Int
    @AppStorage private var coolantLimit: Int
    @AppStorage private var rpmLimit: Int
    @State private var places: [SavedPlace]
    @State private var askName = false
    @State private var newName = ""
    @State private var zoneMessage: String?

    @AppStorage private var schedOn: Bool
    @AppStorage private var schedHour: Int
    @AppStorage private var schedMinute: Int
    // bit0 = Sunday ... bit6 = Saturday. Default Sunday to Thursday.
    @AppStorage private var schedDays: Int

    init(deviceID: String, vehicle: VehicleState) {
        self.deviceID = deviceID
        self.vehicle = vehicle
        func k(_ b: String) -> String { CarKey.k(b, deviceID) }
        _lowFuel = AppStorage(wrappedValue: true, k("journey.alert.lowFuel"))
        _harshBrake = AppStorage(wrappedValue: true, k("journey.alert.harshBrake"))
        _harshAccel = AppStorage(wrappedValue: true, k("journey.alert.harshAccel"))
        _speedLimit = AppStorage(wrappedValue: 0, k("journey.alert.speedLimit"))
        _roadLimit = AppStorage(wrappedValue: true, k("journey.alert.roadLimit"))
        _cabinHot = AppStorage(wrappedValue: 45, k("journey.alert.cabinHot"))
        _coolantLimit = AppStorage(wrappedValue: 105, k("journey.alert.coolantLimit"))
        _rpmLimit = AppStorage(wrappedValue: 0, k("journey.alert.rpmLimit"))
        _places = State(initialValue: SavedPlace.load(deviceID))
        _schedOn = AppStorage(wrappedValue: false, k("journey.sched.enabled"))
        _schedHour = AppStorage(wrappedValue: 7, k("journey.sched.hour"))
        _schedMinute = AppStorage(wrappedValue: 0, k("journey.sched.minute"))
        _schedDays = AppStorage(wrappedValue: 0x1F, k("journey.sched.days"))
    }

    var body: some View {
        Section {
            Toggle(JL("تشغيل مجدول", "Scheduled start"), isOn: $schedOn)
            DatePicker(JL("الوقت", "Time"), selection: timeBinding, displayedComponents: .hourAndMinute)
            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { i in
                    let on = schedDays & (1 << i) != 0
                    Button(dayName(i)) { schedDays ^= (1 << i) }
                        .font(.caption.bold())
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(on ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(on ? Color.white : Color.primary)
                        .buttonStyle(.plain)
                }
            }
            Text(JL("التطبيق يرسل أمر التشغيل بالوقت اللي تختاره، وينحفظ وحده بدون زر. يشتغل والتطبيق بالخلفية، بس إذا سحبته وسديته ما يشتغل. يشغلها بس إذا السيارة مقفولة وطافية وواكفة، وإلا يوصلك إشعار بالسبب.",
                    "The app sends the start command at the chosen time; it saves by itself. It works with the app in the background, not if you swipe it away. It starts only if the car is locked, off and parked; otherwise you get a notification why."))
                .font(.footnote).foregroundStyle(.secondary)
        } header: {
            Label(JL("التشغيل المجدول", "Scheduled start"), systemImage: "alarm.fill")
        }

        if GoogleLiveMap.builtInKey.isEmpty { Section {
            SecureField(JL("مفتاح خرائط Google", "Google Maps key"), text: $googleKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Text(JL("الصق المفتاح حتى تصير الخريطة من Google وبيها الازدحام. فارغ = خريطة Apple. إذا غيرت المفتاح، سد التطبيق وافتحه.",
                    "Paste your key to use Google's map with traffic. Empty = Apple's map. After changing the key, close and reopen the app."))
                .font(.footnote).foregroundStyle(.secondary)
        } header: {
            Label(JL("الخريطة", "Map"), systemImage: "map.fill")
        } }

        Section {
            Toggle(JL("البانزين قليل (15%)", "Low fuel (15%)"), isOn: $lowFuel)
            Toggle(JL("البريك القوي", "Hard braking"), isOn: $harshBrake)
            Toggle(JL("تسارع عالي", "Hard acceleration"), isOn: $harshAccel)
            Stepper(value: $speedLimit, in: 0...200, step: 10) {
                HStack {
                    Text(JL("تنبيه السرعة", "Speed alert"))
                    Spacer()
                    Text(speedLimit == 0 ? JL("طافي", "Off") : "\(speedLimit) " + JL("كم/س", "km/h")).foregroundStyle(.secondary)
                }
            }
            Toggle(JL("استخدام سرعة الشارع", "Use the road's speed limit"), isOn: $roadLimit)
            Text(JL("ينبهك من تعبر حد الشارع بأكثر من 5 كم/س. الحدود من خرائط OpenStreetMap ومو كل الشوارع مسجلة، والشارع اللي ما إله حد يمشي على الرقم اللي حطيته فوك.",
                    "Alerts when you are more than 5 km/h over the road's limit. Limits come from OpenStreetMap and many roads have none; those follow the number you set above."))
                .font(.footnote).foregroundStyle(.secondary)
            // 0 = off.
            Stepper {
                HStack {
                    Text(JL("تنبيه حرارة المحرك", "Engine temperature alert"))
                    Spacer()
                    Text(coolantLimit == 0 ? JL("طافي", "Off") : "\(coolantLimit)°").foregroundStyle(.secondary)
                }
            } onIncrement: {
                coolantLimit = coolantLimit == 0 ? 90 : min(125, coolantLimit + 1)
            } onDecrement: {
                coolantLimit = coolantLimit <= 90 ? 0 : coolantLimit - 1
            }
            Stepper {
                HStack {
                    Text(JL("تنبيه الرون", "RPM alert"))
                    Spacer()
                    Text(rpmLimit == 0 ? JL("طافي", "Off") : "\(rpmLimit)").foregroundStyle(.secondary)
                }
            } onIncrement: {
                rpmLimit = rpmLimit == 0 ? 2500 : min(7000, rpmLimit + 250)
            } onDecrement: {
                rpmLimit = rpmLimit <= 2500 ? 0 : rpmLimit - 250
            }
            Stepper(value: $cabinHot, in: 0...70, step: 5) {
                HStack {
                    Text(JL("السيارة حارة من جوه", "Hot cabin"))
                    Spacer()
                    Text(cabinHot == 0 ? JL("طافي", "Off") : "\(cabinHot)°").foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(JL("الأماكن المحفوظة", "Saved places"))
                    Spacer()
                    Text(places.isEmpty ? JL("ماكو", "None") : "\(places.count)").foregroundStyle(.secondary)
                }
                ForEach($places) { $place in
                    HStack {
                        Stepper(value: $place.radius, in: 100...2000, step: 100) {
                            VStack(alignment: .leading) {
                                Text(place.name)
                                Text("\(Int(place.radius)) " + JL("م", "m")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Button(role: .destructive) { places.removeAll { $0.id == place.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
                Menu {
                    ForEach([JL("البيت", "Home"), JL("العمل", "Work"), JL("الدائرة", "Office")], id: \.self) { name in
                        Button(name) { savePlace(name) }
                    }
                    Button(JL("مكان ثاني…", "Another place…")) { newName = ""; askName = true }
                } label: {
                    Label(JL("احفظ مكان السيارة هسه", "Save the car's place now"), systemImage: "mappin.and.ellipse")
                }
                .buttonStyle(.bordered)
                if let zoneMessage { Text(zoneMessage).font(.caption).foregroundStyle(.secondary) }
            }
            .onChange(of: places) { _, list in SavedPlace.save(list, deviceID) }
            .alert(JL("اسم المكان", "Place name"), isPresented: $askName) {
                TextField(JL("اسم المكان", "Place name"), text: $newName)
                Button(JL("حفظ", "Save")) { savePlace(newName) }
                Button(JL("إلغاء", "Cancel"), role: .cancel) {}
            }
            Text(JL("إشعار إذا نزل البانزين تحت 15%، أو أحد سايق السيارة أسرع من الحد، أو السيارة طلعت من مكان محفوظ (مثل البيت أو العمل) أو وصلتله، أو حرارة داخل السيارة صعدت والسيارة طافية.",
                    "Alerts when fuel drops below 15%, the car goes faster than the limit, the car leaves or reaches a saved place (like home or work), or the cabin gets hot while the car is off."))
                .font(.footnote).foregroundStyle(.secondary)
        } header: {
            Label(JL("تنبيهات السيارة", "Car alerts"), systemImage: "exclamationmark.bubble.fill")
        }
    }

    private var timeBinding: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: schedHour, minute: schedMinute, second: 0, of: Date()) ?? Date()
        } set: { d in
            schedHour = Calendar.current.component(.hour, from: d)
            schedMinute = Calendar.current.component(.minute, from: d)
        }
    }

    private func dayName(_ i: Int) -> String {
        [JL("أحد", "Su"), JL("اثن", "Mo"), JL("ثلا", "Tu"), JL("أرب", "We"), JL("خمي", "Th"), JL("جمع", "Fr"), JL("سبت", "Sa")][i]
    }

    private func savePlace(_ name: String) {
        let s = vehicle
        guard s.gpsValid, s.latitude != 0 else {
            zoneMessage = JL("موقع السيارة مو معروف هسه.", "The car's location is not known right now.")
            return
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // Saving a name again moves that place to where the car is now.
        if let i = places.firstIndex(where: { $0.name == trimmed }) {
            places[i].lat = s.latitude
            places[i].lon = s.longitude
        } else {
            places.append(SavedPlace(name: trimmed, lat: s.latitude, lon: s.longitude))
        }
        zoneMessage = JL("انحفظ. يوصلك إشعار لما السيارة تطلع منه أو ترجعله.", "Saved. You will be notified when the car leaves or returns.")
    }

}
