import Foundation

/// Read-only assistant. It turns the live readings plus everything the phone
/// has stored (battery history, fuel log, trips, maintenance, fault codes)
/// into plain advice and a health score. It never sends commands to the car.
/// 2.4.132: rewritten — looks at trends over days, not only the current packet.
@MainActor
enum AIAnalysisService {
    struct Report {
        let score: Int                 // 0...100
        let summary: String
        let insights: [AIInsight]
    }

    /// Old entry point (current packet only).
    static func analyze(_ state: VehicleState) -> [AIInsight] {
        report(state, deviceID: nil).insights
    }

    static func report(_ state: VehicleState, deviceID: String?) -> Report {
        var out: [AIInsight] = []
        live(state, &out)
        if let id = deviceID {
            battery(id, state, &out)
            fuel(id, state, &out)
            maintenance(id, &out)
            driving(id, &out)
        }
        tires(state, &out)
        codes(state, &out)

        if out.isEmpty {
            out.append(.init(
                id: "normal", severity: .info,
                title: JL("كلشي طبيعي", "All looks normal"),
                explanation: JL("القراءات الحالية والسجل ما بيها شي يستاهل تنبيه.", "Current readings and history show nothing worth flagging."),
                nextStep: JL("استمر بالاستخدام العادي، والمساعد يراقب بالخلفية.", "Keep driving normally; the assistant keeps watching.")
            ))
        }
        let sorted = out.sorted { $0.severity > $1.severity }
        let penalty = sorted.reduce(0) { acc, i in
            switch i.severity { case .critical: return acc + 30; case .attention: return acc + 10; case .info: return acc }
        }
        let score = max(0, min(100, 100 - penalty))
        let summary: String
        switch score {
        case 85...: summary = JL("السيارة بحالة ممتازة", "The car is in great shape")
        case 65..<85: summary = JL("حالة جيدة، بس اكو شغلات تحتاج متابعة", "Good, with a few things to follow up")
        case 40..<65: summary = JL("اكو أكثر من ملاحظة تحتاج انتباه", "Several things need attention")
        default: summary = JL("اكو مشكلة تحتاج فحص بأقرب وقت", "Something needs checking soon")
        }
        return Report(score: score, summary: summary, insights: sorted)
    }

    // MARK: - live packet

    private static func live(_ s: VehicleState, _ out: inout [AIInsight]) {
        guard s.obdConnected else {
            out.append(.init(
                id: "obd-offline", severity: .info,
                title: JL("قطعة OBD مو متصلة", "OBD adapter not connected"),
                explanation: JL("بدون OBD ما أكدر أقرا حرارة المحرك والحمل والأعطال.", "Without OBD the engine temperature, load and faults can't be read."),
                nextStep: JL("شغّل السويج وتأكد القطعة بمكانها.", "Turn the ignition on and check the adapter is seated.")
            ))
            return
        }
        let running = s.simulatedEngineRunning || s.rpm > 300
        if s.coolantC >= 112 {
            out.append(.init(
                id: "coolant-critical", severity: .critical,
                title: JL("المحرك حار كلش", "Engine is overheating"),
                explanation: JL("حرارة الماي \(s.coolantC)°. الطبيعي بين 88 و 105.", "Coolant is \(s.coolantC)°. Normal is 88–105."),
                nextStep: JL("وكّف بمكان آمن وطفي السيارة، ولا تفتح غطا الراديتر وهو حار.", "Stop safely and switch off. Don't open the radiator cap while hot.")
            ))
        } else if s.coolantC >= 106 {
            out.append(.init(
                id: "coolant-high", severity: .attention,
                title: JL("حرارة المحرك أعلى من الطبيعي", "Engine running warm"),
                explanation: JL("حرارة الماي \(s.coolantC)°.", "Coolant is \(s.coolantC)°."),
                nextStep: JL("تأكد المراوح تشتغل ومستوى الماي بالقربة.", "Check the fans run and the coolant level.")
            ))
        } else if running && s.engineRuntimeSeconds > 1200 && s.coolantC > 0 && s.coolantC < 75 {
            out.append(.init(
                id: "thermostat", severity: .attention,
                title: JL("المحرك ما يوصل حرارته الطبيعية", "Engine stays too cold"),
                explanation: JL("بعد 20 دقيقة تشغيل الحرارة بس \(s.coolantC)°. غالباً الثرموستات مفتوح.", "After 20 minutes it's only \(s.coolantC)°. Often a stuck-open thermostat."),
                nextStep: JL("افحص الثرموستات؛ يزيد صرف البانزين ويضعف التدفئة.", "Check the thermostat; it raises fuel use and weakens heating.")
            ))
        }
        if running && s.rpm > 0 && s.rpm < 1100 && s.speedKph == 0 && s.engineLoadPercent >= 45 {
            out.append(.init(
                id: "idle-load", severity: .info,
                title: JL("حمل المحرك عالي على السلنسر", "High load at idle"),
                explanation: JL("الحمل \(s.engineLoadPercent)% والسيارة واكفة. ممكن المكيف أو الإضاءة، أو فلتر هوا مسدود.", "Load \(s.engineLoadPercent)% while stopped. Could be A/C, lights or a blocked air filter."),
                nextStep: JL("إذا تكرر والمكيف طافي، افحص فلتر الهوا والثروتل.", "If it repeats with A/C off, check the air filter and throttle body.")
            ))
        }
        if s.batteryVoltage > 0 && running && s.batteryVoltage < 13.0 {
            out.append(.init(
                id: "charging-low", severity: .attention,
                title: JL("الدينمو ما يشحن زين", "Alternator charging low"),
                explanation: String(format: JL("الفولتية %.1f والمحرك شغال. الطبيعي 13.6–14.6.", "%.1f V with the engine running. Normal is 13.6–14.6."), s.batteryVoltage),
                nextStep: JL("افحص الدينمو والقايش وأطراف البطارية.", "Check the alternator, belt and battery terminals.")
            ))
        } else if s.batteryVoltage > 14.9 && running {
            out.append(.init(
                id: "charging-high", severity: .attention,
                title: JL("فولتية الشحن عالية", "Charging voltage high"),
                explanation: String(format: JL("%.1f فولت. الزيادة تضر البطارية.", "%.1f V. Overcharging harms the battery."), s.batteryVoltage),
                nextStep: JL("افحص منظم الدينمو.", "Check the alternator regulator.")
            ))
        }
    }

    // MARK: - tyres (2.4.136)

    private static func tires(_ s: VehicleState, _ out: inout [AIInsight]) {
        guard s.tirePsi.count == 4 else { return }
        let names = [JL("الأمامي اليسار", "front left"), JL("الأمامي اليمين", "front right"),
                     JL("الخلفي اليسار", "rear left"), JL("الخلفي اليمين", "rear right")]
        let low = s.tirePsi.enumerated().filter { $0.element > 0 && $0.element < 28 }
        if !low.isEmpty {
            let worst = low.map(\.element).min() ?? 0
            out.append(.init(
                id: "tyre-low", severity: worst < 22 ? .critical : .attention,
                title: JL("هوا التاير ناقص", "Low tyre pressure"),
                explanation: low.map { names[$0.offset] + String(format: " %.0f PSI", $0.element) }.joined(separator: JL("، ", ", "))
                    + JL(". المطلوب لجورني تقريباً 35 PSI.", ". A Journey needs about 35 PSI."),
                nextStep: JL("عبّي الهوا وافحص التاير إذا نقص مرة ثانية بسرعة.", "Inflate it, and check for a puncture if it drops again quickly.")
            ))
        } else if let mx = s.tirePsi.max(), let mn = s.tirePsi.filter({ $0 > 0 }).min(), mx - mn >= 4 {
            out.append(.init(
                id: "tyre-uneven", severity: .info,
                title: JL("التايرات مو متساوية", "Uneven tyre pressure"),
                explanation: String(format: JL("الفرق بين أعلى وأقل تاير %.0f PSI.", "%.0f PSI between the highest and lowest."), mx - mn),
                nextStep: JL("ساوي الهوا بكل التايرات.", "Even them out.")
            ))
        }
    }

    // MARK: - battery history

    private static func battery(_ id: String, _ s: VehicleState, _ out: inout [AIInsight]) {
        let samples = CarCareStore.shared.battery(id)
        let now = Date().timeIntervalSince1970
        let rest = samples.filter { !$0.running && $0.v > 9 }
        let lastDay = rest.filter { $0.t > now - 86400 }
        let weekAgo = rest.filter { $0.t > now - 8 * 86400 && $0.t < now - 6 * 86400 }
        if let low = lastDay.map(\.v).min(), low < 12.0 {
            out.append(.init(
                id: "battery-rest-low", severity: low < 11.8 ? .critical : .attention,
                title: JL("البطارية تنزل وهي واكفة", "Battery drops while parked"),
                explanation: String(format: JL("أقل قراءة بآخر يوم %.1f فولت والسيارة طافية. البطارية السليمة تبقى فوك 12.4.", "Lowest in the last day was %.1f V with the engine off. A healthy battery stays above 12.4."), low),
                nextStep: JL("افحص البطارية بجهاز فحص. إذا عمرها أكثر من 3 سنين فكر تبدلها.", "Load-test the battery; if it's over 3 years old consider replacing it.")
            ))
        } else if let a = avg(weekAgo), let b = avg(lastDay), a - b > 0.25 {
            out.append(.init(
                id: "battery-trend", severity: .info,
                title: JL("البطارية دا تضعف", "Battery getting weaker"),
                explanation: String(format: JL("معدلها وهي واكفة نزل من %.2f إلى %.2f فولت خلال أسبوع.", "Its resting average fell from %.2f to %.2f V in a week."), a, b),
                nextStep: JL("راقبها، وإذا كملت تنزل افحصها قبل الشتا.", "Keep an eye on it; test it if it keeps dropping.")
            ))
        }
        let crank = samples.filter { $0.v > 6 && $0.v < 10.5 && $0.t > now - 7 * 86400 }
        if crank.count >= 2 {
            out.append(.init(
                id: "battery-crank", severity: .attention,
                title: JL("الفولتية تنزل كلش وقت السلف", "Deep voltage dips when starting"),
                explanation: JL("نزلت تحت 10.5 فولت \(crank.count) مرات بهالأسبوع.", "Dropped below 10.5 V \(crank.count) times this week."),
                nextStep: JL("علامة بطارية ضعيفة أو أطراف وسخة.", "Sign of a weak battery or dirty terminals.")
            ))
        }
    }

    // MARK: - fuel

    private static func fuel(_ id: String, _ s: VehicleState, _ out: inout [AIInsight]) {
        let care = CarCareStore.shared
        if s.fuelLevelValid && s.fuelLevelPercent > 0 {
            let liters = Double(s.fuelLevelPercent) / 100 * care.tankLiters
            let range = liters / care.consumptionOrDefault(id) * 100
            if s.fuelLevelPercent <= 12 {
                out.append(.init(
                    id: "fuel-low", severity: s.fuelLevelPercent <= 6 ? .critical : .attention,
                    title: JL("البانزين قليل", "Fuel is low"),
                    explanation: String(format: JL("باقي %d%% (%.0f لتر)، يكفي تقريباً %.0f كم.", "%d%% left (%.0f L), about %.0f km."), s.fuelLevelPercent, liters, range),
                    nextStep: String(format: JL("التعبئة الكاملة تكلف تقريباً %@.", "A full tank costs about %@."), CarCareFormat.money((care.tankLiters - liters) * care.pricePerLiter))
                ))
            }
        }
        if let c = care.measuredConsumption(id) ?? (care.manualConsumption > 0 ? care.manualConsumption : nil) {
            if c > 15.5 {
                out.append(.init(
                    id: "fuel-high-use", severity: .attention,
                    title: JL("صرف البانزين عالي", "High fuel use"),
                    explanation: String(format: JL("الصرف %.1f لتر لكل 100 كم. الطبيعي لجورني بالمدينة 11–14.", "Using %.1f L/100 km. A Journey in town is usually 11–14."), c),
                    nextStep: JL("افحص هوا التايرات وفلتر الهوا والبواجي، وقلل التسلنسر الطويل.", "Check tyre pressure, air filter and plugs, and cut long idling.")
                ))
            } else {
                out.append(.init(
                    id: "fuel-use", severity: .info,
                    title: JL("صرف البانزين", "Fuel use"),
                    explanation: String(format: JL("معدلك %.1f لتر لكل 100 كم، يعني الكيلومتر يكلفك %@.", "You average %.1f L/100 km, so each km costs %@."), c, CarCareFormat.money(c / 100 * care.pricePerLiter)),
                    nextStep: JL("الرقم يتحدث بعد كل تعبئة.", "Updated after every refuel.")
                ))
            }
        }
        let cal = Calendar.current
        let monthStart = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
        let prevStart = cal.date(byAdding: .month, value: -1, to: monthStart) ?? monthStart
        let entries = care.fuel(id)
        let thisMonth = entries.filter { $0.date >= monthStart }.reduce(0) { $0 + $1.cost }
        let lastMonth = entries.filter { $0.date >= prevStart && $0.date < monthStart }.reduce(0) { $0 + $1.cost }
        if thisMonth > 0 && lastMonth > 0 && thisMonth > lastMonth * 1.3 {
            out.append(.init(
                id: "fuel-month", severity: .info,
                title: JL("صرفت على البانزين أكثر من الشهر الفات", "Fuel spend up on last month"),
                explanation: JL("هالشهر \(CarCareFormat.money(thisMonth)) مقابل \(CarCareFormat.money(lastMonth)) الشهر الفات.", "This month \(CarCareFormat.money(thisMonth)) vs \(CarCareFormat.money(lastMonth)) last month."),
                nextStep: JL("شوف الإحصائيات بصفحة سيارتي حتى تعرف وين راحت المسافة.", "See Stats in My car for where the distance went.")
            ))
        }
    }

    // MARK: - maintenance

    private static func maintenance(_ id: String, _ out: inout [AIInsight]) {
        let care = CarCareStore.shared
        guard care.odometer(id) != nil else {
            out.append(.init(
                id: "odo-missing", severity: .info,
                title: JL("اكتب عداد السيارة", "Enter the odometer"),
                explanation: JL("بدون قراءة العداد ما أكدر أحسب مواعيد الدهن والفلاتر بالكيلومتر.", "Without the odometer, service by distance can't be tracked."),
                nextStep: JL("من سيارتي ← الصيانة اكتب الرقم مرة وحدة.", "In My car → Service, enter it once.")
            ))
            return
        }
        let items = care.maintenance(id).map { ($0, care.usage(id, $0)) }
        let due = items.filter { $0.1.fraction >= 1 }
        let soon = items.filter { $0.1.fraction >= 0.85 && $0.1.fraction < 1 }
        if !due.isEmpty {
            out.append(.init(
                id: "service-due", severity: .attention,
                title: JL("صيانة فات موعدها", "Service overdue"),
                explanation: due.map { CarCareStore.maintenanceTitle($0.0.id) }.joined(separator: JL("، ", ", ")),
                nextStep: JL("بعد ما تسويها دوس «سويتها هسه» بصفحة الصيانة.", "After doing it, tap \"Done now\" in Service.")
            ))
        }
        if !soon.isEmpty {
            out.append(.init(
                id: "service-soon", severity: .info,
                title: JL("صيانة قريبة", "Service coming up"),
                explanation: soon.map { item -> String in
                    let name = CarCareStore.maintenanceTitle(item.0.id)
                    if let km = item.1.kmLeft { return name + String(format: JL(" (باقي %.0f كم)", " (%.0f km left)"), km) }
                    return name
                }.joined(separator: JL("، ", ", ")),
                nextStep: JL("رتبها ويه الصيانة الجاية حتى توفر.", "Bundle it with your next visit.")
            ))
        }
    }

    // MARK: - driving

    private static func driving(_ id: String, _ out: inout [AIInsight]) {
        let trips = TripStore.shared
        let now = Date()
        let weekPts = trips.allPoints(id).filter { $0.t > now.addingTimeInterval(-7 * 86400).timeIntervalSince1970 }
        let week = trips.analyse(weekPts).trips
        guard !week.isEmpty else { return }
        let short = week.filter { $0.distance < 3000 }.count
        if week.count >= 6 && Double(short) / Double(week.count) >= 0.6 {
            out.append(.init(
                id: "short-trips", severity: .info,
                title: JL("أغلب مشاويرك قصيرة", "Mostly short trips"),
                explanation: JL("\(short) من \(week.count) مشوار بهالأسبوع أقل من 3 كم. المحرك ما يلحك يحمى والبطارية ما تلحك تنشحن.", "\(short) of \(week.count) trips this week were under 3 km. The engine and battery never fully warm up or recharge."),
                nextStep: JL("مشوار أطول (20 دقيقة) مرة بالأسبوع يفيد البطارية والمحرك.", "A longer 20-minute drive once a week helps both.")
            ))
        }
        if let top = week.map(\.maxSpeed).max(), top >= 140 {
            out.append(.init(
                id: "top-speed", severity: .info,
                title: JL("سرعة عالية بهالأسبوع", "High speed this week"),
                explanation: String(format: JL("أعلى سرعة سجلتها %.0f كم/س.", "Top speed recorded %.0f km/h."), top),
                nextStep: JL("فوك 120 الصرف يزيد بشكل واضح.", "Above 120 fuel use rises sharply.")
            ))
        }
    }

    // MARK: - fault codes

    private static func codes(_ s: VehicleState, _ out: inout [AIInsight]) {
        let all = s.diagnosticCodes + s.pendingCodes + s.permanentCodes
        var seen = Set<String>()
        for code in all where seen.insert(code).inserted {
            let e = TroubleCodeDictionary.describe(code)
            let sev: AIInsight.Severity = e.severity == .urgent ? .critical : (e.severity == .check ? .attention : .info)
            out.append(.init(id: "dtc-\(code)", severity: sev, title: "\(code) · \(e.title)", explanation: e.advice,
                             nextStep: JL("التفاصيل بصفحة OBD ← الأعطال.", "Details in OBD → Faults.")))
        }
    }

    private static func avg(_ list: [BatterySample]) -> Double? {
        list.isEmpty ? nil : list.reduce(0) { $0 + $1.v } / Double(list.count)
    }
}
