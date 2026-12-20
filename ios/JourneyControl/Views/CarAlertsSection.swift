import SwiftUI

/// 2.4.147: car alerts (low fuel, speed, saved place, hot cabin) and the
/// scheduled remote start. Shown as two sections in the settings screen.
struct CarAlertsSection: View {
    @EnvironmentObject private var mqtt: MQTTService
    @EnvironmentObject private var devices: DeviceStore

    @AppStorage("journey.alert.lowFuel") private var lowFuel = true
    @AppStorage("journey.alert.speedLimit") private var speedLimit = 0
    @AppStorage("journey.alert.cabinHot") private var cabinHot = 45
    @AppStorage("journey.alert.zoneRadius") private var zoneRadius = 300.0
    @State private var zoneSaved = UserDefaults.standard.object(forKey: "journey.alert.zoneLat") != nil
    @State private var zoneMessage: String?

    @AppStorage("journey.sched.enabled") private var schedOn = false
    @AppStorage("journey.sched.hour") private var schedHour = 7
    @AppStorage("journey.sched.minute") private var schedMinute = 0
    // bit0 = Sunday ... bit6 = Saturday. Default Sunday to Thursday.
    @AppStorage("journey.sched.days") private var schedDays = 0x1F
    @State private var schedMessage: String?

    private var deviceID: String? { devices.selectedDevice?.deviceID }

    var body: some View {
        Section {
            Toggle(JL("البانزين قليل (15%)", "Low fuel (15%)"), isOn: $lowFuel)
            Stepper(value: $speedLimit, in: 0...200, step: 10) {
                HStack {
                    Text(JL("تنبيه السرعة", "Speed alert"))
                    Spacer()
                    Text(speedLimit == 0 ? JL("طافي", "Off") : "\(speedLimit) " + JL("كم/س", "km/h")).foregroundStyle(.secondary)
                }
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
                    Text(JL("المكان المحفوظ", "Saved place"))
                    Spacer()
                    Text(zoneSaved ? "\(Int(zoneRadius)) " + JL("م", "m") : JL("ماكو", "None")).foregroundStyle(.secondary)
                }
                HStack {
                    Button(JL("احفظ مكان السيارة هسه", "Save the car's place now"), systemImage: "mappin.and.ellipse") { saveZone() }
                        .buttonStyle(.bordered)
                    if zoneSaved {
                        Button(JL("امسح", "Clear"), role: .destructive) {
                            UserDefaults.standard.removeObject(forKey: "journey.alert.zoneLat")
                            UserDefaults.standard.removeObject(forKey: "journey.alert.zoneLon")
                            zoneSaved = false
                        }
                        .buttonStyle(.bordered)
                    }
                }
                if zoneSaved {
                    Stepper(value: $zoneRadius, in: 100...2000, step: 100) {
                        Text(JL("المسافة", "Radius") + ": \(Int(zoneRadius)) " + JL("م", "m"))
                    }
                }
                if let zoneMessage { Text(zoneMessage).font(.caption).foregroundStyle(.secondary) }
            }
            Text(JL("إشعار إذا نزل البانزين تحت 15%، أو أحد سايق السيارة أسرع من الحد، أو السيارة طلعت من المكان المحفوظ (مثل البيت) أو رجعتله، أو حرارة داخل السيارة صعدت والسيارة طافية.",
                    "Alerts when fuel drops below 15%, the car goes faster than the limit, the car leaves or returns to the saved place (like home), or the cabin gets hot while the car is off."))
                .font(.footnote).foregroundStyle(.secondary)
        } header: {
            Label(JL("تنبيهات السيارة", "Car alerts"), systemImage: "exclamationmark.bubble.fill")
        }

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
            Button(JL("أرسل الجدول للسيارة", "Send the schedule to the car"), systemImage: "paperplane.fill") { sendSchedule() }
                .buttonStyle(.borderedProminent)
                .disabled(deviceID == nil)
            if let schedMessage { Text(schedMessage).font(.caption).foregroundStyle(.secondary) }
            Text(JL("القطعة نفسها تشغل السيارة بالوقت اللي تختاره (توقيت بغداد)، حتى لو التطبيق مسدود. تشتغل بس إذا السيارة مقفولة وطافية وواكفة، وإلا يوصلك إشعار بالسبب.",
                    "The car unit itself starts the car at the chosen time (Baghdad time), even with the app closed. It runs only if the car is locked, off and parked; otherwise you get a notification why."))
                .font(.footnote).foregroundStyle(.secondary)
        } header: {
            Label(JL("التشغيل المجدول", "Scheduled start"), systemImage: "alarm.fill")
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

    private func saveZone() {
        guard let id = deviceID else { return }
        let s = mqtt.state(for: id)
        guard s.gpsValid, s.latitude != 0 else {
            zoneMessage = JL("موقع السيارة مو معروف هسه.", "The car's location is not known right now.")
            return
        }
        UserDefaults.standard.set(s.latitude, forKey: "journey.alert.zoneLat")
        UserDefaults.standard.set(s.longitude, forKey: "journey.alert.zoneLon")
        zoneSaved = true
        zoneMessage = JL("انحفظ. يوصلك إشعار لما السيارة تطلع منه أو ترجعله.", "Saved. You will be notified when the car leaves or returns.")
    }

    private func sendSchedule() {
        guard let id = deviceID else { return }
        let sch = StartSchedule(enabled: schedOn, hour: schedHour, minute: schedMinute, days: schedDays)
        let ok = mqtt.sendESPCommand(VehicleCommand(action: .startSchedule, startSchedule: sch), to: id)
        schedMessage = ok ? JL("انرسل للسيارة.", "Sent to the car.") : JL("ما انرسل، القطعة مو متصلة.", "Not sent: the car unit is not connected.")
    }
}
