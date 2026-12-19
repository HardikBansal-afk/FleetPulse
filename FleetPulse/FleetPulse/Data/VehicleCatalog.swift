import Foundation

/// A built-in, offline list of popular Indian fleet vehicles.
///
/// Each figure comes from the maker's page or a published spec sheet (see `sourceURL`), checked in
/// December 2026. Figures vary by variant, body and year, so the form always lets the owner edit
/// them. A maker's periodic service interval is filled in only where a source states one; everything
/// else starts from FleetPulse's suggested intervals, marked "Suggested" so the owner confirms them
/// against the service manual.
///
/// To add a model, append a `CatalogModel` with its source. Don't add figures without a source.
nonisolated struct CatalogModel: Identifiable, Hashable, Sendable {
    let id: String
    let brand: String
    let model: String
    let vehicleType: VehicleType
    let fuel: FuelType
    let specs: VehicleSpecs

    var displayName: String { "\(brand) \(model)" }

    /// One-line summary for pickers.
    var summary: String {
        var parts: [String] = [fuel.rawValue]
        if let payload = specs.payloadKg { parts.append("\(payload.formatted()) kg payload") }
        if let seats = specs.seats { parts.append("\(seats) + driver") }
        if let cc = specs.displacementCC { parts.append("\(cc.formatted()) cc") }
        if let battery = specs.batteryKWh { parts.append("\(battery.formatted()) kWh") }
        return parts.joined(separator: " · ")
    }

    static func == (lhs: CatalogModel, rhs: CatalogModel) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

nonisolated enum VehicleCatalog {
    static var brands: [String] {
        Array(Set(models.map(\.brand))).sorted()
    }

    static func models(for brand: String) -> [CatalogModel] {
        models.filter { $0.brand == brand }.sorted { $0.model < $1.model }
    }

    static func model(id: String?) -> CatalogModel? {
        guard let id else { return nil }
        return models.first { $0.id == id }
    }

    /// Best catalog match for free text (e.g. from a scanned RC), or nil.
    /// `minimumScore` is how many brand/model words must appear.
    static func match(in text: String, fuel: FuelType? = nil, minimumScore: Int = 2) -> CatalogModel? {
        let haystack = text.lowercased()
        var candidates = models.filter {
            haystack.contains($0.brand.lowercased().components(separatedBy: " ").first ?? "")
        }
        if let fuel, candidates.contains(where: { $0.fuel == fuel }) {
            candidates = candidates.filter { $0.fuel == fuel }
        }
        guard let best = candidates.max(by: { score($0, haystack) < score($1, haystack) }),
              score(best, haystack) >= minimumScore
        else { return nil }
        return best
    }

    private static func score(_ model: CatalogModel, _ haystack: String) -> Int {
        let words = (model.brand + " " + model.model).lowercased().split(separator: " ")
        return words.filter { haystack.contains($0) }.count
    }

    // MARK: Data

    private static let maruti = "Maruti Suzuki"

    static let models: [CatalogModel] = [
        // Tata Motors — small commercial vehicles
        CatalogModel(
            id: "tata-ace-gold-diesel", brand: "Tata", model: "Ace Gold Diesel",
            vehicleType: .miniTruck, fuel: .diesel,
            specs: VehicleSpecs(
                engine: "2-cylinder DI", displacementCC: 702, powerHP: 20, torqueNm: 45,
                gvwKg: 1675, payloadKg: 750, fuelTankLitres: 30,
                sourceTitle: "Tata Motors small trucks", sourceURL: "https://smalltrucks.tatamotors.com/ace-diesel",
                origin: .catalog
            )
        ),
        CatalogModel(
            id: "tata-ace-gold-petrol", brand: "Tata", model: "Ace Gold Petrol",
            vehicleType: .miniTruck, fuel: .petrol,
            specs: VehicleSpecs(
                engine: "Multi-point fuel injection petrol", displacementCC: 694, powerHP: 24, torqueNm: 55,
                gvwKg: 1510, payloadKg: 710, fuelTankLitres: 26,
                sourceTitle: "DriveSpark — Tata Ace Gold", sourceURL: "https://www.drivespark.com/trucks/tata/ace-gold/",
                origin: .catalog
            )
        ),
        CatalogModel(
            id: "tata-intra-v30", brand: "Tata", model: "Intra V30",
            vehicleType: .lcv, fuel: .diesel,
            specs: VehicleSpecs(
                engine: "1.5L DI, 4-cylinder", displacementCC: 1496, powerHP: 70, torqueNm: 140,
                gvwKg: 2565, payloadKg: 1300, fuelTankLitres: 35,
                sourceTitle: "Tata Motors — Intra V30", sourceURL: "https://intra.tatamotors.com/autoexpo-product.aspx",
                origin: .catalog
            )
        ),
        CatalogModel(
            id: "tata-xpres-t-ev", brand: "Tata", model: "Xpres-T EV (21.5 kWh)",
            vehicleType: .sedan, fuel: .electric,
            specs: VehicleSpecs(
                seats: 4, batteryKWh: 21.5, rangeKm: 213,
                sourceTitle: "Autocar Professional", sourceURL: "https://www.autocarpro.in/news-national/tata-motors-launches-xprest-ev-for-fleet-buyers-at-rs-954-000-80044",
                origin: .catalog
            )
        ),

        // Mahindra
        CatalogModel(
            id: "mahindra-bolero-maxx-pikup-hd-2", brand: "Mahindra", model: "Bolero Maxx Pik-Up HD 2.0L",
            vehicleType: .lcv, fuel: .diesel,
            specs: VehicleSpecs(
                engine: "m2Di, 4-cylinder", displacementCC: 2523, powerHP: 80, torqueNm: 220,
                gvwKg: 3895, payloadKg: 2000, fuelTankLitres: 60,
                sourceTitle: "TrucksDekho — Bolero Maxx Pik-Up HD", sourceURL: "https://trucks.cardekho.com/en/trucks/mahindra/bolero-maxx-pik-up-hd/specifications",
                origin: .catalog
            )
        ),
        CatalogModel(
            id: "mahindra-bolero-maxx-pikup-city-13", brand: "Mahindra", model: "Bolero Maxx Pik-Up City 1.3",
            vehicleType: .lcv, fuel: .diesel,
            specs: VehicleSpecs(
                engine: "m2Di, 4-cylinder", displacementCC: 2523, torqueNm: 200,
                gvwKg: 2825, payloadKg: 1300, fuelTankLitres: 45,
                sourceTitle: "TrucksDekho — Bolero Max Pik-Up City", sourceURL: "https://devtruck.cardekho.com/en/trucks/mahindra/bolero-max-pik-up-city/specifications",
                origin: .catalog
            )
        ),

        // Ashok Leyland
        CatalogModel(
            id: "ashok-leyland-dost-plus", brand: "Ashok Leyland", model: "Dost+",
            vehicleType: .lcv, fuel: .diesel,
            specs: VehicleSpecs(
                engine: "1.5L, 3-cylinder diesel", displacementCC: 1478, powerHP: 80, torqueNm: 190,
                gvwKg: 2805, payloadKg: 1500, fuelTankLitres: 40,
                sourceTitle: "Tractor Junction — Dost+ LS", sourceURL: "https://trucks.tractorjunction.com/en/ashok-leyland-truck/dost-ls/specifications",
                origin: .catalog
            )
        ),

        // Eicher
        CatalogModel(
            id: "eicher-pro-2049", brand: "Eicher", model: "Pro 2049",
            vehicleType: .lcv, fuel: .diesel,
            specs: VehicleSpecs(
                engine: "E366, 3-cylinder, 2 L CRS", displacementCC: 2000, powerHP: 100, torqueNm: 285,
                gvwKg: 4995, payloadKg: 2358, fuelTankLitres: 60,
                sourceTitle: "Eicher Trucks & Buses", sourceURL: "https://www.eichertrucksandbuses.com/light-medium-duty-trucks/sub-5-ton/pro-2049",
                origin: .catalog
            )
        ),

        // BharatBenz
        CatalogModel(
            id: "bharatbenz-1617r", brand: "BharatBenz", model: "1617R",
            vehicleType: .hcv, fuel: .diesel,
            specs: VehicleSpecs(
                engine: "4D34i, 4-cylinder", displacementCC: 3907, powerHP: 168, torqueNm: 520,
                gvwKg: 16200, payloadKg: 9750, fuelTankLitres: 215,
                sourceTitle: "BharatBenz — 1617R", sourceURL: "https://www.bharatbenz.com/trucks/mdt-specifications-1617r-72",
                origin: .catalog
            )
        ),

        // Maruti Suzuki — periodic service every 10,000 km or 12 months, whichever is earlier
        CatalogModel(
            id: "maruti-dzire-tour-s-petrol", brand: maruti, model: "Dzire Tour S (Petrol)",
            vehicleType: .sedan, fuel: .petrol,
            specs: VehicleSpecs(
                engine: "Z12E petrol", displacementCC: 1197, seats: 4, fuelTankLitres: 37,
                serviceIntervalKm: 10_000, serviceIntervalMonths: 12,
                serviceNote: "Maruti periodic maintenance: every 10,000 km or 12 months, whichever is earlier.",
                sourceTitle: "Maruti Suzuki Commercial — Dzire Tour S", sourceURL: "https://www.marutisuzukicommercial.com/dzire-tour-s",
                origin: .catalog
            )
        ),
        CatalogModel(
            id: "maruti-dzire-tour-s-cng", brand: maruti, model: "Dzire Tour S (CNG)",
            vehicleType: .sedan, fuel: .cng,
            specs: VehicleSpecs(
                engine: "Z12E petrol / CNG", displacementCC: 1197, seats: 4, fuelTankLitres: 37,
                cngCapacity: "55 L (water equivalent)",
                serviceIntervalKm: 10_000, serviceIntervalMonths: 12,
                serviceNote: "Maruti periodic maintenance: every 10,000 km or 12 months, whichever is earlier.",
                sourceTitle: "Maruti Suzuki Commercial — Dzire Tour S", sourceURL: "https://www.marutisuzukicommercial.com/dzire-tour-s",
                origin: .catalog
            )
        ),

        // Toyota
        CatalogModel(
            id: "toyota-innova-crysta", brand: "Toyota", model: "Innova Crysta 2.4 (7-seat)",
            vehicleType: .muv, fuel: .diesel,
            specs: VehicleSpecs(
                engine: "2.4L 4-cylinder diesel", displacementCC: 2393, powerHP: 150, torqueNm: 343,
                seats: 6, fuelTankLitres: 55,
                serviceIntervalKm: 10_000,
                serviceNote: "First service at 1,000 km, then every 10,000 km.",
                sourceTitle: "Autocar India — Innova Crysta", sourceURL: "https://www.autocarindia.com/cars/toyota/innova-crysta/specifications",
                origin: .catalog
            )
        ),

        // Force
        CatalogModel(
            id: "force-traveller-3350", brand: "Force", model: "Traveller 3350 (14 + D)",
            vehicleType: .tempoTraveller, fuel: .diesel,
            specs: VehicleSpecs(
                engine: "FM 2.6 CR ED", displacementCC: 2596, powerHP: 115, torqueNm: 350,
                gvwKg: 3965, seats: 14, fuelTankLitres: 70,
                sourceTitle: "BusesDekho — Force Traveller 3350", sourceURL: "https://buses.cardekho.com/buses/force/traveller-3350/specifications",
                origin: .catalog
            )
        ),

        // Bajaj
        CatalogModel(
            id: "bajaj-re-petrol", brand: "Bajaj", model: "RE (Petrol)",
            vehicleType: .autoRickshaw, fuel: .petrol,
            specs: VehicleSpecs(
                engine: "4-stroke air-cooled", displacementCC: 236, torqueNm: 19.2,
                gvwKg: 672, seats: 3, fuelTankLitres: 8,
                sourceTitle: "Bajaj Auto — RE", sourceURL: "https://bajajauto.com/three-wheelers/re/specifications",
                origin: .catalog
            )
        ),
        CatalogModel(
            id: "bajaj-re-cng", brand: "Bajaj", model: "RE (CNG)",
            vehicleType: .autoRickshaw, fuel: .cng,
            specs: VehicleSpecs(
                engine: "4-stroke", displacementCC: 236, gvwKg: 713, seats: 3,
                cngCapacity: "4 kg (30 L water equivalent)",
                sourceTitle: "TrucksBuses — Bajaj RE CNG", sourceURL: "https://www.trucksbuses.com/3-wheeler/passenger/bajaj-re-cng/specifications",
                origin: .catalog
            )
        )
    ]
}
