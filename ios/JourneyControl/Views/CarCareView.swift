import SwiftUI
import Charts
import CoreLocation

/// 2.4.130: "My car": fuel log, driving statistics, maintenance, car battery.
struct CarCareView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var care = CarCareStore.shared
    @ObservedObject private var trips = TripStore.shared
    let deviceID: String
    let vehicle: VehicleState
    /// 2.4.131: shown as the "My car" tab of the bottom bar (no own window).
    var embedded = false
    @State private var tab = 4

    var body: some View {
        if embedded {
            content.padding(.top, 8)
        } else {
            NavigationStack {
                content
                    .navigationTitle(JL("سيارتي", "My car"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button(JL("تم", "Done")) { dismiss() } }
                    }
            }
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text(JL("المساعد", "Assistant")).tag(4)
                Text(JL("البانزين", "Fuel")).tag(0)
                Text(JL("الإحصائيات", "Stats")).tag(1)
                Text(JL("الصيانة", "Service")).tag(2)
                Text(JL("البطارية", "Battery")).tag(3)
                Text(JL("التنبيهات", "Alerts")).tag(5)
            }
            .pickerStyle(.segmented)
            .padding()
            switch tab {
            case 1: DrivingStatsView(deviceID: deviceID)
            case 2: MaintenanceView(deviceID: deviceID)
            case 3: BatteryHistoryView(deviceID: deviceID, vehicle: vehicle)
            case 4: SmartAssistantView(deviceID: deviceID, vehicle: vehicle)
            case 5: List { Group { CarAlertsSection(deviceID: deviceID, vehicle: vehicle).id(deviceID)
                CarGuardSection(deviceID: deviceID).id(deviceID) }
.listRowBackground(JourneyRowBackground())
}.journeyThemedList()
            default: FuelLogView(deviceID: deviceID, vehicle: vehicle)
            }
        }
        .scrollContentBackground(.hidden)
    }
}

// MARK: - Fuel

struct FuelLogView: View {
    @ObservedObject private var care = CarCareStore.shared
    let deviceID: String
    let vehicle: VehicleState
    @State private var priceText = ""
    @State private var premiumText = ""
    @State private var tankText = ""
    @State private var consumptionText = ""
    @State private var idleText = ""
    @State private var editing: FuelEntry?
    @State private var addingManual = false
    @State private var deleting: FuelEntry?

    var body: some View {
        let entries = care.fuel(deviceID)
        let consumption = care.consumption(deviceID)
        List { Group {
            Section {
                let shown = care.fuelShown(vehicle)
                let liters: Double? = shown.map { Double($0.percent) / 100 * care.tankLiters }
                FuelGaugeCard(percent: shown?.percent, liters: liters,
                              rangeKm: liters.map { care.rangeKm(deviceID, liters: $0) })
                if let text = care.fuelText(vehicle) { row(JL("بالخزان هسه", "In the tank now"), text) }
            }

            Section {
                FuelMonthsChart(entries: entries)
                Button(JL("سجّل تعبئة", "Add a refuel"), systemImage: "plus.circle.fill") { addingManual = true }
            }

            Section {
                row(JL("الصرفية المستخدمة", "Consumption used"), String(format: JL("%.1f لتر / 100 كم", "%.1f L/100 km"), care.consumptionOrDefault(deviceID)) + consumptionSource(consumption))
                if let measured = consumption, care.manualConsumption > 0 || care.consumptionFromTank(deviceID) != nil {
                    row(JL("من التعبئات", "From refuels"), String(format: JL("%.1f لتر / 100 كم", "%.1f L/100 km"), measured))
                }
                if let tank = care.consumptionFromTank(deviceID), care.manualConsumption > 0 || consumption != nil {
                    row(JL("من نزول الخزان", "From the tank going down"), String(format: JL("%.1f لتر / 100 كم", "%.1f L/100 km"), tank))
                }
                let month = entries.filter { Calendar.current.isDate($0.date, equalTo: Date(), toGranularity: .month) }
                row(JL("هذا الشهر", "This month"), monthLine(month))
            }

            Section {
                DisclosureGroup(JL("الأسعار وحجم الخزان والصرفية", "Prices, tank size and consumption")) {
                HStack {
                    Text(JL("سعر لتر البانزين العادي", "Regular petrol, price per litre"))
                    Spacer()
                    TextField("450", text: $priceText)
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 90)
                        .onSubmit { savePrice() }
                    Text(JL("دينار", "IQD")).foregroundStyle(.secondary)
                }
                HStack {
                    Text(JL("سعر لتر البانزين المحسن", "Premium petrol, price per litre"))
                    Spacer()
                    TextField("850", text: $premiumText)
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 90)
                        .onSubmit { savePrice() }
                    Text(JL("دينار", "IQD")).foregroundStyle(.secondary)
                }
                HStack {
                    Text(JL("حجم الخزان", "Tank size"))
                    Spacer()
                    TextField("78", text: $tankText)
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(width: 90)
                        .onSubmit { savePrice() }
                    Text(JL("لتر", "L")).foregroundStyle(.secondary)
                }
                HStack {
                    Text(JL("معدل الصرف", "Consumption"))
                    Spacer()
                    TextField(JL("تلقائي", "Auto"), text: $consumptionText)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 90)
                        .onSubmit { savePrice() }
                    Text(JL("لتر/100كم", "L/100km")).foregroundStyle(.secondary)
                }
                HStack {
                    Text(JL("صرف الوگفة والمحرك شغال", "Idling use"))
                    Spacer()
                    TextField("1.2", text: $idleText)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 70)
                        .onSubmit { savePrice() }
                    Text(JL("لتر/ساعة", "L/hour")).foregroundStyle(.secondary)
                }
                Button(JL("حفظ", "Save")) { savePrice() }
                }
            } footer: {
                Text(JL("التطبيق يكتشف التعبئة بنفسه لما يصعد مستوى الخزان، ويحسب اللترات والسعر. تكدر تعدل أي تعبئة بالضغط عليها.\nمعدل الصرف: اكتب الرقم اللي يطلع بطبلون السيارة (لتر لكل 100 كم) حتى ينحسب عليه كلشي: كلفة المشاوير والمسافة الباقية والإحصائيات. خليه فارغ حتى يحسبه التطبيق بنفسه: من التعبئات، أو من نزول الخزان ويه الكيلومترات (يطلع بعد حدود 80 كم سياقة).",
                        "The app detects a refuel by itself when the tank level rises, and works out the liters and cost. Tap any refuel to edit it.\nConsumption: enter your car's figure (L/100 km) and every estimate uses it: trip cost, range and stats. Leave it empty to let the app work it out from refuels."))
            }

            Section(JL("سجل التعبئة", "Refuel log")) {
                if entries.isEmpty {
                    Text(JL("لسه ما انسجلت تعبئة.", "No refuels recorded yet.")).foregroundStyle(.secondary)
                }
                ForEach(entries) { e in
                    HStack(spacing: 10) {
                        Button { editing = e } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(dateText(e.date)).font(.subheadline.bold())
                                Text(entryLine(e))
                                    .font(.caption.monospacedDigit())
                                if e.levelAfter > 0 && e.levelBefore >= 1 {
                                    Text(JL("الخزان من \(Int(e.levelBefore))% إلى \(Int(e.levelAfter))%", "Tank \(Int(e.levelBefore))% → \(Int(e.levelAfter))%"))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.borderless)
                        // 2.4.160: delete one refuel.
                        Button { deleting = e } label: {
                            Image(systemName: "trash").foregroundStyle(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .onDelete { idx in idx.forEach { care.deleteFuel(deviceID, entry: entries[$0]) } }
                Button(JL("إضافة تعبئة يدوياً", "Add a refuel manually"), systemImage: "plus.circle.fill") { addingManual = true }
            }
        }
.listRowBackground(JourneyRowBackground())
}
        .journeyThemedList()
        .onAppear {
            priceText = String(Int(care.pricePerLiter))
            premiumText = String(Int(CarCareStore.premiumPrice))
            tankText = String(Int(care.tankLiters))
            consumptionText = care.manualConsumption > 0 ? String(format: "%.1f", care.manualConsumption) : ""
            idleText = String(format: "%.1f", care.idleRate)
        }
        .sheet(item: $editing) { e in
            FuelEditSheet(title: JL("تعديل التعبئة", "Edit refuel"), liters: e.liters, price: e.pricePerLiter) { l, p in
                care.editFuel(deviceID, entry: e, liters: l, price: p)
            }
        }
        .confirmationDialog(JL("حذف هالتعبئة؟", "Delete this refuel?"),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { e in
            Button(JL("حذف", "Delete"), role: .destructive) { care.deleteFuel(deviceID, entry: e); deleting = nil }
            Button(JL("إلغاء", "Cancel"), role: .cancel) { deleting = nil }
        } message: { e in
            Text(dateText(e.date) + " • " + CarCareFormat.liters(e.liters))
        }
        .sheet(isPresented: $addingManual) {
            FuelEditSheet(title: JL("تعبئة جديدة", "New refuel"), liters: 30, price: care.estimatePrice) { l, p in
                care.addFuelManually(deviceID, liters: l, price: p, date: Date())
            }
        }
    }

    private func monthLine(_ month: [FuelEntry]) -> String {
        let liters: Double = month.reduce(0) { $0 + $1.liters }
        let cost: Double = month.reduce(0) { $0 + $1.cost }
        return CarCareFormat.liters(liters) + " • " + CarCareFormat.money(cost)
    }
    private func entryLine(_ e: FuelEntry) -> String {
        let liters: String = CarCareFormat.liters(e.liters)
        let money: String = CarCareFormat.money(e.cost)
        let price: String = JL(" (\(Int(e.pricePerLiter)) للتر)", " (\(Int(e.pricePerLiter))/L)")
        let grade: String = CarCareStore.isPremium(e.pricePerLiter) ? JL("محسن", "Premium") : JL("عادي", "Regular")
        return JL("عبّيت ", "Filled ") + liters + " • " + money + price + " • " + grade
    }

    private func consumptionSource(_ measured: Double?) -> String {
        if care.manualConsumption > 0 { return JL(" (كتبته انت)", " (yours)") }
        if measured != nil { return JL(" (من التعبئات)", " (from refuels)") }
        return care.consumptionFromTank(deviceID) != nil ? JL(" (من نزول الخزان)", " (from the tank)") : JL(" (تقديري)", " (typical)")
    }

    private func savePrice() {
        if let p = Double(premiumText), p > 0 { CarCareStore.premiumPrice = p }
        if let p = Double(priceText), p > 0 { care.pricePerLiter = p }
        if let t = Double(tankText), t >= 20, t <= 200 { care.tankLiters = t }
        let c = consumptionText.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "٫", with: ".").trimmingCharacters(in: .whitespaces)
        let idle = idleText.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "٫", with: ".")
        if let v = Double(idle), v >= 0.3, v <= 5 { care.idleRate = v }
        if c.isEmpty { care.manualConsumption = 0 }
        else if let v = Double(c), v >= 3, v <= 40 { care.manualConsumption = v }
        consumptionText = care.manualConsumption > 0 ? String(format: "%.1f", care.manualConsumption) : ""
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack { Text(title); Spacer(); Text(value).foregroundStyle(.secondary).monospacedDigit() }
    }

    private func dateText(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "EEEE d/M  h:mm a"
        return f.string(from: d)
    }
}

struct FuelEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    @State var liters: Double
    @State var price: Double
    let onSave: (Double, Double) -> Void

    var body: some View {
        NavigationStack {
            Form { Group {
                HStack {
                    Text(JL("اللترات", "Liters"))
                    Spacer()
                    TextField("", value: $liters, format: .number.precision(.fractionLength(0...1)))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
                HStack {
                    Text(JL("سعر اللتر", "Price per liter"))
                    Spacer()
                    TextField("", value: $price, format: .number.precision(.fractionLength(0)))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                Picker(JL("نوع البنزين", "Petrol"), selection: Binding(get: { CarCareStore.isPremium(price) },
                                                               set: { price = $0 ? CarCareStore.premiumPrice : CarCareStore.shared.pricePerLiter })) {
                    Text(JL("عادي", "Regular")).tag(false)
                    Text(JL("محسن", "Premium")).tag(true)
                }
                .pickerStyle(.segmented)
                HStack {
                    Text(JL("المبلغ", "Total"))
                    Spacer()
                    Text(CarCareFormat.money(liters * price)).foregroundStyle(.secondary)
                }
            }
.listRowBackground(JourneyRowBackground())
}
            .journeyThemedList()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(JL("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(JL("حفظ", "Save")) { onSave(liters, price); dismiss() }.disabled(liters <= 0 || price <= 0)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Driving statistics

struct DrivingStatsView: View {
    @ObservedObject private var trips = TripStore.shared
    @ObservedObject private var care = CarCareStore.shared
    let deviceID: String
    @State private var period = 0

    private struct Stats {
        var trips = 0, km = 0.0, seconds = 0.0, maxKph = 0.0
        var avgKph: Double { seconds > 0 ? km / (seconds / 3600) : 0 }
    }
    private struct DayKm: Identifiable { let id: Date; let km: Double }

    var body: some View {
        let range = periodRange
        let s = stats(from: range.0, to: range.1)
        let liters = s.km * care.consumptionOrDefault(deviceID) / 100
        List { Group {
            Section {
                Picker("", selection: $period) {
                    Text(JL("اليوم", "Today")).tag(0)
                    Text(JL("الأسبوع", "Week")).tag(1)
                    Text(JL("الشهر", "Month")).tag(2)
                }
                .pickerStyle(.segmented)
                row(JL("عدد الرحلات", "Trips"), "\(s.trips)")
                row(JL("المسافة", "Distance"), String(format: JL("%.1f كم", "%.1f km"), s.km))
                row(JL("وقت السياقة", "Driving time"), TripsSheet.durationText(s.seconds))
                row(JL("معدل السرعة", "Average speed"), String(format: JL("%.0f كم/س", "%.0f km/h"), s.avgKph))
                row(JL("أعلى سرعة", "Top speed"), String(format: JL("%.0f كم/س", "%.0f km/h"), s.maxKph))
                row(JL("البانزين المصروف (تقدير)", "Fuel used (estimate)"), CarCareFormat.liters(liters))
                row(JL("كلفة البانزين (تقدير)", "Fuel cost (estimate)"), CarCareFormat.money(liters * care.estimatePrice))
            } footer: {
                Text(String(format: JL("البانزين محسوب على %.1f لتر لكل 100 كم. تكدر تغيره من قسم البانزين.", "Fuel is worked out at %.1f L/100 km. You can change it in the Fuel section."), care.consumptionOrDefault(deviceID)))
            }
            Section(JL("آخر 7 أيام", "Last 7 days")) {
                Chart(lastSevenDays) { d in
                    BarMark(x: .value("Day", d.id, unit: .day), y: .value("km", d.km))
                        .foregroundStyle(JourneyTheme.accent.gradient)
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
                .frame(height: 160)
            }
            monthlySection(MonthlyReport.build(deviceID, month: MonthlyReport.monthStart(Date(), offset: -1)))
        }
.listRowBackground(JourneyRowBackground())
}
        .journeyThemedList()
    }

    // 2.4.133: last month's report (also sent as a notification on the 1st).
    private func monthlySection(_ r: MonthlyReport.Summary) -> some View {
        Section(JL("تقرير ", "Report: ") + MonthlyReport.monthName(r.month)) {
            row(JL("المسافة", "Distance"), String(format: JL("%.0f كم", "%.0f km"), r.km))
            row(JL("المشاوير", "Trips"), "\(r.trips)")
            row(JL("وقت السياقة", "Driving time"), String(format: JL("%.1f ساعة", "%.1f h"), r.drivingHours))
            row(JL("أعلى سرعة", "Top speed"), String(format: JL("%.0f كم/س", "%.0f km/h"), r.topSpeed))
            row(r.fuelEstimated ? JL("البانزين (تقديري)", "Fuel (est.)") : JL("البانزين", "Fuel"),
                CarCareFormat.liters(r.fuelLiters) + " • " + CarCareFormat.money(r.fuelCost))
            if r.refuels > 0 { row(JL("مرات التعبئة", "Refuels"), "\(r.refuels)") }
            if let low = r.restingLow { row(JL("أقل بطارية وهي واكفة", "Lowest resting battery"), String(format: "%.1f V", low)) }
            if !r.serviceDue.isEmpty { row(JL("صيانة فات موعدها", "Service overdue"), r.serviceDue.joined(separator: JL("، ", ", "))) }
        }
    }

    private var periodRange: (Date, Date) {
        let cal = Calendar.current, now = Date()
        switch period {
        case 1: return (cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: now))!, now)
        case 2: return (cal.date(from: cal.dateComponents([.year, .month], from: now))!, now)
        default: return (cal.startOfDay(for: now), now)
        }
    }

    private func stats(from: Date, to: Date) -> Stats {
        _ = trips.revision
        let a = from.timeIntervalSince1970, b = to.timeIntervalSince1970
        let list = trips.allPoints(deviceID).filter { $0.t >= a && $0.t <= b }
        var s = Stats()
        for t in trips.analyse(list).trips {
            s.trips += 1; s.km += t.distance / 1000; s.seconds += t.duration; s.maxKph = max(s.maxKph, t.maxSpeed)
        }
        return s
    }

    private var lastSevenDays: [DayKm] {
        let cal = Calendar.current
        return (0..<7).reversed().map { back in
            let day = cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: Date()))!
            let end = cal.date(byAdding: .day, value: 1, to: day)!
            return DayKm(id: day, km: trips.distanceKm(deviceID, from: day, to: end))
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack { Text(title); Spacer(); Text(value).foregroundStyle(.secondary).monospacedDigit() }
    }
}

// MARK: - Maintenance

struct MaintenanceView: View {
    @ObservedObject private var care = CarCareStore.shared
    let deviceID: String
    @State private var odometerText = ""
    @State private var editingItem: MaintenanceItem?

    var body: some View {
        List { Group {
            Section {
                VStack(spacing: 2) {
                    Text(JL("العداد", "Odometer")).font(.caption).foregroundStyle(.secondary)
                    Text(care.odometer(deviceID).map { String(format: JL("%.0f كم", "%.0f km"), $0) } ?? JL("غير محدد", "Not set"))
                        .font(.system(size: 34, weight: .heavy, design: .rounded)).monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                HStack {
                    TextField(JL("اكتب قراءة العداد", "Enter the odometer reading"), text: $odometerText).keyboardType(.numberPad)
                    Button(JL("حفظ", "Save")) {
                        if let km = Double(odometerText), km > 0 { care.setOdometer(deviceID, km: km); odometerText = "" }
                    }
                }
            } footer: {
                Text(JL("اكتب العداد مرة وحدة، وبعدها التطبيق يزيد عليه الكيلومترات اللي تمشيها من الـ GPS.",
                        "Enter the odometer once; the app then adds the kilometres you drive from GPS."))
            }
            CarPapersSection(deviceID: deviceID)
            Section { WorkshopReportButton(deviceID: deviceID) }
            Section(JL("المواعيد", "Schedule")) {
                ForEach(care.maintenance(deviceID)) { item in
                    let u = care.usage(deviceID, item)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(CarCareStore.maintenanceTitle(item.id)).font(.subheadline.bold())
                            Spacer()
                            if u.fraction >= 1 {
                                Text(JL("صار وقته", "Due")).font(.caption.bold()).foregroundStyle(.red)
                            } else if let left = u.kmLeft {
                                Text(String(format: JL("باقي %.0f كم", "%.0f km left"), left))
                                    .font(.caption.bold()).foregroundStyle(barColor(u.fraction))
                            }
                        }
                        ProgressView(value: min(u.fraction, 1))
                            .tint(barColor(u.fraction))
                            .scaleEffect(x: 1, y: 2, anchor: .center)
                        Text(detail(item, u)).font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button(JL("سويتها هسه", "Done now"), systemImage: "checkmark.circle") { care.markServiced(deviceID, itemID: item.id) }
                                .buttonStyle(.bordered).font(.caption)
                            Button(JL("تعديل", "Edit"), systemImage: "slider.horizontal.3") { editingItem = item }
                                .buttonStyle(.borderless).font(.caption)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
.listRowBackground(JourneyRowBackground())
}
        .journeyThemedList()
        .sheet(item: $editingItem) { item in
            MaintenanceIntervalSheet(item: item) { km, months, lastKm, lastDate in
                care.setInterval(deviceID, itemID: item.id, km: km, months: months, lastKm: lastKm, lastDate: lastDate)
            }
        }
    }

    private func barColor(_ f: Double) -> Color {
        if f >= 1 { return .red }
        return f >= 0.85 ? .orange : .green
    }

    private func detail(_ item: MaintenanceItem, _ u: (fraction: Double, kmLeft: Double?, daysLeft: Int?)) -> String {
        var parts: [String] = []
        if item.everyKm > 0 {
            if let left = u.kmLeft {
                parts.append(left >= 0 ? String(format: JL("باقي %.0f كم", "%.0f km left"), left) : String(format: JL("فات %.0f كم", "%.0f km over"), -left))
            } else {
                parts.append(String(format: JL("كل %.0f كم (حدد العداد)", "every %.0f km (set the odometer)"), item.everyKm))
            }
        }
        if let days = u.daysLeft {
            parts.append(days >= 0 ? JL("باقي \(days) يوم", "\(days) days left") : JL("فات \(-days) يوم", "\(-days) days over"))
        }
        let f = DateFormatter(); f.dateFormat = "d/M/yyyy"
        parts.append(JL("آخر مرة ", "last ") + f.string(from: item.lastDate))
        return parts.joined(separator: " • ")
    }
}

struct MaintenanceIntervalSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: MaintenanceItem
    @State private var km: Double = 0
    @State private var months: Int = 0
    @State private var lastKm: Double = 0
    @State private var lastDate = Date()
    let onSave: (Double, Int, Double, Date) -> Void

    var body: some View {
        NavigationStack {
            Form { Group {
                HStack {
                    Text(JL("كل (كم)", "Every (km)"))
                    Spacer()
                    TextField("", value: $km, format: .number.precision(.fractionLength(0)))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                Stepper(JL("كل \(months) شهر", "Every \(months) months"), value: $months, in: 0...60)
                Text(JL("صفر يعني ما يحسب على هذا الأساس.", "Zero means it is not tracked that way.")).font(.caption).foregroundStyle(.secondary)
                Section(JL("آخر مرة انسوت", "Last done")) {
                    HStack {
                        Text(JL("على العداد", "At odometer"))
                        Spacer()
                        TextField("", value: $lastKm, format: .number.precision(.fractionLength(0)))
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                        Text(JL("كم", "km")).foregroundStyle(.secondary)
                    }
                    DatePicker(JL("التاريخ", "Date"), selection: $lastDate, in: ...Date(), displayedComponents: .date)
                    Text(JL("مثلاً إذا بدلت الدهن على 204000، اكتبه هنا والتطبيق يحسب الباقي من العداد.", "E.g. if the oil was changed at 204000, enter it here and the app counts what is left from the odometer."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
.listRowBackground(JourneyRowBackground())
}
            .journeyThemedList()
            .navigationTitle(CarCareStore.maintenanceTitle(item.id))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(JL("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(JL("حفظ", "Save")) { onSave(km, months, lastKm, lastDate); dismiss() } }
            }
            .onAppear { km = item.everyKm; months = item.everyMonths; lastKm = item.lastKm; lastDate = item.lastDate }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Car battery

struct BatteryHistoryView: View {
    @ObservedObject private var care = CarCareStore.shared
    let deviceID: String
    let vehicle: VehicleState
    @State private var days = 7

    var body: some View {
        let cutoff = Date().timeIntervalSince1970 - Double(days) * 86400
        let samples = care.battery(deviceID).filter { $0.t >= cutoff }
        let resting = samples.filter { !$0.running }
        List { Group {
            Section {
                if vehicle.batteryVoltage > 0 {
                    HStack {
                        Text(JL("هسه", "Now"))
                        Spacer()
                        Text(String(format: "%.1f V", vehicle.batteryVoltage)).font(.title3.bold().monospacedDigit())
                    }
                    Label(status(vehicle.batteryVoltage, running: vehicle.simulatedEngineRunning).0, systemImage: "bolt.car.fill")
                        .foregroundStyle(status(vehicle.batteryVoltage, running: vehicle.simulatedEngineRunning).1)
                }
                if let low = resting.min(by: { $0.v < $1.v }) {
                    HStack {
                        Text(JL("أوطى قراءة والسيارة طافية", "Lowest with the engine off"))
                        Spacer()
                        Text(String(format: "%.2f V", low.v)).foregroundStyle(low.v < 12.2 ? Color.red : Color.secondary).monospacedDigit()
                    }
                }
            } footer: {
                Text(JL("يوصلك تنبيه إذا نزلت تحت 12.2 فولت والسيارة طافية لمدة 3 دقايق.", "You get an alert if it stays below 12.2 V with the engine off for 3 minutes."))
            }
            Section {
                Picker("", selection: $days) {
                    Text(JL("يوم", "Day")).tag(1)
                    Text(JL("أسبوع", "Week")).tag(7)
                    Text(JL("شهر", "Month")).tag(30)
                }
                .pickerStyle(.segmented)
                if samples.count < 2 {
                    Text(JL("لسه ما تجمعت قراءات كافية. التطبيق يسجل قراءة كل 5 دقايق وهو متصل.", "Not enough readings yet. The app records one every 5 minutes while connected."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Chart {
                        ForEach(samples, id: \.t) { s in
                            LineMark(x: .value("Time", Date(timeIntervalSince1970: s.t)), y: .value("V", s.v))
                                .foregroundStyle(JourneyTheme.accent)
                        }
                        RuleMark(y: .value("Low", 12.2)).foregroundStyle(.red.opacity(0.6)).lineStyle(StrokeStyle(dash: [4, 4]))
                    }
                    .chartYScale(domain: 11...15)
                    .frame(height: 200)
                }
            } header: {
                Text(JL("فولتية البطارية", "Battery voltage"))
            }
            Section {
                let starts = Array(care.startLog().suffix(15).reversed())
                if starts.isEmpty {
                    Text(JL("لسه ماكو تشغيلات مسجلة. كل مرة تشغل السيارة تنسجل هنا الفولتية قبل التشغيل وأوطى نقطة وصلتها.", "No starts recorded yet. Each engine start records the voltage before it and its lowest point."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(starts, id: \.t) { e in
                        HStack {
                            Text(Date(timeIntervalSince1970: e.t), format: .dateTime.day().month().hour().minute())
                                .font(.caption)
                            Spacer()
                            Text(String(format: "%.1f", e.rest)).monospacedDigit()
                            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.secondary)
                            Text(e.low > 0 ? String(format: "%.1f V", e.low) : "—")
                                .monospacedDigit().bold()
                                .foregroundStyle(e.low <= 0 ? Color.secondary : e.low < 9.6 ? Color.red : e.low < 10.2 ? Color.orange : Color.green)
                        }
                    }
                }
            } header: {
                Text(JL("سجل التشغيل", "Start log"))
            } footer: {
                Text(JL("قبل التشغيل ← أوطى نقطة وقت التشغيل. البطارية الزينة ما تنزل تحت 10 فولت تقريباً. إذا نزلت تحت 9.6 يوصلك تنبيه.", "Before start → lowest while cranking. A healthy battery stays above about 10 V. Below 9.6 V you get an alert."))
            }
        }
.listRowBackground(JourneyRowBackground())
}
        .journeyThemedList()
    }

    private func status(_ v: Double, running: Bool) -> (String, Color) {
        if running {
            if v >= 13.5 && v <= 14.8 { return (JL("الدينمو يشحن زين", "Alternator charging well"), .green) }
            if v < 13.5 { return (JL("الشحن ضعيف — افحص الدينمو", "Weak charging — check the alternator"), .orange) }
            return (JL("فولتية الشحن عالية — افحص المنظم", "Charging voltage high — check the regulator"), .orange)
        }
        if v >= 12.6 { return (JL("البطارية ممتازة", "Battery excellent"), .green) }
        if v >= 12.4 { return (JL("البطارية زينة", "Battery good"), .green) }
        if v >= 12.2 { return (JL("البطارية متوسطة", "Battery fair"), .orange) }
        return (JL("البطارية واطية — شغل السيارة أو اشحنها", "Battery low — run the car or charge it"), .red)
    }
}


// MARK: - Smart assistant (2.4.132)

struct SmartAssistantView: View {
    @ObservedObject private var care = CarCareStore.shared
    @ObservedObject private var trips = TripStore.shared
    let deviceID: String
    let vehicle: VehicleState
    @State private var expanded: Set<String> = []

    /// 2.4.149: worked out from the last fuel reading, with the reserve.
    private var rangeText: String {
        guard let f = care.fuelShown(vehicle) else { return "—" }
        let km = care.rangeKm(deviceID, liters: Double(f.percent) / 100 * care.tankLiters)
        return String(format: JL("%.0f كم", "%.0f km"), km)
    }

    var body: some View {
        let report = AIAnalysisService.report(vehicle, deviceID: deviceID)
        List { Group {
            Section {
                HStack(spacing: 16) {
                    ZStack {
                        Circle().stroke(Color.secondary.opacity(0.2), lineWidth: 9)
                        Circle().trim(from: 0, to: CGFloat(report.score) / 100)
                            .stroke(scoreColor(report.score), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(report.score)").font(.title2.bold().monospacedDigit())
                    }
                    .frame(width: 74, height: 74)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(JL("صحة السيارة", "Car health")).font(.caption).foregroundStyle(.secondary)
                        Text(report.summary).font(.headline)
                        Text(countLine(report.insights)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
            Section(JL("قراءات السيارة", "From the car")) {
                let wheels = CarPresence.tires(vehicle)
                if wheels.contains(where: { $0 != nil }) {
                    Grid(horizontalSpacing: 12, verticalSpacing: 8) {
                        GridRow { tire(JL("أمامي يسار", "Front L"), wheels[0] ?? 0); tire(JL("أمامي يمين", "Front R"), wheels[1] ?? 0) }
                        GridRow { tire(JL("خلفي يسار", "Rear L"), wheels[2] ?? 0); tire(JL("خلفي يمين", "Rear R"), wheels[3] ?? 0) }
                    }
                    .frame(maxWidth: .infinity)
                }
                if LastTemps.outside(vehicle) != nil {
                HStack {
                    Label(JL("حرارة الجو", "Outside"), systemImage: "thermometer.sun")
                    Spacer()
                    Text(LastTemps.outside(vehicle).map { "\($0)°" } ?? "—").monospacedDigit()
                }
                }
                if CarPresence.shows(.fuel) {
                HStack {
                    Label(JL("يكفي تقريباً", "Range about"), systemImage: "fuelpump")
                    Spacer()
                    Text(rangeText).monospacedDigit()
                }
                }
            }
            if let share = shareText {
                Section {
                    ShareLink(item: share) {
                        Label(JL("شارك موقع السيارة", "Share the car's location"), systemImage: "location.fill.viewfinder")
                    }
                }
            }
            Section {
                ForEach(report.insights) { insight in
                    row(insight)
                }
            } footer: {
                Text(JL("المساعد يحلل القراءات والسجل المحفوظ بالتلفون فقط، ولا يرسل أي أمر للسيارة. هذا مو تشخيص نهائي.",
                        "The assistant only analyses readings and history stored on the phone and never sends commands to the car. Not a final diagnosis."))
            }
        }
.listRowBackground(JourneyRowBackground())
}
        .journeyThemedList()
    }

    private func row(_ i: AIInsight) -> some View {
        let open = expanded.contains(i.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: i.severity.symbol).foregroundStyle(color(i.severity)).frame(width: 22)
                VStack(alignment: .leading, spacing: 3) {
                    Text(i.title).font(.subheadline.bold())
                    Text(i.explanation).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(open ? nil : 2)
                }
                Spacer(minLength: 0)
                Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(.tertiary)
            }
            if open {
                Label(i.nextStep, systemImage: "wrench.and.screwdriver.fill")
                    .font(.caption)
                    .foregroundStyle(color(i.severity))
                    .padding(.leading, 32)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                if open { expanded.remove(i.id) } else { expanded.insert(i.id) }
            }
        }
    }

    private var shareText: String? {
        var lat = vehicle.latitude, lon = vehicle.longitude
        var at: Date? = vehicle.gpsValid ? Date() : nil
        if !(vehicle.gpsValid && (abs(lat) > 0.0001 || abs(lon) > 0.0001)), let last = trips.allPoints(deviceID).last {
            lat = last.lat; lon = last.lon; at = Date(timeIntervalSince1970: last.t)
        }
        guard abs(lat) > 0.0001 || abs(lon) > 0.0001 else { return nil }
        return CarLocationShare.text(name: "Sayarti IQ", latitude: lat, longitude: lon, at: at)
    }

    private func tire(_ name: String, _ psi: Double) -> some View {
        let color: Color = psi < 22 ? .red : (psi < 28 ? .orange : .green)
        return VStack(spacing: 2) {
            Text(String(format: "%.0f", psi)).font(.title3.bold().monospacedDigit()).foregroundStyle(color)
            Text("PSI • " + name).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private func countLine(_ list: [AIInsight]) -> String {
        let warn = list.filter { $0.severity == .critical }.count
        let att = list.filter { $0.severity == .attention }.count
        if warn == 0 && att == 0 { return JL("ما اكو تنبيهات", "No warnings") }
        var parts: [String] = []
        if warn > 0 { parts.append(JL("\(warn) تحذير", "\(warn) warning")) }
        if att > 0 { parts.append(JL("\(att) يحتاج انتباه", "\(att) to watch")) }
        return parts.joined(separator: " • ")
    }

    private func scoreColor(_ s: Int) -> Color {
        if s >= 85 { return .green }
        if s >= 65 { return .yellow }
        return s >= 40 ? .orange : .red
    }

    private func color(_ s: AIInsight.Severity) -> Color {
        switch s {
        case .info: return JourneyTheme.highlight
        case .attention: return .orange
        case .critical: return .red
        }
    }
}
