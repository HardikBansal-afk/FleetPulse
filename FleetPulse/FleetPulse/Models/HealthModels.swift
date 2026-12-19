import Foundation
import SwiftData

// MARK: - Evidence

/// How trustworthy a record is. Shown next to records and used to decide what counts as "verified".
nonisolated enum EvidenceLevel: String, Codable, CaseIterable, Identifiable {
    case driverEntered
    case receiptSupported
    case ownerVerified
    case mechanicVerified

    var id: String { rawValue }

    var title: String {
        switch self {
        case .driverEntered: "Driver Entered"
        case .receiptSupported: "Receipt Supported"
        case .ownerVerified: "Owner Verified"
        case .mechanicVerified: "Mechanic Verified"
        }
    }

    /// Only owner or mechanic verification can complete maintenance or resolve a fault.
    var isVerified: Bool {
        self == .ownerVerified || self == .mechanicVerified
    }
}

// MARK: - Odometer

nonisolated enum OdometerSource: String, Codable {
    case initial, manual, fuel, maintenance, inspection, tripEstimate

    var title: String {
        switch self {
        case .initial: "Initial reading"
        case .manual: "Manual entry"
        case .fuel: "Fuel record"
        case .maintenance: "Service record"
        case .inspection: "Inspection"
        case .tripEstimate: "Trip distance (estimated)"
        }
    }
}

@Model
final class OdometerReading {
    var id: UUID
    var reading: Double
    var recordedAt: Date
    var source: OdometerSource
    var enteredBy: String
    var evidence: EvidenceLevel
    /// Flagged readings are kept for the audit trail but never used in calculations.
    var isFlagged: Bool
    var flagReason: String?
    var vehicle: Vehicle?

    init(
        id: UUID = UUID(), reading: Double, recordedAt: Date = .now, source: OdometerSource,
        enteredBy: String, evidence: EvidenceLevel, isFlagged: Bool = false, flagReason: String? = nil
    ) {
        self.id = id
        self.reading = reading
        self.recordedAt = recordedAt
        self.source = source
        self.enteredBy = enteredBy
        self.evidence = evidence
        self.isFlagged = isFlagged
        self.flagReason = flagReason
    }
}

// MARK: - Fuel

nonisolated enum FuelUnit: String, Codable {
    case liters, kilograms, kilowattHours

    var symbol: String {
        switch self {
        case .liters: "L"
        case .kilograms: "kg"
        case .kilowattHours: "kWh"
        }
    }

    static func unit(for fuel: FuelType) -> FuelUnit {
        switch fuel {
        case .diesel, .petrol, .hybrid: .liters
        case .cng: .kilograms
        case .electric: .kilowattHours
        }
    }
}

@Model
final class FuelRecord {
    var id: UUID
    var date: Date
    var odometer: Double
    var quantity: Double
    var unit: FuelUnit
    /// Full-tank fills bound efficiency segments; partial fills are added into the next segment.
    var isFullTank: Bool
    var amount: Double
    var fuelType: FuelType
    @Attribute(.externalStorage) var receiptData: Data?
    var enteredBy: String
    var evidence: EvidenceLevel
    var isFlagged: Bool
    var flagReason: String?
    /// The expense created alongside this record, so spend isn't entered twice.
    var expenseID: UUID?
    var vehicle: Vehicle?

    init(
        id: UUID = UUID(), date: Date, odometer: Double, quantity: Double, unit: FuelUnit,
        isFullTank: Bool, amount: Double, fuelType: FuelType, receiptData: Data? = nil,
        enteredBy: String, evidence: EvidenceLevel, isFlagged: Bool = false, flagReason: String? = nil,
        expenseID: UUID? = nil
    ) {
        self.id = id
        self.date = date
        self.odometer = odometer
        self.quantity = quantity
        self.unit = unit
        self.isFullTank = isFullTank
        self.amount = amount
        self.fuelType = fuelType
        self.receiptData = receiptData
        self.enteredBy = enteredBy
        self.evidence = evidence
        self.isFlagged = isFlagged
        self.flagReason = flagReason
        self.expenseID = expenseID
    }
}

// MARK: - Maintenance schedules

nonisolated enum ServiceComponent: String, Codable, CaseIterable, Identifiable {
    case engineOil, oilFilter, airFilter, fuelFilter, coolant, gearboxOil, differentialOil
    case brakeInspection, tyreInspection
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .engineOil: "Engine Oil"
        case .oilFilter: "Oil Filter"
        case .airFilter: "Air Filter"
        case .fuelFilter: "Fuel Filter"
        case .coolant: "Coolant"
        case .gearboxOil: "Gearbox Oil"
        case .differentialOil: "Differential Oil"
        case .brakeInspection: "Brake Inspection"
        case .tyreInspection: "Tyre Inspection"
        case .custom: "Other Component"
        }
    }

    var symbol: String {
        switch self {
        case .engineOil, .gearboxOil, .differentialOil: "drop.fill"
        case .oilFilter, .airFilter, .fuelFilter: "line.3.horizontal.decrease.circle.fill"
        case .coolant: "thermometer.snowflake"
        case .brakeInspection: "exclamationmark.brakesignal"
        case .tyreInspection: "circle.circle"
        case .custom: "wrench.adjustable.fill"
        }
    }

    var isInspection: Bool {
        self == .brakeInspection || self == .tyreInspection
    }
}

nonisolated enum IntervalSource: String, Codable, CaseIterable, Identifiable {
    case suggested, manufacturer, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .suggested: "Suggested (confirm with manual)"
        case .manufacturer: "Manufacturer schedule"
        case .custom: "Custom schedule"
        }
    }

    var shortTitle: String {
        switch self {
        case .suggested: "Suggested"
        case .manufacturer: "Manufacturer"
        case .custom: "Custom"
        }
    }
}

@Model
final class MaintenanceSchedule {
    var id: UUID
    var component: ServiceComponent
    var customName: String?
    var intervalKm: Double?
    var intervalDays: Int?
    var intervalSource: IntervalSource
    var lastServiceDate: Date
    var lastServiceOdometer: Double?
    var isActive: Bool
    var vehicle: Vehicle?

    init(
        id: UUID = UUID(), component: ServiceComponent, customName: String? = nil,
        intervalKm: Double?, intervalDays: Int?, intervalSource: IntervalSource,
        lastServiceDate: Date, lastServiceOdometer: Double?, isActive: Bool = true
    ) {
        self.id = id
        self.component = component
        self.customName = customName
        self.intervalKm = intervalKm
        self.intervalDays = intervalDays
        self.intervalSource = intervalSource
        self.lastServiceDate = lastServiceDate
        self.lastServiceOdometer = lastServiceOdometer
        self.isActive = isActive
    }

    var displayName: String {
        if component == .custom, let customName, !customName.isEmpty { return customName }
        return component.title
    }
}

// MARK: - Inspections

nonisolated enum InspectionComponent: String, Codable, CaseIterable, Identifiable {
    case brakes, steering, tyres, fluidLeakage, lights, mirrors, horn

    var id: String { rawValue }

    var title: String {
        switch self {
        case .brakes: "Brakes"
        case .steering: "Steering"
        case .tyres: "Tyres"
        case .fluidLeakage: "Fluid Leakage"
        case .lights: "Lights"
        case .mirrors: "Mirrors"
        case .horn: "Horn"
        }
    }

    /// Weights from the VVS specification.
    var weight: Double {
        switch self {
        case .brakes, .steering: 5
        case .tyres: 4
        case .fluidLeakage: 3
        case .lights, .mirrors: 2
        case .horn: 1
        }
    }

    var isSafetyCritical: Bool {
        self == .brakes || self == .steering || self == .tyres
    }

    var faultCategory: FaultCategory {
        switch self {
        case .brakes: .brakes
        case .steering: .steering
        case .tyres: .tyres
        case .fluidLeakage: .fluidLeak
        case .lights: .lights
        case .mirrors, .horn: .body
        }
    }
}

nonisolated enum InspectionResult: String, Codable, CaseIterable, Identifiable {
    case passed, minor, moderate, serious

    var id: String { rawValue }

    var title: String {
        switch self {
        case .passed: "Passed"
        case .minor: "Minor"
        case .moderate: "Moderate"
        case .serious: "Serious"
        }
    }

    /// Severity values from the VVS specification.
    var severity: Double {
        switch self {
        case .passed: 0
        case .minor: 0.25
        case .moderate: 0.60
        case .serious: 1.00
        }
    }
}

nonisolated struct InspectionResponse: Codable, Hashable {
    var component: InspectionComponent
    /// `nil` means not checked. Unchecked is never treated as passed.
    var result: InspectionResult?
    var note: String = ""
}

@Model
final class InspectionRecord {
    var id: UUID
    var date: Date
    var inspectorName: String
    var evidence: EvidenceLevel
    var odometer: Double?
    /// Responses stored as JSON for reliable persistence of the nested optional enum.
    var responsesData: Data
    var vehicle: Vehicle?

    init(id: UUID = UUID(), date: Date = .now, inspectorName: String, evidence: EvidenceLevel,
         odometer: Double?, responses: [InspectionResponse]) {
        self.id = id
        self.date = date
        self.inspectorName = inspectorName
        self.evidence = evidence
        self.odometer = odometer
        self.responsesData = (try? JSONEncoder().encode(responses)) ?? Data()
    }

    var responses: [InspectionResponse] {
        (try? JSONDecoder().decode([InspectionResponse].self, from: responsesData)) ?? []
    }

    var answeredCount: Int {
        responses.filter { $0.result != nil }.count
    }

    var worstResult: InspectionResult? {
        responses.compactMap(\.result).max { $0.severity < $1.severity }
    }
}

// MARK: - Faults & repairs

nonisolated enum FaultCategory: String, Codable, CaseIterable, Identifiable {
    case brakes, steering, tyres, engine, transmission, electrical, suspension, fluidLeak, lights, body, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .brakes: "Brakes"
        case .steering: "Steering"
        case .tyres: "Tyres"
        case .engine: "Engine"
        case .transmission: "Transmission"
        case .electrical: "Electrical"
        case .suspension: "Suspension"
        case .fluidLeak: "Fluid Leak"
        case .lights: "Lights"
        case .body: "Body / Fittings"
        case .other: "Other"
        }
    }
}

nonisolated enum FaultSeverity: String, Codable, CaseIterable, Identifiable {
    case minor, moderate, critical

    var id: String { rawValue }

    var title: String {
        switch self {
        case .minor: "Minor"
        case .moderate: "Moderate"
        case .critical: "Critical"
        }
    }

    /// Severity values from the VVS specification.
    var value: Double {
        switch self {
        case .minor: 0.20
        case .moderate: 0.50
        case .critical: 1.00
        }
    }
}

nonisolated enum FaultStatus: String, Codable {
    /// Reported, not yet repaired.
    case open
    /// Repair recorded but not yet verified. Still counts in the VVS.
    case repaired
    /// Repair verified by owner or mechanic. Removed from the VVS.
    case verified

    var title: String {
        switch self {
        case .open: "Open"
        case .repaired: "Awaiting Verification"
        case .verified: "Resolved"
        }
    }
}

@Model
final class VehicleFault {
    var id: UUID
    var category: FaultCategory
    var descriptionText: String
    var severity: FaultSeverity
    var reportedAt: Date
    var reportedBy: String
    var evidence: EvidenceLevel
    var status: FaultStatus
    var sourceInspectionID: UUID?

    // Repair record
    var repairDate: Date?
    var repairWork: String?
    var repairProvider: String?
    var repairCost: Double?
    var repairOdometer: Double?

    // Verification
    var verifiedAt: Date?
    var verifiedBy: String?
    var verificationEvidence: EvidenceLevel?

    var vehicle: Vehicle?

    init(
        id: UUID = UUID(), category: FaultCategory, descriptionText: String, severity: FaultSeverity,
        reportedAt: Date = .now, reportedBy: String, evidence: EvidenceLevel,
        status: FaultStatus = .open, sourceInspectionID: UUID? = nil
    ) {
        self.id = id
        self.category = category
        self.descriptionText = descriptionText
        self.severity = severity
        self.reportedAt = reportedAt
        self.reportedBy = reportedBy
        self.evidence = evidence
        self.status = status
        self.sourceInspectionID = sourceInspectionID
    }

    var isUnresolved: Bool { status != .verified }

    func daysOpen(asOf now: Date = .now) -> Int {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: reportedAt), to: calendar.startOfDay(for: now)).day ?? 0
        return max(days, 0)
    }
}

// MARK: - Safety holds

@Model
final class SafetyHold {
    var id: UUID
    var reason: String
    var createdAt: Date
    var sourceFaultID: UUID?
    var sourceInspectionID: UUID?
    var isActive: Bool

    var clearedAt: Date?
    var clearedBy: String?
    var clearanceInspector: String?
    var clearanceInspectionDate: Date?
    var clearanceNotes: String?

    var vehicle: Vehicle?

    init(id: UUID = UUID(), reason: String, createdAt: Date = .now,
         sourceFaultID: UUID? = nil, sourceInspectionID: UUID? = nil, isActive: Bool = true) {
        self.id = id
        self.reason = reason
        self.createdAt = createdAt
        self.sourceFaultID = sourceFaultID
        self.sourceInspectionID = sourceInspectionID
        self.isActive = isActive
    }
}

// MARK: - VVS history

@Model
final class VitalScoreRecord {
    var id: UUID
    var computedAt: Date
    var score: Int?
    var maintenancePenalty: Double?
    var fuelPenalty: Double?
    var inspectionPenalty: Double?
    var repairPenalty: Double?
    var coverage: Double
    var statusTitle: String
    var isProvisional: Bool
    var trigger: String
    var vehicle: Vehicle?

    init(id: UUID = UUID(), computedAt: Date = .now, score: Int?, maintenancePenalty: Double?,
         fuelPenalty: Double?, inspectionPenalty: Double?, repairPenalty: Double?, coverage: Double,
         statusTitle: String, isProvisional: Bool, trigger: String) {
        self.id = id
        self.computedAt = computedAt
        self.score = score
        self.maintenancePenalty = maintenancePenalty
        self.fuelPenalty = fuelPenalty
        self.inspectionPenalty = inspectionPenalty
        self.repairPenalty = repairPenalty
        self.coverage = coverage
        self.statusTitle = statusTitle
        self.isProvisional = isProvisional
        self.trigger = trigger
    }
}
