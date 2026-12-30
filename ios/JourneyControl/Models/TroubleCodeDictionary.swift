import Foundation

/// 2.4.130: meaning of OBD fault codes in plain words.
/// Common codes for the Dodge Journey (2.4 / 3.6) are listed one by one; any
/// other code gets the meaning of its system from the code's digits.
enum TroubleCodeDictionary {
    struct Entry {
        let code: String
        let title: String
        let advice: String
        let severity: Severity
    }
    enum Severity: Int { case info = 0, check = 1, urgent = 2 }

    static func describe(_ raw: String) -> Entry {
        let code = raw.trimmingCharacters(in: .whitespaces).uppercased()
        if let hit = Self.known[code] {
            return Entry(code: code, title: JL(hit.0, hit.1), advice: JL(hit.2, hit.3), severity: hit.4)
        }
        if code.hasPrefix("P030") {
            return Entry(code: code, title: JL("تقطيع (Misfire) بسلندر \(code.suffix(1))", "Misfire in cylinder \(code.suffix(1))"),
                         advice: JL("افحص البلكة والكويل لهذا السلندر. لا تسوق مسافات طويلة إذا اللمبة تفلش.", "Check the plug and coil of that cylinder. Avoid long drives if the lamp flashes."),
                         severity: .urgent)
        }
        // 2.4.245: the full list (DTC/dtc.json). P1 codes are the maker's own,
        // so the Dodge list is used only for a Dodge, Chrysler or Jeep.
        let english = list.g[code] ?? (chryslerCar() ? list.dodge[code] : nil)
        if let english {
            let own = list.ar[code]
            let title = JL(own?.first ?? "\(systemTitle(code)) — \(english)", english)
            let advice = own.flatMap { $0.count > 1 && !$0[1].isEmpty ? $0[1] : nil }
            return Entry(code: code, title: title,
                         advice: JL(advice ?? "اعرضه على الفحص حتى يحدد السبب بالضبط.", "Have it checked to find the exact cause."),
                         severity: .check)
        }
        return Entry(code: code, title: systemTitle(code), advice: JL("كود عام. اعرضه على الفحص حتى يحدد السبب بالضبط.", "General code. Have it checked to find the exact cause."), severity: .check)
    }

    private struct List: Decodable {
        var g: [String: String] = [:]
        var dodge: [String: String] = [:]
        var ar: [String: [String]] = [:]
    }

    private static let list: List = {
        guard let url = Bundle.main.url(forResource: "dtc", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode(List.self, from: data) else { return List() }
        return list
    }()

    private static func chryslerCar() -> Bool {
        let selected = UserDefaults.standard.string(forKey: "journey.selected-device.v1")
        let cars = CarProfiles.all
        let make = (cars.first { $0.id.uuidString == selected } ?? cars.first)?.make.lowercased() ?? ""
        return ["dodge", "chrysler", "jeep"].contains { make.contains($0) }
    }

    private static func systemTitle(_ code: String) -> String {
        guard code.count == 5, let letter = code.first else { return JL("كود غير معروف", "Unknown code") }
        let chars = Array(code)
        let maker = chars[1] != "0" && chars[1] != "2"
        let makerText = maker ? JL(" (خاص بالشركة)", " (manufacturer)") : ""
        switch letter {
        case "B": return JL("عطل بالبدي (أبواب، كراسي، أكياس هواء…)", "Body fault (doors, seats, airbags…)") + makerText
        case "C": return JL("عطل بالشاصي (ABS، ستيرن، تعليق…)", "Chassis fault (ABS, steering, suspension…)") + makerText
        case "U": return JL("عطل اتصال بين كمبيوترات السيارة", "Communication fault between vehicle modules") + makerText
        default: break
        }
        let system: String
        switch chars[2] {
        case "0", "1": system = JL("قياس الهواء والوقود", "Fuel and air metering")
        case "2": system = JL("دائرة البخاخات والوقود", "Fuel injector circuit")
        case "3": system = JL("الإشعال أو التوقيت", "Ignition or timing")
        case "4": system = JL("نظام العوادم والانبعاثات", "Emission controls")
        case "5": system = JL("السرعة والسلانسي (Idle)", "Speed and idle control")
        case "6": system = JL("كمبيوتر المحرك ودوائره", "Engine computer and circuits")
        case "7", "8", "9": system = JL("الگير (ناقل الحركة)", "Transmission")
        case "A", "B", "C": system = JL("نظام هايبرد", "Hybrid system")
        default: system = JL("المحرك", "Engine")
        }
        return JL("عطل بنظام: ", "Fault in: ") + system + makerText
    }

    // code: (Arabic title, English title, Arabic advice, English advice, severity)
    private static let known: [String: (String, String, String, String, Severity)] = [
        "P0016": ("توقيت الكرنك والكام غير متطابق", "Crank/cam position correlation", "غالباً سلسلة التايمن أو حساس الكام. افحصها قريباً.", "Often the timing chain or cam sensor. Check soon.", .urgent),
        "P0101": ("حساس الهواء MAF قراءته غير منطقية", "MAF sensor range/performance", "نظف أو بدّل حساس MAF وافحص فلتر الهواء.", "Clean or replace the MAF sensor and check the air filter.", .check),
        "P0106": ("حساس الضغط MAP قراءته غير منطقية", "MAP sensor range/performance", "افحص حساس MAP وخراطيم الفاكيوم.", "Check the MAP sensor and vacuum hoses.", .check),
        "P0107": ("حساس MAP فولتيته واطية", "MAP sensor low input", "افحص فيشة وأسلاك حساس MAP.", "Check the MAP sensor plug and wiring.", .check),
        "P0108": ("حساس MAP فولتيته عالية", "MAP sensor high input", "افحص فيشة وأسلاك حساس MAP.", "Check the MAP sensor plug and wiring.", .check),
        "P0112": ("حساس حرارة الهواء الداخل قراءته واطية", "Intake air temp sensor low", "افحص الحساس وأسلاكه.", "Check the sensor and its wiring.", .info),
        "P0113": ("حساس حرارة الهواء الداخل قراءته عالية", "Intake air temp sensor high", "غالباً فيشة مفصولة أو الحساس عاطل.", "Usually an unplugged connector or a bad sensor.", .info),
        "P0117": ("حساس حرارة الماي قراءته واطية", "Coolant temp sensor low", "افحص حساس حرارة الماي وأسلاكه.", "Check the coolant temp sensor and wiring.", .check),
        "P0118": ("حساس حرارة الماي قراءته عالية", "Coolant temp sensor high", "افحص حساس حرارة الماي وأسلاكه.", "Check the coolant temp sensor and wiring.", .check),
        "P0122": ("حساس دعسة البانزين (TPS) واطي", "Throttle position sensor low", "افحص بوابة الهواء وحساسها.", "Check the throttle body and its sensor.", .check),
        "P0123": ("حساس دعسة البانزين (TPS) عالي", "Throttle position sensor high", "افحص بوابة الهواء وحساسها.", "Check the throttle body and its sensor.", .check),
        "P0128": ("المحرك ما يوصل حرارته الطبيعية", "Coolant below thermostat temperature", "غالباً الثرموستات مفتوح وعاطل. بدّله.", "Usually a stuck-open thermostat. Replace it.", .check),
        "P0133": ("حساس الأوكسجين بطيء", "O2 sensor slow response", "بدّل حساس الأوكسجين الأمامي.", "Replace the upstream O2 sensor.", .check),
        "P0135": ("سخان حساس الأوكسجين الأمامي عاطل", "O2 sensor heater circuit (bank 1 sensor 1)", "بدّل حساس الأوكسجين الأمامي أو افحص فيوزه.", "Replace the upstream O2 sensor or check its fuse.", .check),
        "P0141": ("سخان حساس الأوكسجين الخلفي عاطل", "O2 sensor heater circuit (bank 1 sensor 2)", "بدّل حساس الأوكسجين الخلفي.", "Replace the downstream O2 sensor.", .check),
        "P0171": ("الخلطة فقيرة (هواء زايد)", "System too lean (bank 1)", "افحص تهريب الفاكيوم، فلتر البانزين، والبخاخات.", "Check for vacuum leaks, the fuel filter and injectors.", .check),
        "P0172": ("الخلطة غنية (بانزين زايد)", "System too rich (bank 1)", "افحص البخاخات وحساس الهواء وضغط البانزين.", "Check injectors, the air sensor and fuel pressure.", .check),
        "P0174": ("الخلطة فقيرة (الجهة الثانية)", "System too lean (bank 2)", "افحص تهريب الفاكيوم وضغط البانزين.", "Check for vacuum leaks and fuel pressure.", .check),
        "P0300": ("تقطيع عشوائي بأكثر من سلندر", "Random/multiple cylinder misfire", "افحص البلكات والكويلات والبانزين. لا تضغط على المحرك.", "Check plugs, coils and fuel. Go easy on the engine.", .urgent),
        "P0325": ("حساس الطرق (Knock) عاطل", "Knock sensor circuit", "افحص حساس الطرق وأسلاكه.", "Check the knock sensor and wiring.", .check),
        "P0335": ("حساس الكرنك عاطل", "Crankshaft position sensor circuit", "بدّله قريباً، ممكن السيارة تطفي أو ما تشتغل.", "Replace soon: the engine may stall or not start.", .urgent),
        "P0340": ("حساس الكام عاطل", "Camshaft position sensor circuit", "بدّله قريباً، ممكن السيارة ما تشتغل.", "Replace soon: the engine may not start.", .urgent),
        "P0401": ("تدفق EGR قليل", "EGR flow insufficient", "نظف أو بدّل صمام EGR.", "Clean or replace the EGR valve.", .check),
        "P0420": ("كفاءة الدبة (الكتلايزر) واطية", "Catalyst efficiency below threshold", "غالباً الدبة ضعفت أو حساس الأوكسجين الخلفي. مو عاجل.", "Usually a worn catalyst or rear O2 sensor. Not urgent.", .info),
        "P0430": ("كفاءة الدبة واطية (الجهة الثانية)", "Catalyst efficiency below threshold (bank 2)", "غالباً الدبة ضعفت. مو عاجل.", "Usually a worn catalyst. Not urgent.", .info),
        "P0440": ("عطل بنظام أبخرة البانزين EVAP", "EVAP system malfunction", "ابدأ بفحص غطاء الخزان وتأكد مسدود زين.", "Start by checking that the fuel cap is tight.", .info),
        "P0441": ("تدفق أبخرة البانزين غير صحيح", "EVAP incorrect purge flow", "افحص صمام الـ Purge.", "Check the purge valve.", .info),
        "P0442": ("تهريب صغير بأبخرة البانزين", "EVAP small leak detected", "تأكد من غطاء الخزان، وبعدين افحص خراطيم EVAP.", "Check the fuel cap, then the EVAP hoses.", .info),
        "P0455": ("تهريب كبير بأبخرة البانزين", "EVAP large leak detected", "غالباً غطاء الخزان مفتوح أو تالف.", "Usually a loose or damaged fuel cap.", .info),
        "P0456": ("تهريب صغير جداً بأبخرة البانزين", "EVAP very small leak", "شائع بالجورني. افحص غطاء الخزان وصمام الـ Purge.", "Common on the Journey. Check the fuel cap and purge valve.", .info),
        "P0457": ("غطاء خزان البانزين مفتوح", "EVAP leak: fuel cap loose/off", "سد غطاء الخزان زين، والكود يروح بعد كم رحلة.", "Tighten the fuel cap; the code clears after a few drives.", .info),
        "P0480": ("دائرة مروحة التبريد عاطلة", "Cooling fan relay circuit", "افحص المروحة وريليها. انتبه للحرارة.", "Check the fan and relay. Watch the temperature.", .urgent),
        "P0500": ("حساس السرعة عاطل", "Vehicle speed sensor", "افحص حساس السرعة وأسلاكه.", "Check the speed sensor and wiring.", .check),
        "P0505": ("نظام السلانسي (Idle) غير طبيعي", "Idle control system", "نظف بوابة الهواء.", "Clean the throttle body.", .check),
        "P0506": ("السلانسي أقل من الطبيعي", "Idle RPM lower than expected", "نظف بوابة الهواء وافحص تهريب الفاكيوم.", "Clean the throttle body and check for vacuum leaks.", .check),
        "P0507": ("السلانسي أعلى من الطبيعي", "Idle RPM higher than expected", "افحص تهريب الهواء ونظف بوابة الهواء.", "Check for air leaks and clean the throttle body.", .check),
        "P0562": ("فولتية الكهرباء واطية", "System voltage low", "افحص البطارية والدينمو.", "Check the battery and alternator.", .urgent),
        "P0563": ("فولتية الكهرباء عالية", "System voltage high", "افحص منظم الدينمو.", "Check the alternator regulator.", .urgent),
        "P0601": ("ذاكرة كمبيوتر المحرك عاطلة", "ECM memory checksum error", "يحتاج فحص كمبيوتر المحرك.", "The engine computer needs checking.", .urgent),
        "P0622": ("دائرة الدينمو عاطلة", "Generator field control circuit", "افحص الدينمو وفيشته. ممكن البطارية تفرغ.", "Check the alternator and its plug. The battery may drain.", .urgent),
        "P0627": ("دائرة ماطور البانزين عاطلة", "Fuel pump control circuit", "افحص ريلي وفيوز ماطور البانزين.", "Check the fuel pump relay and fuse.", .urgent),
        "P0700": ("عطل بالگير (كمبيوتر الگير سجل كود)", "Transmission control system fault", "اقرا أكواد كمبيوتر الگير بفحص كامل.", "Read the transmission module codes with a full scan.", .check),
        "P0730": ("نسبة الگير غير صحيحة", "Incorrect gear ratio", "افحص زيت الگير ومستواه.", "Check the transmission fluid level and condition.", .urgent),
        "P0740": ("دائرة القفل (Torque Converter) عاطلة", "Torque converter clutch circuit", "افحص زيت الگير والسولنويد.", "Check the transmission fluid and solenoid.", .check),
        "P0841": ("حساس ضغط زيت الگير", "Transmission fluid pressure sensor", "افحص مستوى زيت الگير.", "Check the transmission fluid level.", .check),
        "P0868": ("ضغط زيت الگير واطي", "Transmission fluid pressure low", "افحص مستوى زيت الگير فوراً.", "Check the transmission fluid level now.", .urgent),
        "P1281": ("المحرك بارد لفترة طويلة", "Engine cold too long", "غالباً الثرموستات. بدّله.", "Usually the thermostat. Replace it.", .check),
        "P1684": ("انقطعت كهرباء البطارية عن الكمبيوتر", "Battery disconnected", "طبيعي بعد فصل البطارية. امسحه.", "Normal after the battery was disconnected. Clear it.", .info),
        "P2096": ("الخلطة فقيرة بعد الدبة", "Post-catalyst fuel trim too lean", "افحص تهريب الإكزوز وحساس الأوكسجين.", "Check for exhaust leaks and the O2 sensor.", .info),
        "P2101": ("ماطور بوابة الهواء الإلكترونية عاطل", "Throttle actuator control motor", "نظف أو بدّل بوابة الهواء.", "Clean or replace the throttle body.", .urgent),
        "P2135": ("حساسات دعسة البانزين متعارضة", "Throttle position sensor correlation", "افحص بوابة الهواء وحساس الدعسة.", "Check the throttle body and pedal sensor.", .urgent),
        "P2181": ("أداء نظام التبريد غير طبيعي", "Cooling system performance", "افحص الثرموستات ومستوى الماي.", "Check the thermostat and coolant level.", .check),
        "U0100": ("انقطع الاتصال بكمبيوتر المحرك", "Lost communication with ECM", "افحص البطارية والأرضيات وفيشة الكمبيوتر.", "Check the battery, grounds and ECM plug.", .urgent),
        "U0101": ("انقطع الاتصال بكمبيوتر الگير", "Lost communication with TCM", "افحص فيشة وفيوز كمبيوتر الگير.", "Check the TCM plug and fuse.", .check),
        "U0121": ("انقطع الاتصال بكمبيوتر ABS", "Lost communication with ABS", "افحص فيوز وفيشة الـ ABS.", "Check the ABS fuse and plug.", .check),
        "U0140": ("انقطع الاتصال بكمبيوتر البدي BCM", "Lost communication with BCM", "افحص البطارية وفيوزات الـ BCM.", "Check the battery and BCM fuses.", .check),
        "U0155": ("انقطع الاتصال بالعدادات", "Lost communication with instrument cluster", "افحص فيشة العدادات.", "Check the instrument cluster plug.", .check),
    ]
}
