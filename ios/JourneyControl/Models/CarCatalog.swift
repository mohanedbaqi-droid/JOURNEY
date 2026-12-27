// Cars sold in Iraq, for the add-car screen. A "shape" is one front design.
// Generated from car-photos/generations.txt.
struct CarCatalogModel: Identifiable, Hashable {
    let key: String
    let brand: String, brandAr: String
    let model: String, modelAr: String
    let shapes: [ClosedRange<Int>]
    var id: String { key }

    var years: [Int] { shapes.flatMap { Array($0) }.sorted(by: >) }

    /// Which drawing belongs to a model year, e.g. "toyota-lc_2012-2015".
    func shapeKey(_ year: Int) -> String {
        guard let r = shapes.first(where: { $0.contains(year) }) else { return "" }
        return "\(key)_\(r.lowerBound)-\(r.upperBound)"
    }
}

enum CarCatalog {
    static let models: [CarCatalogModel] = [
        .init(key: "toyota-lc", brand: "Toyota", brandAr: "تويوتا", model: "Land Cruiser", modelAr: "لاندكروزر", shapes: [2005...2007, 2008...2011, 2012...2015, 2016...2021, 2022...2025]),
        .init(key: "toyota-lc79", brand: "Toyota", brandAr: "تويوتا", model: "Land Cruiser 70", modelAr: "لاندكروزر شاص", shapes: [2007...2022, 2023...2025]),
        .init(key: "toyota-prado", brand: "Toyota", brandAr: "تويوتا", model: "Prado", modelAr: "برادو", shapes: [2005...2009, 2010...2013, 2014...2017, 2018...2023, 2024...2025]),
        .init(key: "toyota-hilux", brand: "Toyota", brandAr: "تويوتا", model: "Hilux", modelAr: "هايلكس", shapes: [2005...2011, 2012...2015, 2016...2020, 2021...2025]),
        .init(key: "toyota-corolla", brand: "Toyota", brandAr: "تويوتا", model: "Corolla", modelAr: "كورولا", shapes: [2005...2007, 2008...2013, 2014...2016, 2017...2019, 2020...2025]),
        .init(key: "toyota-camry", brand: "Toyota", brandAr: "تويوتا", model: "Camry", modelAr: "كامري", shapes: [2007...2011, 2012...2014, 2015...2017, 2018...2020, 2021...2024, 2025...2025]),
        .init(key: "toyota-yaris", brand: "Toyota", brandAr: "تويوتا", model: "Yaris", modelAr: "يارس", shapes: [2006...2013, 2014...2017, 2018...2025]),
        .init(key: "toyota-avalon", brand: "Toyota", brandAr: "تويوتا", model: "Avalon", modelAr: "أفالون", shapes: [2005...2012, 2013...2018, 2019...2022]),
        .init(key: "toyota-rav4", brand: "Toyota", brandAr: "تويوتا", model: "RAV4", modelAr: "راف فور", shapes: [2006...2012, 2013...2018, 2019...2025]),
        .init(key: "toyota-highlander", brand: "Toyota", brandAr: "تويوتا", model: "Highlander", modelAr: "هايلاندر", shapes: [2008...2013, 2014...2019, 2020...2025]),
        .init(key: "toyota-fortuner", brand: "Toyota", brandAr: "تويوتا", model: "Fortuner", modelAr: "فورتشنر", shapes: [2005...2015, 2016...2020, 2021...2025]),
        .init(key: "toyota-fj", brand: "Toyota", brandAr: "تويوتا", model: "FJ Cruiser", modelAr: "اف جي كروزر", shapes: [2007...2022]),
        .init(key: "hyundai-elantra", brand: "Hyundai", brandAr: "هيونداي", model: "Elantra", modelAr: "النترا", shapes: [2007...2010, 2011...2016, 2017...2018, 2019...2020, 2021...2023, 2024...2025]),
        .init(key: "hyundai-accent", brand: "Hyundai", brandAr: "هيونداي", model: "Accent", modelAr: "أكسنت", shapes: [2006...2011, 2012...2017, 2018...2022, 2023...2025]),
        .init(key: "hyundai-sonata", brand: "Hyundai", brandAr: "هيونداي", model: "Sonata", modelAr: "سوناتا", shapes: [2005...2009, 2010...2014, 2015...2017, 2018...2019, 2020...2023, 2024...2025]),
        .init(key: "hyundai-santafe", brand: "Hyundai", brandAr: "هيونداي", model: "Santa Fe", modelAr: "سنتافي", shapes: [2007...2012, 2013...2018, 2019...2020, 2021...2023, 2024...2025]),
        .init(key: "hyundai-tucson", brand: "Hyundai", brandAr: "هيونداي", model: "Tucson", modelAr: "توسان", shapes: [2005...2009, 2010...2015, 2016...2020, 2021...2024, 2025...2025]),
        .init(key: "hyundai-azera", brand: "Hyundai", brandAr: "هيونداي", model: "Azera", modelAr: "أزيرا", shapes: [2006...2011, 2012...2017, 2018...2022]),
        .init(key: "hyundai-creta", brand: "Hyundai", brandAr: "هيونداي", model: "Creta", modelAr: "كريتا", shapes: [2015...2019, 2020...2025]),
        .init(key: "hyundai-kona", brand: "Hyundai", brandAr: "هيونداي", model: "Kona", modelAr: "كونا", shapes: [2018...2023, 2024...2025]),
        .init(key: "hyundai-palisade", brand: "Hyundai", brandAr: "هيونداي", model: "Palisade", modelAr: "باليسيد", shapes: [2019...2022, 2023...2025]),
        .init(key: "hyundai-starex", brand: "Hyundai", brandAr: "هيونداي", model: "Starex", modelAr: "ستاركس", shapes: [2008...2020, 2022...2025]),
        .init(key: "kia-cerato", brand: "Kia", brandAr: "كيا", model: "Cerato", modelAr: "سيراتو", shapes: [2005...2008, 2009...2012, 2013...2018, 2019...2021, 2022...2025]),
        .init(key: "kia-rio", brand: "Kia", brandAr: "كيا", model: "Rio", modelAr: "ريو", shapes: [2006...2011, 2012...2016, 2017...2023]),
        .init(key: "kia-optima", brand: "Kia", brandAr: "كيا", model: "Optima", modelAr: "أوبتيما", shapes: [2008...2010, 2011...2015, 2016...2020, 2021...2025]),
        .init(key: "kia-sportage", brand: "Kia", brandAr: "كيا", model: "Sportage", modelAr: "سبورتاج", shapes: [2005...2010, 2011...2015, 2016...2021, 2022...2025]),
        .init(key: "kia-sorento", brand: "Kia", brandAr: "كيا", model: "Sorento", modelAr: "سورينتو", shapes: [2005...2009, 2010...2014, 2015...2020, 2021...2025]),
        .init(key: "kia-picanto", brand: "Kia", brandAr: "كيا", model: "Picanto", modelAr: "بيكانتو", shapes: [2005...2011, 2012...2017, 2018...2025]),
        .init(key: "kia-cadenza", brand: "Kia", brandAr: "كيا", model: "Cadenza", modelAr: "كادينزا", shapes: [2011...2016, 2017...2021]),
        .init(key: "kia-carnival", brand: "Kia", brandAr: "كيا", model: "Carnival", modelAr: "كارنفال", shapes: [2006...2014, 2015...2020, 2021...2025]),
        .init(key: "kia-mohave", brand: "Kia", brandAr: "كيا", model: "Mohave", modelAr: "موهافي", shapes: [2008...2019, 2020...2024]),
        .init(key: "kia-soul", brand: "Kia", brandAr: "كيا", model: "Soul", modelAr: "سول", shapes: [2009...2013, 2014...2019, 2020...2025]),
        .init(key: "kia-bongo", brand: "Kia", brandAr: "كيا", model: "Bongo", modelAr: "بنكو حمل", shapes: [2004...2011, 2012...2025]),
        .init(key: "kia-seltos", brand: "Kia", brandAr: "كيا", model: "Seltos", modelAr: "سيلتوس", shapes: [2020...2025]),
        .init(key: "kia-sonet", brand: "Kia", brandAr: "كيا", model: "Sonet", modelAr: "سونيت", shapes: [2021...2025]),
        .init(key: "kia-pegas", brand: "Kia", brandAr: "كيا", model: "Pegas", modelAr: "بيغاس", shapes: [2018...2025]),
        .init(key: "kia-telluride", brand: "Kia", brandAr: "كيا", model: "Telluride", modelAr: "تيلورايد", shapes: [2020...2025]),
        .init(key: "kia-k8", brand: "Kia", brandAr: "كيا", model: "K8", modelAr: "K8", shapes: [2022...2025]),
        .init(key: "nissan-sunny", brand: "Nissan", brandAr: "نيسان", model: "Sunny", modelAr: "صني", shapes: [2005...2011, 2012...2013, 2014...2025]),
        .init(key: "nissan-sentra", brand: "Nissan", brandAr: "نيسان", model: "Sentra", modelAr: "سنترا", shapes: [2007...2012, 2013...2019, 2020...2025]),
        .init(key: "nissan-altima", brand: "Nissan", brandAr: "نيسان", model: "Altima", modelAr: "التيما", shapes: [2007...2012, 2013...2018, 2019...2025]),
        .init(key: "nissan-patrol", brand: "Nissan", brandAr: "نيسان", model: "Patrol", modelAr: "باترول", shapes: [2005...2009, 2010...2013, 2014...2019, 2020...2024, 2025...2025]),
        .init(key: "nissan-xtrail", brand: "Nissan", brandAr: "نيسان", model: "X-Trail", modelAr: "اكس تريل", shapes: [2008...2013, 2014...2021, 2022...2025]),
        .init(key: "nissan-frontier", brand: "Nissan", brandAr: "نيسان", model: "Frontier / Navara", modelAr: "فرونتير / نافارا", shapes: [2005...2014, 2015...2020, 2021...2025]),
        .init(key: "nissan-magnite", brand: "Nissan", brandAr: "نيسان", model: "Magnite", modelAr: "ماجنايت", shapes: [2021...2025]),
        .init(key: "chevrolet-tahoe", brand: "Chevrolet", brandAr: "شفروليه", model: "Tahoe", modelAr: "تاهو", shapes: [2007...2014, 2015...2020, 2021...2024, 2025...2025]),
        .init(key: "chevrolet-suburban", brand: "Chevrolet", brandAr: "شفروليه", model: "Suburban", modelAr: "سوبربان", shapes: [2007...2014, 2015...2020, 2021...2025]),
        .init(key: "chevrolet-silverado", brand: "Chevrolet", brandAr: "شفروليه", model: "Silverado", modelAr: "سلفرادو", shapes: [2007...2013, 2014...2018, 2019...2021, 2022...2025]),
        .init(key: "chevrolet-camaro", brand: "Chevrolet", brandAr: "شفروليه", model: "Camaro", modelAr: "كمارو", shapes: [2010...2015, 2016...2024]),
        .init(key: "chevrolet-malibu", brand: "Chevrolet", brandAr: "شفروليه", model: "Malibu", modelAr: "ماليبو", shapes: [2008...2012, 2013...2015, 2016...2024]),
        .init(key: "chevrolet-cruze", brand: "Chevrolet", brandAr: "شفروليه", model: "Cruze", modelAr: "كروز", shapes: [2009...2015, 2016...2019]),
        .init(key: "chevrolet-traverse", brand: "Chevrolet", brandAr: "شفروليه", model: "Traverse", modelAr: "ترافرس", shapes: [2009...2017, 2018...2023, 2024...2025]),
        .init(key: "chevrolet-equinox", brand: "Chevrolet", brandAr: "شفروليه", model: "Equinox", modelAr: "إكوينوكس", shapes: [2005...2009, 2010...2017, 2018...2021, 2022...2024, 2025...2025]),
        .init(key: "chevrolet-captiva", brand: "Chevrolet", brandAr: "شفروليه", model: "Captiva", modelAr: "كابتيفا", shapes: [2007...2017, 2019...2025]),
        .init(key: "chevrolet-optra", brand: "Chevrolet", brandAr: "شفروليه", model: "Optra", modelAr: "أوبترا", shapes: [2005...2013]),
        .init(key: "chevrolet-aveo", brand: "Chevrolet", brandAr: "شفروليه", model: "Aveo", modelAr: "أفيو", shapes: [2005...2011, 2012...2017]),
        .init(key: "gmc-yukon", brand: "GMC", brandAr: "جي ام سي", model: "Yukon", modelAr: "يوكن", shapes: [2007...2014, 2015...2020, 2021...2024, 2025...2025]),
        .init(key: "gmc-sierra", brand: "GMC", brandAr: "جي ام سي", model: "Sierra", modelAr: "سييرا", shapes: [2007...2013, 2014...2018, 2019...2021, 2022...2025]),
        .init(key: "gmc-acadia", brand: "GMC", brandAr: "جي ام سي", model: "Acadia", modelAr: "أكاديا", shapes: [2007...2016, 2017...2023, 2024...2025]),
        .init(key: "gmc-terrain", brand: "GMC", brandAr: "جي ام سي", model: "Terrain", modelAr: "تيرين", shapes: [2010...2017, 2018...2025]),
        .init(key: "dodge-charger", brand: "Dodge", brandAr: "دودج", model: "Charger", modelAr: "تشارجر", shapes: [2006...2010, 2011...2014, 2015...2023]),
        .init(key: "dodge-challenger", brand: "Dodge", brandAr: "دودج", model: "Challenger", modelAr: "تشالنجر", shapes: [2008...2023]),
        .init(key: "dodge-durango", brand: "Dodge", brandAr: "دودج", model: "Durango", modelAr: "دورانجو", shapes: [2011...2013, 2014...2025]),
        .init(key: "dodge-journey", brand: "Dodge", brandAr: "دودج", model: "Journey", modelAr: "جورني", shapes: [2009...2020]),
        .init(key: "dodge-ram", brand: "Dodge", brandAr: "دودج", model: "Ram 1500", modelAr: "رام 1500", shapes: [2009...2012, 2013...2018, 2019...2024, 2025...2025]),
        .init(key: "jeep-grandcherokee", brand: "Jeep", brandAr: "جيب", model: "Grand Cherokee", modelAr: "جراند شيروكي", shapes: [2005...2010, 2011...2013, 2014...2021, 2022...2025]),
        .init(key: "jeep-cherokee", brand: "Jeep", brandAr: "جيب", model: "Cherokee", modelAr: "شيروكي", shapes: [2014...2018, 2019...2023]),
        .init(key: "jeep-wrangler", brand: "Jeep", brandAr: "جيب", model: "Wrangler", modelAr: "رانجلر", shapes: [2007...2017, 2018...2025]),
        .init(key: "jeep-compass", brand: "Jeep", brandAr: "جيب", model: "Compass", modelAr: "كومباس", shapes: [2007...2016, 2017...2025]),
        .init(key: "jeep-gladiator", brand: "Jeep", brandAr: "جيب", model: "Gladiator", modelAr: "جلادياتور", shapes: [2020...2025]),
        .init(key: "ford-f150", brand: "Ford", brandAr: "فورد", model: "F-150", modelAr: "F150", shapes: [2009...2014, 2015...2020, 2021...2025]),
        .init(key: "ford-explorer", brand: "Ford", brandAr: "فورد", model: "Explorer", modelAr: "اكسبلورر", shapes: [2011...2019, 2020...2025]),
        .init(key: "mitsubishi-l200", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "L200", modelAr: "L200", shapes: [2006...2014, 2015...2018, 2019...2023, 2024...2025]),
        .init(key: "mitsubishi-pajero", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "Pajero", modelAr: "باجيرو", shapes: [2005...2006, 2007...2014, 2015...2021]),
        .init(key: "mitsubishi-pajerosport", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "Pajero Sport", modelAr: "مونتيرو سبورت", shapes: [2009...2015, 2016...2019, 2020...2025]),
        .init(key: "mitsubishi-outlander", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "Outlander", modelAr: "اوتلاندر", shapes: [2007...2012, 2013...2015, 2016...2021, 2022...2025]),
        .init(key: "mitsubishi-asx", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "ASX", modelAr: "ASX", shapes: [2011...2019, 2020...2024]),
        .init(key: "mitsubishi-eclipsecross", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "Eclipse Cross", modelAr: "اكليبس كروس", shapes: [2018...2020, 2021...2025]),
        .init(key: "mitsubishi-xpander", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "Xpander", modelAr: "اكسباندر", shapes: [2018...2021, 2022...2025]),
        .init(key: "mitsubishi-lancer", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "Lancer", modelAr: "لانسر", shapes: [2008...2017]),
        .init(key: "mitsubishi-galant", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "Galant", modelAr: "كالانت", shapes: [2005...2012]),
        .init(key: "mitsubishi-attrage", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "Attrage", modelAr: "اتراج", shapes: [2014...2019, 2020...2025]),
        .init(key: "mitsubishi-mirage", brand: "Mitsubishi", brandAr: "ميتسوبيشي", model: "Mirage", modelAr: "ميراج", shapes: [2013...2020, 2021...2025]),
        .init(key: "isuzu-dmax", brand: "Isuzu", brandAr: "ايسوزو", model: "D-Max", modelAr: "ديماكس", shapes: [2012...2019, 2020...2025]),
        .init(key: "greatwall-wingle", brand: "Great Wall", brandAr: "جريت وول", model: "Wingle", modelAr: "وينجل", shapes: [2011...2025]),
        .init(key: "byd-f3", brand: "BYD", brandAr: "بي واي دي", model: "F3", modelAr: "F3", shapes: [2006...2021]),
        .init(key: "byd-qinplus", brand: "BYD", brandAr: "بي واي دي", model: "Qin Plus", modelAr: "Qin Plus", shapes: [2021...2025]),
        .init(key: "byd-han", brand: "BYD", brandAr: "بي واي دي", model: "Han", modelAr: "Han", shapes: [2020...2025]),
        .init(key: "byd-seal", brand: "BYD", brandAr: "بي واي دي", model: "Seal", modelAr: "Seal", shapes: [2023...2025]),
        .init(key: "byd-dolphin", brand: "BYD", brandAr: "بي واي دي", model: "Dolphin", modelAr: "Dolphin", shapes: [2022...2025]),
        .init(key: "byd-songplus", brand: "BYD", brandAr: "بي واي دي", model: "Song Plus", modelAr: "Song Plus", shapes: [2021...2025]),
        .init(key: "byd-atto3", brand: "BYD", brandAr: "بي واي دي", model: "Atto 3", modelAr: "Atto 3", shapes: [2022...2025]),
        .init(key: "byd-tang", brand: "BYD", brandAr: "بي واي دي", model: "Tang", modelAr: "Tang", shapes: [2019...2025]),
        .init(key: "byd-shark", brand: "BYD", brandAr: "بي واي دي", model: "Shark", modelAr: "Shark", shapes: [2024...2025]),
        .init(key: "haval-h6", brand: "Haval", brandAr: "هافال", model: "H6", modelAr: "H6", shapes: [2012...2016, 2017...2020, 2021...2025]),
        .init(key: "haval-jolion", brand: "Haval", brandAr: "هافال", model: "Jolion", modelAr: "جوليان", shapes: [2021...2025]),
        .init(key: "haval-h9", brand: "Haval", brandAr: "هافال", model: "H9", modelAr: "H9", shapes: [2015...2023, 2024...2025]),
        .init(key: "haval-dargo", brand: "Haval", brandAr: "هافال", model: "Dargo", modelAr: "دارجو", shapes: [2021...2025]),
        .init(key: "jetour-x70", brand: "Jetour", brandAr: "جيتور", model: "X70", modelAr: "X70", shapes: [2019...2023, 2024...2025]),
        .init(key: "jetour-x90", brand: "Jetour", brandAr: "جيتور", model: "X90", modelAr: "X90", shapes: [2020...2025]),
        .init(key: "jetour-dashing", brand: "Jetour", brandAr: "جيتور", model: "Dashing", modelAr: "داشنج", shapes: [2023...2025]),
        .init(key: "jetour-t2", brand: "Jetour", brandAr: "جيتور", model: "T2", modelAr: "T2", shapes: [2024...2025]),
        .init(key: "chery-tiggo", brand: "Chery", brandAr: "شيري", model: "Tiggo 7", modelAr: "تيجو 7", shapes: [2019...2025]),
        .init(key: "chery-tiggo8", brand: "Chery", brandAr: "شيري", model: "Tiggo 8", modelAr: "تيجو 8", shapes: [2019...2025]),
        .init(key: "changan-cs", brand: "Changan", brandAr: "شانجان", model: "CS75", modelAr: "CS75", shapes: [2018...2025]),
        .init(key: "mg-5", brand: "MG", brandAr: "ام جي", model: "5", modelAr: "5", shapes: [2021...2025]),
        .init(key: "mg-zs", brand: "MG", brandAr: "ام جي", model: "ZS", modelAr: "ZS", shapes: [2018...2025]),
        .init(key: "saipa-pride", brand: "Saipa", brandAr: "سايبا", model: "131", modelAr: "131", shapes: [2005...2020]),
        .init(key: "saipa-tiba", brand: "Saipa", brandAr: "سايبا", model: "Tiba", modelAr: "تيبا", shapes: [2010...2022]),
        .init(key: "peugeot-pars", brand: "Peugeot", brandAr: "بيجو", model: "Pars", modelAr: "بارس", shapes: [2005...2024]),
        .init(key: "ikco-samand", brand: "IKCO", brandAr: "ايران خودرو", model: "Samand", modelAr: "سمند", shapes: [2005...2024]),
    ]

    /// One entry per brand, in list order.
    static var brands: [CarCatalogModel] {
        var seen = Set<String>()
        return models.filter { seen.insert($0.brand).inserted }
    }
}
