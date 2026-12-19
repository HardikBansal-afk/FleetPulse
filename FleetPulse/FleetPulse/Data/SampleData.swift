import Foundation
import SwiftData
import UIKit

@MainActor
enum SampleData {

    // MARK: Public API

    /// Deletes vehicles, crew, trips, logs, expenses and documents. Leaves the Organization in place.
    static func deleteFleetData(_ context: ModelContext) {
        deleteAll(VitalScoreRecord.self, in: context)
        deleteAll(SafetyHold.self, in: context)
        deleteAll(VehicleFault.self, in: context)
        deleteAll(InspectionRecord.self, in: context)
        deleteAll(MaintenanceSchedule.self, in: context)
        deleteAll(FuelRecord.self, in: context)
        deleteAll(OdometerReading.self, in: context)
        deleteAll(FleetDocument.self, in: context)
        deleteAll(Expense.self, in: context)
        deleteAll(MaintenanceLog.self, in: context)
        deleteAll(Trip.self, in: context)
        deleteAll(Vehicle.self, in: context)
        deleteAll(CrewMember.self, in: context)
    }

    static let modelTypes: [any PersistentModel.Type] = [
        Organization.self, Vehicle.self, CrewMember.self, Trip.self,
        MaintenanceLog.self, Expense.self, FleetDocument.self,
        OdometerReading.self, FuelRecord.self, MaintenanceSchedule.self, InspectionRecord.self,
        VehicleFault.self, SafetyHold.self, VitalScoreRecord.self
    ]

    /// In-memory container with the demo truck fleet but no company, for screen previews.
    static var previewContainer: ModelContainer {
        let container = emptyPreviewContainer
        seed(container.mainContext)
        return container
    }

    /// In-memory container with nothing in it, so a preview starts at sign-up like a fresh install.
    static var emptyPreviewContainer: ModelContainer {
        try! ModelContainer(
            for: Schema(modelTypes),
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
    }

    /// In-memory demo for guests: a sample company and fleet, discarded when the guest leaves.
    static func makeGuestContainer() -> ModelContainer {
        let container = emptyPreviewContainer
        let context = container.mainContext
        let organization = Organization(
            name: "Sample Logistics (Demo)",
            businessType: .truckRental,
            ownerName: "Guest",
            email: "guest@example.com",
            phone: "0000000000",
            city: "Dehradun",
            hasCompletedOnboarding: true
        )
        organization.isUsingDemoData = true
        organization.state = "Uttarakhand"
        context.insert(organization)
        seed(context, businessType: .truckRental)
        return container
    }

    // MARK: Helpers

    private static func deleteAll<T: PersistentModel>(_ type: T.Type, in context: ModelContext) {
        if let items = try? context.fetch(FetchDescriptor<T>()) {
            items.forEach { context.delete($0) }
        }
    }

    private static func day(_ offset: Int, hour: Int = 9) -> Date {
        let calendar = Calendar.current
        let base = calendar.date(byAdding: .day, value: offset, to: .now) ?? .now
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: base) ?? base
    }

    // MARK: Seed

    /// Inserts a demo fleet shaped for the business type: matching vehicle types, realistic fares
    /// and costs, sample documents in each vault, trips, expenses and maintenance history.
    static func seed(_ context: ModelContext, businessType: OrganizationType = .truckRental) {
        let profile = DemoProfile.profile(for: businessType)

        // ---- Vehicles (five slots; each slot keeps the same story across business types) ----
        let registrations = ["UK07 CA 4521", "UK08 CB 7712", "HR55 AD 9034", "UP14 BT 3321", "DL1L AB 6650"]
        let odometers: [Double] = [48_210, 92_400, 215_600, 301_000, 61_200]
        let insuranceDays = [210, 12, 140, 260, 300]
        let fitnessDays = [320, 180, 95, -5, 240]
        let statuses: [VehicleStatus] = [.readyForTrip, .onTrip, .underMaintenance, .readyForTrip, .readyForTrip]

        let fleet: [Vehicle] = profile.vehicles.indices.map { index in
            let spec = profile.vehicles[index]
            return Vehicle(
                registrationNumber: registrations[index], vehicleType: spec.type, makeModel: spec.makeModel,
                payloadCapacityTons: spec.payloadTons, fuelType: spec.fuel, odometerKm: odometers[index],
                insuranceExpiry: day(insuranceDays[index]), fitnessExpiry: day(fitnessDays[index]),
                status: statuses[index], seatingCapacity: spec.seats
            )
        }
        // Slot names come from the original truck demo and are just labels here.
        let ace = fleet[0], eicher = fleet[1], prima = fleet[2], trailer = fleet[3], reefer = fleet[4]
        fleet.forEach { context.insert($0) }

        // Link demo vehicles to the catalog where the model is clearly the same one.
        for vehicle in fleet {
            if let match = VehicleCatalog.match(in: vehicle.makeModel, fuel: vehicle.fuelType, minimumScore: 3) {
                vehicle.brand = match.brand
                vehicle.modelName = match.model
                vehicle.catalogID = match.id
                vehicle.specs = match.specs
            } else {
                let words = vehicle.makeModel.split(separator: " ")
                vehicle.brand = words.first.map(String.init) ?? ""
                vehicle.modelName = words.dropFirst().joined(separator: " ")
            }
        }

        // Sample papers so the document vault isn't empty. Clearly watermarked as samples.
        let pucDays = [150, 75, 200, 120, 25]
        for (index, vehicle) in fleet.enumerated() {
            let reg = vehicle.registrationNumber
            addDemoDocument(.registrationCertificate, number: "RC\(70_100 + index * 37)",
                            expiry: nil, detail: reg, to: vehicle, in: context)
            addDemoDocument(.insurance, number: "POL/2026/\(48_210 + index * 731)",
                            expiry: vehicle.insuranceExpiry, detail: reg, to: vehicle, in: context)
            addDemoDocument(.fitness, number: nil,
                            expiry: vehicle.fitnessExpiry, detail: reg, to: vehicle, in: context)
            if vehicle.fuelType != .electric {
                addDemoDocument(.pollution, number: "PUC\(77_400 + index * 19)",
                                expiry: day(pucDays[index]), detail: reg, to: vehicle, in: context)
            }
        }

        // ---- Crew ----
        let ramesh = CrewMember(
            name: "Ramesh Negi", role: .driver, age: 42, phone: "9810012345", experienceYears: 18,
            licenseNumber: "UK07 20080012345", licenseClass: profile.licenceClass, licenseExpiry: day(540),
            dailyAllowanceRate: 900, isAvailable: true
        )
        let suresh = CrewMember(
            name: "Suresh Rawat", role: .driver, age: 36, phone: "9897011122", experienceYears: 12,
            licenseNumber: "UK08 20120045678", licenseClass: profile.licenceClass, licenseExpiry: day(25),
            dailyAllowanceRate: 850, isAvailable: false
        )
        let imran = CrewMember(
            name: "Imran Khan", role: .driver, age: 31, phone: "9719033344", experienceYears: 8,
            licenseNumber: "UP14 20160098765", licenseClass: profile.licenceClass, licenseExpiry: day(400),
            dailyAllowanceRate: 800, isAvailable: false
        )
        let vikram = CrewMember(
            name: "Vikram Thakur", role: .driver, age: 45, phone: "9412055566", experienceYears: 22,
            licenseNumber: "HR55 20010011223", licenseClass: profile.licenceClass, licenseExpiry: day(310),
            dailyAllowanceRate: 950, isAvailable: false
        )
        let anil = CrewMember(
            name: "Anil Joshi", role: .driver, age: 52, phone: "9368077788", experienceYears: 28,
            licenseNumber: "UK07 19980034567", licenseClass: profile.licenceClass, licenseExpiry: day(-9),
            dailyAllowanceRate: 950, isAvailable: true
        )
        let deepak = CrewMember(
            name: "Deepak Kumar", role: .helper, age: 26, phone: "9627099900",
            experienceYears: 4, dailyAllowanceRate: 500, isAvailable: false
        )
        let mohit = CrewMember(
            name: "Mohit Bisht", role: .helper, age: 23, phone: "9758011223",
            experienceYears: 2, dailyAllowanceRate: 450, isAvailable: true
        )
        let crew = [ramesh, suresh, imran, vikram, anil, deepak, mohit]
        crew.forEach { context.insert($0) }

        for driver in crew where driver.role == .driver {
            addDemoDocument(.drivingLicense, number: driver.licenseNumber, expiry: driver.licenseExpiry,
                            detail: driver.name, to: driver, in: context)
        }

        /// Scales a truck-demo amount for this business type, rounded to ₹10.
        func scaled(_ amount: Double, _ factor: Double) -> Double {
            (amount * factor / 10).rounded() * 10
        }

        // ---- Builders ----
        @discardableResult
        func makeTrip(
            _ code: String, from origin: String, to destination: String, km: Double,
            type: VehicleType, startOffset: Int, durationDays: Int, revenue: Double,
            status: TripStatus, vehicle: Vehicle, drivers: [CrewMember], helper: CrewMember? = nil,
            notes: String = ""
        ) -> Trip {
            let trip = Trip(
                tripCode: code, origin: origin, destination: destination, distanceKm: km,
                requiredVehicleType: type, startDate: day(startOffset),
                endDate: status == .completed ? day(startOffset + durationDays) : nil,
                freightRevenue: revenue, status: status, notes: notes
            )
            context.insert(trip)
            trip.assignedVehicle = vehicle
            trip.assignedDrivers = drivers
            trip.assignedHelper = helper
            return trip
        }

        func addExpense(
            _ trip: Trip, _ category: ExpenseCategory, _ amount: Double, on date: Date,
            approved: Bool = true, by name: String?, notes: String = ""
        ) {
            let expense = Expense(
                date: date, category: category, amount: amount, notes: notes,
                isApproved: approved, loggedByDriverName: name
            )
            context.insert(expense)
            expense.trip = trip
            expense.vehicle = trip.assignedVehicle
        }

        /// Fuel, toll and allowance bills for a finished trip.
        func addStandardExpenses(_ trip: Trip, fuelPerKm: Double, tollPerKm: Double, days: Int) {
            let lead = trip.assignedDrivers.first?.name
            addExpense(trip, .fuel, (trip.distanceKm * fuelPerKm).rounded(), on: trip.startDate, by: lead, notes: "Fuel fill-up")
            addExpense(trip, .toll, (trip.distanceKm * tollPerKm).rounded(), on: trip.startDate, by: lead, notes: "Highway tolls")
            let allowance = trip.allCrew.reduce(0) { $0 + $1.dailyAllowanceRate } * Double(max(days, 1))
            addExpense(trip, .driverAllowance, allowance, on: trip.startDate, by: lead, notes: "\(max(days, 1))-day crew allowance")
        }

        // ---- Completed trips (spread over ~5 months) ----
        struct Spec {
            let code: String
            let from: String
            let to: String
            let km: Double
            let startOffset: Int
            let days: Int
            let revenue: Double
            let vehicle: Vehicle
            let drivers: [CrewMember]
            let helper: CrewMember?
            let fuelPerKm: Double
            let tollPerKm: Double
        }

        let completed: [Spec] = [
            Spec(code: "FP-1001", from: "Dehradun", to: "Delhi", km: 255, startOffset: -150, days: 1, revenue: 14_500, vehicle: ace, drivers: [ramesh], helper: nil, fuelPerKm: 7, tollPerKm: 1.0),
            Spec(code: "FP-1002", from: "Delhi", to: "Ludhiana", km: 315, startOffset: -140, days: 2, revenue: 38_000, vehicle: eicher, drivers: [suresh, imran], helper: deepak, fuelPerKm: 12, tollPerKm: 2.2),
            Spec(code: "FP-1003", from: "Delhi", to: "Jaipur", km: 280, startOffset: -125, days: 2, revenue: 52_000, vehicle: prima, drivers: [ramesh], helper: mohit, fuelPerKm: 22, tollPerKm: 3.5),
            Spec(code: "FP-1004", from: "Haridwar", to: "Lucknow", km: 520, startOffset: -110, days: 3, revenue: 98_000, vehicle: trailer, drivers: [vikram, anil], helper: nil, fuelPerKm: 26, tollPerKm: 4.0),
            Spec(code: "FP-1005", from: "Delhi", to: "Dehradun", km: 300, startOffset: -95, days: 2, revenue: 41_000, vehicle: reefer, drivers: [vikram], helper: mohit, fuelPerKm: 16, tollPerKm: 2.5),
            Spec(code: "FP-1006", from: "Dehradun", to: "Chandigarh", km: 170, startOffset: -80, days: 1, revenue: 11_800, vehicle: ace, drivers: [ramesh], helper: nil, fuelPerKm: 7, tollPerKm: 1.0),
            Spec(code: "FP-1007", from: "Delhi", to: "Kanpur", km: 480, startOffset: -62, days: 3, revenue: 76_000, vehicle: prima, drivers: [anil, ramesh], helper: deepak, fuelPerKm: 22, tollPerKm: 3.5),
            Spec(code: "FP-1008", from: "Jaipur", to: "Ahmedabad", km: 660, startOffset: -48, days: 3, revenue: 64_000, vehicle: eicher, drivers: [suresh, imran], helper: nil, fuelPerKm: 12, tollPerKm: 2.2),
            Spec(code: "FP-1009", from: "Ludhiana", to: "Delhi", km: 315, startOffset: -35, days: 2, revenue: 47_000, vehicle: reefer, drivers: [vikram], helper: mohit, fuelPerKm: 16, tollPerKm: 2.5),
            Spec(code: "FP-1010", from: "Lucknow", to: "Haridwar", km: 520, startOffset: -22, days: 3, revenue: 91_000, vehicle: trailer, drivers: [vikram, anil], helper: nil, fuelPerKm: 26, tollPerKm: 4.0),
            Spec(code: "FP-1011", from: "Dehradun", to: "Delhi", km: 255, startOffset: -12, days: 1, revenue: 15_200, vehicle: ace, drivers: [ramesh], helper: nil, fuelPerKm: 7, tollPerKm: 1.0)
        ]
        for spec in completed {
            let trip = makeTrip(
                spec.code, from: spec.from, to: spec.to, km: spec.km, type: spec.vehicle.vehicleType,
                startOffset: spec.startOffset, durationDays: spec.days, revenue: scaled(spec.revenue, profile.revenueScale),
                status: .completed, vehicle: spec.vehicle, drivers: spec.drivers,
                helper: profile.usesHelpers ? spec.helper : nil
            )
            addStandardExpenses(
                trip,
                fuelPerKm: spec.fuelPerKm * profile.costScale,
                tollPerKm: spec.tollPerKm * profile.costScale,
                days: spec.days
            )
        }

        // ---- Ongoing trip ----
        let ongoing = makeTrip(
            "FP-1012", from: "Delhi", to: "Jaipur", km: 280, type: eicher.vehicleType, startOffset: -1,
            durationDays: 0, revenue: scaled(46_000, profile.revenueScale), status: .ongoing, vehicle: eicher,
            drivers: [suresh, imran], helper: profile.usesHelpers ? deepak : nil,
            notes: profile.ongoingNote
        )
        addExpense(ongoing, .fuel, scaled(3_360, profile.costScale), on: day(-1, hour: 11), by: "Suresh Rawat", notes: "Filled at Manesar")
        addExpense(ongoing, .toll, scaled(790, profile.costScale), on: day(-1, hour: 13), by: "Imran Khan", notes: "Kherki Daula and Shahjahanpur")
        addExpense(ongoing, .loadingUnloading, 1_200, on: day(0, hour: 8), approved: false, by: "Suresh Rawat", notes: profile.pendingBillNote)

        // ---- Booked trip ----
        makeTrip(
            "FP-1013", from: "Delhi", to: "Dehradun", km: 300, type: reefer.vehicleType, startOffset: 2,
            durationDays: 0, revenue: scaled(43_500, profile.revenueScale), status: .booked, vehicle: reefer, drivers: [vikram],
            notes: profile.bookedNote
        )

        // ---- Maintenance logs ----
        func addLog(
            _ vehicle: Vehicle, _ type: ServiceType, daysAgo: Int, odometer: Double, cost: Double,
            vendor: String, notes: String, nextDue: Int? = nil
        ) {
            let log = MaintenanceLog(
                date: day(-daysAgo), serviceType: type, descriptionText: notes,
                odometerAtService: odometer, cost: scaled(cost, profile.costScale), vendorName: vendor,
                nextServiceDueDate: nextDue.map { day($0) }
            )
            context.insert(log)
            log.vehicle = vehicle
        }

        addLog(ace, .scheduledService, daysAgo: 70, odometer: 44_000, cost: 4_500,
               vendor: "Dehradun Motors (Authorised Service)", notes: "Oil, filters and brake inspection", nextDue: 20)
        addLog(eicher, .tireBattery, daysAgo: 55, odometer: 88_200, cost: 28_500,
               vendor: "MRF Tyre Zone", notes: "Replaced two rear tyres and battery", nextDue: 300)
        addLog(eicher, .scheduledService, daysAgo: 20, odometer: 91_900, cost: 9_800,
               vendor: "Highway Service Centre, Delhi", notes: "Periodic service and coolant top-up", nextDue: 70)
        addLog(prima, .scheduledService, daysAgo: 100, odometer: 205_000, cost: 18_500,
               vendor: "Gurugram Auto Works", notes: "Engine service and gearbox oil change", nextDue: -10)
        addLog(prima, .repair, daysAgo: 4, odometer: 215_500, cost: 64_000,
               vendor: "Sharma Motors", notes: "Clutch assembly replacement, work in progress", nextDue: nil)
        addLog(trailer, .compliance, daysAgo: 200, odometer: 262_000, cost: 7_500,
               vendor: "RTO Ghaziabad", notes: "Fitness certificate renewal and fees", nextDue: -5)
        addLog(trailer, .tireBattery, daysAgo: 75, odometer: 289_500, cost: 41_000,
               vendor: "JK Tyre Hub", notes: "Four tyres replaced", nextDue: 200)
        addLog(reefer, .repair, daysAgo: 90, odometer: 55_000, cost: 22_000,
               vendor: "CoolAir Services", notes: "AC compressor overhaul", nextDue: nil)
        addLog(reefer, .scheduledService, daysAgo: 40, odometer: 59_800, cost: 12_500,
               vendor: "Delhi Auto Care", notes: "Periodic service and AC check", nextDue: 50)

        seedHealth(fleet: fleet, context: context)

        try? context.save()
    }
    // MARK: Demo documents

    private static func addDemoDocument(
        _ kind: DocumentKind, number: String?, expiry: Date?, detail: String,
        to vehicle: Vehicle, in context: ModelContext
    ) {
        let document = makeDemoDocument(kind, number: number, expiry: expiry, detail: detail)
        context.insert(document)
        document.vehicle = vehicle
    }

    private static func addDemoDocument(
        _ kind: DocumentKind, number: String?, expiry: Date?, detail: String,
        to member: CrewMember, in context: ModelContext
    ) {
        let document = makeDemoDocument(kind, number: number, expiry: expiry, detail: detail)
        context.insert(document)
        document.crewMember = member
    }

    private static func makeDemoDocument(_ kind: DocumentKind, number: String?, expiry: Date?, detail: String) -> FleetDocument {
        var lines = [detail]
        if let number { lines.append(number) }
        if let expiry { lines.append("Valid till \(expiry.shortDate)") }
        return FleetDocument(
            kind: kind,
            documentNumber: number,
            expiryDate: expiry,
            fileType: .image,
            fileData: sampleDocumentImage(title: kind.title, lines: lines)
        )
    }

    /// A plain placeholder "scan", watermarked so it can't be mistaken for a real document.
    private static func sampleDocumentImage(title: String, lines: [String]) -> Data {
        let size = CGSize(width: 900, height: 560)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.18, green: 0.33, blue: 0.70, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: size.width, height: 96))

            (title as NSString).draw(
                at: CGPoint(x: 40, y: 26),
                withAttributes: [.font: UIFont.boldSystemFont(ofSize: 40), .foregroundColor: UIColor.white]
            )
            for (index, line) in lines.enumerated() {
                (line as NSString).draw(
                    at: CGPoint(x: 40, y: 150 + CGFloat(index) * 52),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 32), .foregroundColor: UIColor.darkGray]
                )
            }
            ("SAMPLE DOCUMENT · DEMO DATA ONLY" as NSString).draw(
                at: CGPoint(x: 40, y: 470),
                withAttributes: [.font: UIFont.boldSystemFont(ofSize: 34), .foregroundColor: UIColor.systemRed]
            )
        }
        return image.jpegData(compressionQuality: 0.7) ?? Data()
    }
}

// MARK: - Demo profiles

/// Shapes the demo fleet for each business type so a taxi company doesn't get trucks.
struct DemoProfile {
    struct DemoVehicle {
        let type: VehicleType
        let makeModel: String
        var payloadTons: Double = 0
        var seats: Int? = nil
        let fuel: FuelType
    }

    /// Exactly five, matching the demo's vehicle slots.
    let vehicles: [DemoVehicle]
    /// Multipliers applied to the truck demo's fares and running costs.
    let revenueScale: Double
    let costScale: Double
    let usesHelpers: Bool
    let licenceClass: LicenseClass
    let ongoingNote: String
    let bookedNote: String
    let pendingBillNote: String

    static func profile(for type: OrganizationType) -> DemoProfile {
        switch type {
        case .truckRental, .mixed:
            return DemoProfile(
                vehicles: [
                    DemoVehicle(type: .miniTruck, makeModel: "Tata Ace Gold", payloadTons: 0.75, fuel: .diesel),
                    DemoVehicle(type: .lcv, makeModel: "Eicher Pro 2049", payloadTons: 3.5, fuel: .diesel),
                    DemoVehicle(type: .hcv, makeModel: "Tata Prima 4028.S", payloadTons: 28, fuel: .diesel),
                    DemoVehicle(type: .trailer, makeModel: "Ashok Leyland 3718 Trailer", payloadTons: 32, fuel: .diesel),
                    DemoVehicle(type: .reefer, makeModel: "Mahindra Furio 14 Reefer", payloadTons: 7, fuel: .diesel)
                ],
                revenueScale: 1, costScale: 1, usesHelpers: true, licenceClass: .hmv,
                ongoingNote: "Electronics consignment. Delivery window closes 6 PM tomorrow. Call consignee 30 min before arrival.",
                bookedNote: "Dairy products. Maintain 2–4°C throughout.",
                pendingBillNote: "Extra labour at warehouse"
            )
        case .taxi:
            return DemoProfile(
                vehicles: [
                    DemoVehicle(type: .hatchback, makeModel: "Maruti Suzuki Swift", seats: 4, fuel: .petrol),
                    DemoVehicle(type: .sedan, makeModel: "Maruti Suzuki Dzire", seats: 4, fuel: .cng),
                    DemoVehicle(type: .muv, makeModel: "Toyota Innova Crysta", seats: 6, fuel: .diesel),
                    DemoVehicle(type: .suv, makeModel: "Mahindra XUV700", seats: 6, fuel: .diesel),
                    DemoVehicle(type: .sedan, makeModel: "Tata Tigor EV", seats: 4, fuel: .electric)
                ],
                revenueScale: 0.12, costScale: 0.3, usesHelpers: false, licenceClass: .lmv,
                ongoingNote: "Outstation trip for a corporate client. Return pickup at 6 PM tomorrow.",
                bookedNote: "Family pickup. Carry a name board; 30 minutes free waiting.",
                pendingBillNote: "Hotel parking"
            )
        case .carRental:
            return DemoProfile(
                vehicles: [
                    DemoVehicle(type: .hatchback, makeModel: "Maruti Suzuki Baleno", seats: 4, fuel: .petrol),
                    DemoVehicle(type: .sedan, makeModel: "Honda City", seats: 4, fuel: .petrol),
                    DemoVehicle(type: .suv, makeModel: "Hyundai Creta", seats: 4, fuel: .diesel),
                    DemoVehicle(type: .muv, makeModel: "Maruti Suzuki Ertiga", seats: 6, fuel: .cng),
                    DemoVehicle(type: .luxury, makeModel: "Mercedes-Benz C-Class", seats: 4, fuel: .petrol)
                ],
                revenueScale: 0.1, costScale: 0.3, usesHelpers: false, licenceClass: .lmv,
                ongoingNote: "Weekend rental. Check fuel level and take photos at return.",
                bookedNote: "Wedding booking. Wash and decorate the car before pickup.",
                pendingBillNote: "Car wash before handover"
            )
        case .busOperator:
            return DemoProfile(
                vehicles: [
                    DemoVehicle(type: .tempoTraveller, makeModel: "Force Traveller 3350", seats: 12, fuel: .diesel),
                    DemoVehicle(type: .miniBus, makeModel: "Tata Starbus 26", seats: 26, fuel: .diesel),
                    DemoVehicle(type: .seaterBus, makeModel: "Ashok Leyland Viking", seats: 40, fuel: .diesel),
                    DemoVehicle(type: .sleeperBus, makeModel: "Volvo 9600 Sleeper", seats: 30, fuel: .diesel),
                    DemoVehicle(type: .seaterBus, makeModel: "Eicher Skyline Pro", seats: 41, fuel: .diesel)
                ],
                revenueScale: 0.6, costScale: 0.9, usesHelpers: true, licenceClass: .hmv,
                ongoingNote: "Group tour, 22 passengers. Breakfast halt at Neemrana.",
                bookedNote: "School excursion charter. Report at pickup by 6 AM.",
                pendingBillNote: "Luggage loading at hotel"
            )
        case .lastMileDelivery:
            return DemoProfile(
                vehicles: [
                    DemoVehicle(type: .cargoTwoWheeler, makeModel: "Hero Electric NYX", payloadTons: 0.15, fuel: .electric),
                    DemoVehicle(type: .cargoThreeWheeler, makeModel: "Mahindra Treo Zor", payloadTons: 0.55, fuel: .electric),
                    DemoVehicle(type: .cargoThreeWheeler, makeModel: "Piaggio Ape Xtra LDX", payloadTons: 0.6, fuel: .cng),
                    DemoVehicle(type: .miniTruck, makeModel: "Tata Ace Gold", payloadTons: 0.75, fuel: .diesel),
                    DemoVehicle(type: .lcv, makeModel: "Mahindra Bolero Pickup", payloadTons: 1.7, fuel: .diesel)
                ],
                revenueScale: 0.15, costScale: 0.35, usesHelpers: true, licenceClass: .lmv,
                ongoingNote: "E-commerce parcels, 42 drops. Collect COD and upload proof of delivery.",
                bookedNote: "Grocery restock run. Keep perishables shaded.",
                pendingBillNote: "Extra loading help at hub"
            )
        }
    }
}

// MARK: - Demo mode

/// Starting and leaving demo mode for a signed-up company.
enum DemoMode {
    /// Replaces the fleet with demo data shaped for the company's business type.
    static func start(for organization: Organization, in context: ModelContext) {
        SampleData.deleteFleetData(context)
        try? context.save()
        SampleData.seed(context, businessType: organization.businessType)
        organization.isUsingDemoData = true
        organization.hasCompletedOnboarding = true
        try? context.save()
    }

    /// Deletes the demo data and sends the owner back through setup to add their real fleet.
    static func exit(for organization: Organization, in context: ModelContext) {
        SampleData.deleteFleetData(context)
        organization.isUsingDemoData = false
        organization.hasCompletedOnboarding = false
        try? context.save()
    }
}
