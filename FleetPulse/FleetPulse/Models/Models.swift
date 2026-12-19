import Foundation
import SwiftData

// MARK: - Enumerations

nonisolated enum VehicleType: String, Codable, CaseIterable, Identifiable {
    // Goods carriers (raw values unchanged so existing stores keep decoding)
    case miniTruck = "Mini Truck"
    case lcv = "LCV"
    case hcv = "HCV"
    case trailer = "Trailer"
    case reefer = "Reefer"
    case tanker = "Tanker"

    // Last-mile cargo
    case cargoTwoWheeler = "Cargo Two-Wheeler"
    case cargoThreeWheeler = "Cargo Three-Wheeler"

    // Passenger cars
    case autoRickshaw = "Auto Rickshaw"
    case hatchback = "Hatchback"
    case sedan = "Sedan"
    case suv = "SUV"
    case muv = "MUV / MPV"
    case luxury = "Luxury"

    // Buses
    case tempoTraveller = "Tempo Traveller"
    case miniBus = "Mini Bus"
    case seaterBus = "Seater Bus"
    case sleeperBus = "Sleeper Bus"

    var id: String { rawValue }

    /// Passenger vehicles are sized in seats; goods vehicles in tons of payload.
    var carriesPassengers: Bool {
        switch self {
        case .autoRickshaw, .hatchback, .sedan, .suv, .muv, .luxury,
             .tempoTraveller, .miniBus, .seaterBus, .sleeperBus:
            true
        case .miniTruck, .lcv, .hcv, .trailer, .reefer, .tanker,
             .cargoTwoWheeler, .cargoThreeWheeler:
            false
        }
    }

    var symbol: String {
        switch self {
        // Plain, common SF Symbols. `VehicleIcon` adds a badge (snowflake, drop, bed…) where two
        // types share a symbol, so use it wherever a vehicle is shown on its own.
        case .miniTruck, .lcv, .reefer, .cargoThreeWheeler: "box.truck.fill"
        case .hcv, .trailer, .tanker: "truck.box.fill"
        case .cargoTwoWheeler: "scooter"
        case .autoRickshaw, .hatchback: "car.fill"
        case .sedan, .luxury: "car.side.fill"
        case .suv, .muv: "suv.side.fill"
        case .tempoTraveller, .miniBus: "bus.fill"
        case .seaterBus, .sleeperBus: "bus.doubledecker.fill"
        }
    }

    /// Goods, car or bus — used to group pickers and colour icons.
    var familyTitle: String {
        switch self {
        case .miniTruck, .lcv, .hcv, .trailer, .reefer, .tanker, .cargoTwoWheeler, .cargoThreeWheeler: "Goods"
        case .autoRickshaw, .hatchback, .sedan, .suv, .muv, .luxury: "Cars & Autos"
        case .tempoTraveller, .miniBus, .seaterBus, .sleeperBus: "Buses"
        }
    }
}

nonisolated enum FuelType: String, Codable, CaseIterable, Identifiable {
    case diesel = "Diesel"
    case petrol = "Petrol"
    case cng = "CNG"
    case electric = "Electric"
    case hybrid = "Hybrid"

    var id: String { rawValue }
}

nonisolated enum VehicleStatus: String, Codable, CaseIterable, Identifiable {
    case readyForTrip
    case onTrip
    case underMaintenance
    case inactive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .readyForTrip: "Ready for Trip"
        case .onTrip: "On Trip"
        case .underMaintenance: "Under Maintenance"
        case .inactive: "Inactive"
        }
    }

    var symbol: String {
        switch self {
        case .readyForTrip: "checkmark.circle.fill"
        case .onTrip: "location.fill"
        case .underMaintenance: "wrench.and.screwdriver.fill"
        case .inactive: "pause.circle.fill"
        }
    }
}

nonisolated enum TripStatus: String, Codable, CaseIterable, Identifiable {
    case booked
    case ongoing
    case completed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .booked: "Booked"
        case .ongoing: "Ongoing"
        case .completed: "Completed"
        }
    }

    var symbol: String {
        switch self {
        case .booked: "calendar.badge.clock"
        case .ongoing: "arrow.triangle.turn.up.right.circle.fill"
        case .completed: "flag.checkered"
        }
    }
}

nonisolated enum CrewRole: String, Codable, CaseIterable, Identifiable {
    case driver
    case helper

    var id: String { rawValue }

    var title: String {
        switch self {
        case .driver: "Driver"
        case .helper: "Helper"
        }
    }

    var symbol: String {
        switch self {
        case .driver: "steeringwheel"
        case .helper: "figure.walk"
        }
    }
}

nonisolated enum LicenseClass: String, Codable, CaseIterable, Identifiable {
    case lmv = "LMV"
    case hmv = "HMV"

    var id: String { rawValue }
}

nonisolated enum ServiceType: String, Codable, CaseIterable, Identifiable {
    case scheduledService = "Scheduled Service"
    case repair = "Repair"
    case tireBattery = "Tire/Battery"
    case compliance = "Compliance"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .scheduledService: "calendar.badge.checkmark"
        case .repair: "wrench.and.screwdriver.fill"
        case .tireBattery: "gearshape.2.fill"
        case .compliance: "checkmark.seal.fill"
        }
    }
}

nonisolated enum ExpenseCategory: String, Codable, CaseIterable, Identifiable {
    case fuel
    case toll
    case driverAllowance
    case loadingUnloading
    case enRouteRepair
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fuel: "Fuel"
        case .toll: "Toll"
        case .driverAllowance: "Driver Allowance"
        case .loadingUnloading: "Loading / Unloading"
        case .enRouteRepair: "En-route Repair"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .fuel: "fuelpump.fill"
        case .toll: "road.lanes"
        case .driverAllowance: "banknote.fill"
        case .loadingUnloading: "arrow.up.arrow.down.circle.fill"
        case .enRouteRepair: "wrench.and.screwdriver.fill"
        case .other: "ellipsis.circle.fill"
        }
    }
}

// MARK: - Expiry helpers

nonisolated enum ExpiryState: Equatable {
    case valid
    case expiringSoon(days: Int)
    case expired
}

extension Date {
    /// Compliance state relative to today. Anything within 30 days is "expiring soon".
    nonisolated var expiryState: ExpiryState {
        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: .now),
            to: calendar.startOfDay(for: self)
        ).day ?? 0
        if days < 0 { return .expired }
        if days <= 30 { return .expiringSoon(days: days) }
        return .valid
    }
}

// MARK: - Vehicle

@Model
final class Vehicle {
    var id: UUID
    var registrationNumber: String
    var vehicleType: VehicleType
    var makeModel: String
    var payloadCapacityTons: Double
    var fuelType: FuelType
    var odometerKm: Double
    var insuranceExpiry: Date
    var fitnessExpiry: Date
    var status: VehicleStatus

    /// Seats, for passenger vehicles. Goods vehicles use `payloadCapacityTons` instead.
    var seatingCapacity: Int? = nil

    /// Brand and model picked from the catalog (or typed when the model isn't listed).
    /// `makeModel` stays the display name so older records keep working.
    var brand: String = ""
    var modelName: String = ""
    /// The catalog entry this vehicle was created from, if any.
    var catalogID: String? = nil
    /// Specifications as JSON (`VehicleSpecs`). Where they came from is recorded inside.
    var specsData: Data? = nil

    @Relationship(deleteRule: .cascade, inverse: \FleetDocument.vehicle)
    var documents: [FleetDocument] = []

    @Relationship(deleteRule: .cascade, inverse: \OdometerReading.vehicle)
    var odometerReadings: [OdometerReading] = []

    @Relationship(deleteRule: .cascade, inverse: \FuelRecord.vehicle)
    var fuelRecords: [FuelRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \MaintenanceSchedule.vehicle)
    var maintenanceSchedules: [MaintenanceSchedule] = []

    @Relationship(deleteRule: .cascade, inverse: \InspectionRecord.vehicle)
    var inspections: [InspectionRecord] = []

    @Relationship(deleteRule: .cascade, inverse: \VehicleFault.vehicle)
    var faults: [VehicleFault] = []

    @Relationship(deleteRule: .cascade, inverse: \SafetyHold.vehicle)
    var safetyHolds: [SafetyHold] = []

    @Relationship(deleteRule: .cascade, inverse: \VitalScoreRecord.vehicle)
    var vitalScoreRecords: [VitalScoreRecord] = []

    @Relationship(deleteRule: .nullify, inverse: \Trip.assignedVehicle)
    var trips: [Trip] = []

    @Relationship(deleteRule: .cascade, inverse: \MaintenanceLog.vehicle)
    var maintenanceLogs: [MaintenanceLog] = []

    @Relationship(deleteRule: .cascade, inverse: \Expense.vehicle)
    var expenses: [Expense] = []

    init(
        id: UUID = UUID(),
        registrationNumber: String,
        vehicleType: VehicleType,
        makeModel: String,
        payloadCapacityTons: Double,
        fuelType: FuelType,
        odometerKm: Double,
        insuranceExpiry: Date,
        fitnessExpiry: Date,
        status: VehicleStatus = .readyForTrip,
        seatingCapacity: Int? = nil
    ) {
        self.id = id
        self.registrationNumber = registrationNumber
        self.vehicleType = vehicleType
        self.makeModel = makeModel
        self.payloadCapacityTons = payloadCapacityTons
        self.fuelType = fuelType
        self.odometerKm = odometerKm
        self.insuranceExpiry = insuranceExpiry
        self.fitnessExpiry = fitnessExpiry
        self.status = status
        self.seatingCapacity = seatingCapacity
    }

    var specs: VehicleSpecs? {
        get { specsData.flatMap { try? JSONDecoder().decode(VehicleSpecs.self, from: $0) } }
        set { specsData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    // MARK: Financials (only approved expenses count as spend)

    var totalEarnings: Double {
        trips.filter { $0.status == .completed }.reduce(0) { $0 + $1.freightRevenue }
    }

    var totalMaintenanceCost: Double {
        maintenanceLogs.reduce(0) { $0 + $1.cost }
    }

    var totalTripExpenses: Double {
        expenses.filter { $0.isApproved }.reduce(0) { $0 + $1.amount }
    }

    var netProfit: Double {
        totalEarnings - totalMaintenanceCost - totalTripExpenses
    }

    // MARK: Helpers

    var hasOpenBooking: Bool {
        trips.contains { $0.status == .booked }
    }

    var hasOpenTrip: Bool {
        trips.contains { $0.status != .completed }
    }

    var sortedMaintenance: [MaintenanceLog] {
        maintenanceLogs.sorted { $0.date > $1.date }
    }

    var capacityDescription: String {
        if vehicleType.carriesPassengers, let seats = seatingCapacity {
            return "\(seats) seats"
        }
        return "\(payloadCapacityTons.formatted()) t"
    }

    // MARK: Documents & compliance

    /// The most recent document of a kind, if any.
    func document(of kind: DocumentKind) -> FleetDocument? {
        documents.filter { $0.kind == kind }.max { $0.addedAt < $1.addedAt }
    }

    var missingRequiredDocuments: [DocumentKind] {
        DocumentKind.requiredVehicleKinds(fuel: fuelType).filter { document(of: $0) == nil }
    }

    /// Every dated compliance item: insurance and fitness from the vehicle, plus any dated document
    /// (PUC, permit, road tax). Insurance and fitness documents mirror the vehicle's own dates.
    var complianceItems: [ComplianceItem] {
        var items = [
            ComplianceItem(title: "Insurance", date: insuranceExpiry),
            ComplianceItem(title: "Fitness", date: fitnessExpiry)
        ]
        for kind in DocumentKind.vehicleKinds where kind.tracksExpiry && kind != .insurance && kind != .fitness {
            if let expiry = document(of: kind)?.expiryDate {
                items.append(ComplianceItem(title: kind.shortTitle, date: expiry))
            }
        }
        return items
    }

    var complianceIssues: [ComplianceItem] {
        complianceItems.filter { $0.date.expiryState != .valid }
    }

    var hasComplianceIssue: Bool {
        !complianceIssues.isEmpty
    }

    // MARK: Health & safety

    var activeSafetyHolds: [SafetyHold] {
        safetyHolds.filter(\.isActive).sorted { $0.createdAt > $1.createdAt }
    }

    var hasActiveSafetyHold: Bool {
        safetyHolds.contains(where: \.isActive)
    }

    var unresolvedFaults: [VehicleFault] {
        faults.filter(\.isUnresolved).sorted {
            $0.severity.value != $1.severity.value ? $0.severity.value > $1.severity.value : $0.reportedAt < $1.reportedAt
        }
    }

    var activeSchedules: [MaintenanceSchedule] {
        maintenanceSchedules.filter(\.isActive)
    }

    var latestInspection: InspectionRecord? {
        inspections.max { $0.date < $1.date }
    }

    var latestFuelRecord: FuelRecord? {
        fuelRecords.filter { !$0.isFlagged }.max { $0.date < $1.date }
    }
}

struct ComplianceItem: Identifiable {
    let title: String
    let date: Date
    var id: String { title }
}

// MARK: - Crew Member

@Model
final class CrewMember {
    var id: UUID
    var name: String
    var role: CrewRole
    var age: Int
    var phone: String
    var experienceYears: Int
    var licenseNumber: String?
    var licenseClass: LicenseClass?
    var licenseExpiry: Date?
    var dailyAllowanceRate: Double
    var isAvailable: Bool

    @Attribute(.externalStorage)
    var photoData: Data? = nil

    /// Only the last four digits are kept; the full Aadhaar number is never stored.
    var aadhaarLast4: String? = nil

    /// When the member's consent to keep a copy of their Aadhaar was recorded.
    var aadhaarConsentDate: Date? = nil

    @Relationship(deleteRule: .cascade, inverse: \FleetDocument.crewMember)
    var documents: [FleetDocument] = []

    /// Trips where this member is one of the drivers.
    @Relationship(deleteRule: .nullify)
    var trips: [Trip] = []

    /// Trips where this member is the helper.
    @Relationship(deleteRule: .nullify)
    var helperTrips: [Trip] = []

    init(
        id: UUID = UUID(),
        name: String,
        role: CrewRole,
        age: Int,
        phone: String,
        experienceYears: Int,
        licenseNumber: String? = nil,
        licenseClass: LicenseClass? = nil,
        licenseExpiry: Date? = nil,
        dailyAllowanceRate: Double,
        isAvailable: Bool = true
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.age = age
        self.phone = phone
        self.experienceYears = experienceYears
        self.licenseNumber = licenseNumber
        self.licenseClass = licenseClass
        self.licenseExpiry = licenseExpiry
        self.dailyAllowanceRate = dailyAllowanceRate
        self.isAvailable = isAvailable
    }

    var openTrips: [Trip] {
        (trips + helperTrips).filter { $0.status != .completed }
    }

    /// The trip a driver should be looking at: ongoing first, otherwise the earliest booked.
    var activeTrip: Trip? {
        let open = openTrips
        if let ongoing = open.first(where: { $0.status == .ongoing }) { return ongoing }
        return open.sorted { $0.startDate < $1.startDate }.first
    }

    var licenseState: ExpiryState? {
        guard role == .driver, let expiry = licenseExpiry else { return nil }
        return expiry.expiryState
    }

    /// Helpers need no licence; drivers need an unexpired one.
    var isEligibleForAssignment: Bool {
        guard role == .driver else { return true }
        guard let expiry = licenseExpiry else { return false }
        return expiry.expiryState != .expired
    }

    var initials: String {
        name.split(separator: " ").prefix(2).compactMap { $0.first }.map(String.init).joined()
    }

    func document(of kind: DocumentKind) -> FleetDocument? {
        documents.filter { $0.kind == kind }.max { $0.addedAt < $1.addedAt }
    }
}

// MARK: - Trip

@Model
final class Trip {
    var id: UUID
    var tripCode: String
    var origin: String
    var destination: String
    var distanceKm: Double
    var requiredVehicleType: VehicleType
    var startDate: Date
    var endDate: Date?
    var freightRevenue: Double
    var status: TripStatus
    var notes: String

    var assignedVehicle: Vehicle?

    /// One or more drivers.
    @Relationship(deleteRule: .nullify, inverse: \CrewMember.trips)
    var assignedDrivers: [CrewMember] = []

    /// At most one helper.
    @Relationship(deleteRule: .nullify, inverse: \CrewMember.helperTrips)
    var assignedHelper: CrewMember?

    @Relationship(deleteRule: .cascade, inverse: \Expense.trip)
    var expenses: [Expense] = []

    init(
        id: UUID = UUID(),
        tripCode: String,
        origin: String,
        destination: String,
        distanceKm: Double,
        requiredVehicleType: VehicleType,
        startDate: Date,
        endDate: Date? = nil,
        freightRevenue: Double,
        status: TripStatus = .booked,
        notes: String = ""
    ) {
        self.id = id
        self.tripCode = tripCode
        self.origin = origin
        self.destination = destination
        self.distanceKm = distanceKm
        self.requiredVehicleType = requiredVehicleType
        self.startDate = startDate
        self.endDate = endDate
        self.freightRevenue = freightRevenue
        self.status = status
        self.notes = notes
    }

    var routeTitle: String { "\(origin) → \(destination)" }

    var allCrew: [CrewMember] {
        assignedDrivers + (assignedHelper.map { [$0] } ?? [])
    }

    var sortedExpenses: [Expense] {
        expenses.sorted { $0.date > $1.date }
    }

    var approvedExpenseTotal: Double {
        expenses.filter { $0.isApproved }.reduce(0) { $0 + $1.amount }
    }

    var pendingExpenseTotal: Double {
        expenses.filter { !$0.isApproved }.reduce(0) { $0 + $1.amount }
    }

    var netMargin: Double { freightRevenue - approvedExpenseTotal }

    // MARK: Business logic

    /// Moves the trip to a new status and keeps vehicle and crew availability in sync.
    /// - booked: crew are reserved (vehicle stays ready but is excluded from new bookings).
    /// - ongoing: vehicle goes on trip, crew unavailable.
    /// - completed: vehicle returns to ready, odometer advances, crew freed unless they have another open trip.
    /// - Parameters:
    ///   - date: when it happened (a driver's update can arrive later than the moment it describes).
    ///   - odometer: the reading the driver entered, if any. When completing without one, the planned
    ///     distance is added as an estimate instead.
    func transition(to newStatus: TripStatus, at date: Date = .now, odometer: Double? = nil, recordedBy: String = "") {
        status = newStatus
        switch newStatus {
        case .booked:
            allCrew.forEach { $0.isAvailable = false }
        case .ongoing:
            startDate = date
            assignedVehicle?.status = .onTrip
            allCrew.forEach { $0.isAvailable = false }
            if let odometer, let vehicle = assignedVehicle, let context = vehicle.modelContext {
                _ = try? OdometerManager.record(odometer, at: date, source: .manual, enteredBy: recordedBy,
                                                evidence: .driverEntered, vehicle: vehicle, context: context)
            }
        case .completed:
            endDate = date
            if let vehicle = assignedVehicle {
                if vehicle.status == .onTrip { vehicle.status = .readyForTrip }
                var recorded = false
                if let odometer, let context = vehicle.modelContext {
                    recorded = (try? OdometerManager.record(odometer, at: date, source: .manual, enteredBy: recordedBy,
                                                            evidence: .driverEntered, vehicle: vehicle, context: context)) != nil
                }
                if !recorded {
                    vehicle.odometerKm += distanceKm
                    // Planned trip distance, so it is labelled as an estimate rather than a reading.
                    if let context = vehicle.modelContext {
                        let reading = OdometerReading(
                            reading: vehicle.odometerKm, source: .tripEstimate,
                            enteredBy: "Trip \(tripCode)", evidence: .driverEntered
                        )
                        context.insert(reading)
                        reading.vehicle = vehicle
                    }
                }
            }
            releaseCrew()
        }
    }

    /// Frees crew who have no other open trip. Call before deleting a cancelled booking.
    func releaseCrew() {
        for member in allCrew {
            member.isAvailable = !member.openTrips.contains { $0.id != self.id }
        }
    }
}

// MARK: - Maintenance Log

@Model
final class MaintenanceLog {
    var id: UUID
    var date: Date
    var serviceType: ServiceType
    var descriptionText: String
    var odometerAtService: Double
    var cost: Double
    var vendorName: String
    var nextServiceDueDate: Date?

    /// IDs of the `MaintenanceSchedule`s this visit serviced, and their names at the time (for history).
    var scheduleIDs: [String] = []
    var componentNames: [String] = []
    var partsReplaced: String = ""
    var verificationRaw: String = EvidenceLevel.ownerVerified.rawValue
    /// True once schedules were advanced from this record, so verifying twice can't double-apply.
    var appliedToSchedules: Bool = false
    var faultID: UUID? = nil
    var enteredBy: String = ""
    @Attribute(.externalStorage) var invoiceData: Data? = nil
    var invoiceIsPDF: Bool = false

    // MARK: Service specifications (filled by hand or picked up from a scanned invoice)
    var jobCardNumber: String = ""
    var technician: String = ""
    var labourCost: Double = 0
    var partsCost: Double = 0
    var oilGrade: String = ""
    var oilQuantityLitres: Double? = nil
    var nextServiceDueKm: Double? = nil
    /// `[ServiceLineItem]` as JSON.
    var lineItemsData: Data? = nil
    /// How the specification section was filled: "Manual", "Scanned" or "Scanned + Apple Intelligence".
    var capturedBy: String = "Manual"

    var vehicle: Vehicle?

    var verification: EvidenceLevel {
        get { EvidenceLevel(rawValue: verificationRaw) ?? .ownerVerified }
        set { verificationRaw = newValue.rawValue }
    }

    var lineItems: [ServiceLineItem] {
        get { lineItemsData.flatMap { try? JSONDecoder().decode([ServiceLineItem].self, from: $0) } ?? [] }
        set { lineItemsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var hasSpecifications: Bool {
        !jobCardNumber.isEmpty || !technician.isEmpty || labourCost > 0 || partsCost > 0
            || !oilGrade.isEmpty || nextServiceDueKm != nil || !lineItems.isEmpty
    }

    init(
        id: UUID = UUID(),
        date: Date,
        serviceType: ServiceType,
        descriptionText: String,
        odometerAtService: Double,
        cost: Double,
        vendorName: String,
        nextServiceDueDate: Date? = nil
    ) {
        self.id = id
        self.date = date
        self.serviceType = serviceType
        self.descriptionText = descriptionText
        self.odometerAtService = odometerAtService
        self.cost = cost
        self.vendorName = vendorName
        self.nextServiceDueDate = nextServiceDueDate
    }
}

// MARK: - Expense

@Model
final class Expense {
    var id: UUID
    var date: Date
    var category: ExpenseCategory
    var amount: Double
    var notes: String

    @Attribute(.externalStorage)
    var receiptImageData: Data?

    var isApproved: Bool
    var loggedByDriverName: String?

    var trip: Trip?
    var vehicle: Vehicle?

    init(
        id: UUID = UUID(),
        date: Date = .now,
        category: ExpenseCategory,
        amount: Double,
        notes: String = "",
        receiptImageData: Data? = nil,
        isApproved: Bool = false,
        loggedByDriverName: String? = nil
    ) {
        self.id = id
        self.date = date
        self.category = category
        self.amount = amount
        self.notes = notes
        self.receiptImageData = receiptImageData
        self.isApproved = isApproved
        self.loggedByDriverName = loggedByDriverName
    }
}

// MARK: - Specifications

/// Vehicle specifications. Values are optional because sources rarely list everything.
nonisolated struct VehicleSpecs: Codable, Equatable, Sendable {
    enum Origin: String, Codable, Sendable {
        /// From the built-in catalog, with a cited source.
        case catalog
        /// Suggested by Apple Intelligence for a model that isn't in the catalog. Must be confirmed.
        case appleIntelligence
        /// Typed by the owner.
        case manual

        var title: String {
            switch self {
            case .catalog: "From catalog"
            case .appleIntelligence: "Apple Intelligence suggestion — confirm"
            case .manual: "Entered manually"
            }
        }
    }

    var engine: String? = nil
    var displacementCC: Int? = nil
    var powerHP: Double? = nil
    var torqueNm: Double? = nil
    var gvwKg: Double? = nil
    var payloadKg: Double? = nil
    /// Passenger seats, excluding the driver.
    var seats: Int? = nil
    var fuelTankLitres: Double? = nil
    /// CNG cylinder capacity (water-equivalent litres) or kg, as published.
    var cngCapacity: String? = nil
    var batteryKWh: Double? = nil
    var rangeKm: Double? = nil
    /// The maker's periodic service interval, when a source states one.
    var serviceIntervalKm: Double? = nil
    var serviceIntervalMonths: Int? = nil
    var serviceNote: String? = nil
    var sourceTitle: String? = nil
    var sourceURL: String? = nil
    var origin: Origin = .manual

    /// "Label: value" rows for display, skipping what's unknown.
    var rows: [(label: String, value: String)] {
        var list: [(label: String, value: String)] = []
        if let engine { list.append(("Engine", engine)) }
        if let displacementCC { list.append(("Displacement", "\(displacementCC.formatted()) cc")) }
        if let powerHP { list.append(("Power", "\(powerHP.formatted()) hp")) }
        if let torqueNm { list.append(("Torque", "\(torqueNm.formatted()) Nm")) }
        if let gvwKg { list.append(("GVW", "\(gvwKg.formatted()) kg")) }
        if let payloadKg { list.append(("Payload", "\(payloadKg.formatted()) kg")) }
        if let seats { list.append(("Seats", "\(seats) + driver")) }
        if let fuelTankLitres { list.append(("Fuel tank", "\(fuelTankLitres.formatted()) L")) }
        if let cngCapacity { list.append(("CNG", cngCapacity)) }
        if let batteryKWh { list.append(("Battery", "\(batteryKWh.formatted()) kWh")) }
        if let rangeKm { list.append(("Claimed range", "\(rangeKm.formatted()) km")) }
        if let km = serviceIntervalKm {
            let time = serviceIntervalMonths.map { " or \($0) months" } ?? ""
            list.append(("Maker service interval", "Every \(km.formatted()) km\(time)"))
        }
        return list
    }
}

/// One line on a service invoice.
nonisolated struct ServiceLineItem: Codable, Identifiable, Equatable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case part, fluid, labour

        var id: String { rawValue }
        var title: String {
            switch self {
            case .part: "Part"
            case .fluid: "Oil / Fluid"
            case .labour: "Labour"
            }
        }
        var symbol: String {
            switch self {
            case .part: "gearshape.fill"
            case .fluid: "drop.fill"
            case .labour: "wrench.and.screwdriver.fill"
            }
        }
    }

    var id = UUID()
    var kind: Kind = .part
    var name: String = ""
    var partNumber: String = ""
    var quantity: Double = 1
    var amount: Double = 0
}
