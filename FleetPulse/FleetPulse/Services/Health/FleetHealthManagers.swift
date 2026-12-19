import Foundation
import SwiftData

// MARK: - Errors

enum HealthError: LocalizedError {
    case invalidValue(String)
    case odometerBelowPrevious(previous: Double)
    case odometerAboveLater(later: Double)
    case fuelOdometerBelowPrevious(previous: Double)
    case repairNotRecorded
    case holdBlocked(String)
    case missingClearanceDetails

    var errorDescription: String? {
        switch self {
        case .invalidValue(let message):
            message
        case .odometerBelowPrevious(let previous):
            "Odometer can't be lower than the previous reading of \(previous.formatted(.number.precision(.fractionLength(0)))) km."
        case .odometerAboveLater(let later):
            "Odometer can't be higher than a later reading of \(later.formatted(.number.precision(.fractionLength(0)))) km."
        case .fuelOdometerBelowPrevious(let previous):
            "Fuel odometer can't be lower than the previous fuel entry (\(previous.formatted(.number.precision(.fractionLength(0)))) km)."
        case .repairNotRecorded:
            "Record the repair before verifying it."
        case .holdBlocked(let reason):
            reason
        case .missingClearanceDetails:
            "Enter the inspector and the person authorising clearance."
        }
    }
}

// MARK: - Odometer

enum OdometerManager {
    static func validReadings(_ vehicle: Vehicle) -> [OdometerReading] {
        vehicle.odometerReadings.filter { !$0.isFlagged }
    }

    static func latestValid(_ vehicle: Vehicle) -> OdometerReading? {
        validReadings(vehicle).max { $0.recordedAt < $1.recordedAt }
    }

    /// Records a reading after checking it never goes backwards in time order.
    @discardableResult
    static func record(
        _ value: Double, at date: Date = .now, source: OdometerSource, enteredBy: String,
        evidence: EvidenceLevel, vehicle: Vehicle, context: ModelContext
    ) throws -> OdometerReading {
        guard value.isFinite, value >= 0 else { throw HealthError.invalidValue("Enter a valid odometer reading.") }
        let readings = validReadings(vehicle)
        if let previous = readings.filter({ $0.recordedAt <= date }).map(\.reading).max(), value < previous {
            throw HealthError.odometerBelowPrevious(previous: previous)
        }
        if let later = readings.filter({ $0.recordedAt > date }).map(\.reading).min(), value > later {
            throw HealthError.odometerAboveLater(later: later)
        }
        let reading = OdometerReading(reading: value, recordedAt: date, source: source, enteredBy: enteredBy, evidence: evidence)
        context.insert(reading)
        reading.vehicle = vehicle
        vehicle.odometerKm = max(vehicle.odometerKm, value)
        return reading
    }

    /// The odometer to use in calculations, or nil with a reason when it is missing or stale.
    static func currentForCalculations(
        _ vehicle: Vehicle, now: Date = .now, config: FleetHealthConfig = .standard
    ) -> (value: Double?, problem: String?) {
        guard let latest = latestValid(vehicle) else {
            return (nil, "Odometer: no dated reading recorded")
        }
        let age = Calendar.current.dateComponents([.day], from: latest.recordedAt, to: now).day ?? 0
        if age > config.staleOdometerDays {
            return (nil, "Odometer: last reading on \(latest.recordedAt.shortDate) is older than \(config.staleOdometerDays) days")
        }
        return (validReadings(vehicle).map(\.reading).max(), nil)
    }

    static func averageDailyKm(_ vehicle: Vehicle, now: Date = .now, config: FleetHealthConfig = .standard) -> Double? {
        ServiceScheduleEngine.averageDailyKm(
            readings: validReadings(vehicle).map { (date: $0.recordedAt, km: $0.reading) },
            today: now, config: config
        )
    }
}

// MARK: - Fuel

enum FuelManager {
    /// Consecutive full-tank segments in the vehicle's current fuel unit. Partial fills between two full
    /// tanks are added to the fuel consumed, so purchased fuel is never assumed to equal consumed fuel.
    static func segments(_ vehicle: Vehicle) -> [VitalScoreInput.FuelSegment] {
        let unit = FuelUnit.unit(for: vehicle.fuelType)
        let records = vehicle.fuelRecords
            .filter { !$0.isFlagged && $0.unit == unit }
            .sorted { ($0.date, $0.odometer) < ($1.date, $1.odometer) }

        var segments: [VitalScoreInput.FuelSegment] = []
        var startOdometer: Double?
        var fuelSinceStart = 0.0
        for record in records {
            guard let start = startOdometer else {
                if record.isFullTank { startOdometer = record.odometer; fuelSinceStart = 0 }
                continue
            }
            fuelSinceStart += record.quantity
            if record.isFullTank {
                let distance = record.odometer - start
                if distance > 0 && fuelSinceStart > 0 {
                    segments.append(VitalScoreInput.FuelSegment(distanceKm: distance, fuelConsumed: fuelSinceStart))
                }
                startOdometer = record.odometer
                fuelSinceStart = 0
            }
        }
        return segments
    }

    @discardableResult
    static func add(
        date: Date, odometer: Double, quantity: Double, isFullTank: Bool, amount: Double,
        receipt: Data?, enteredBy: String, isDriver: Bool, trip: Trip?, createExpense: Bool,
        vehicle: Vehicle, context: ModelContext
    ) throws -> FuelRecord {
        guard quantity > 0 else { throw HealthError.invalidValue("Enter the fuel quantity.") }
        guard amount >= 0 else { throw HealthError.invalidValue("Enter a valid amount.") }
        if let previous = vehicle.fuelRecords.filter({ !$0.isFlagged && $0.date <= date }).map(\.odometer).max(),
           odometer < previous {
            throw HealthError.fuelOdometerBelowPrevious(previous: previous)
        }

        let evidence: EvidenceLevel = isDriver ? (receipt == nil ? .driverEntered : .receiptSupported) : .ownerVerified
        try OdometerManager.record(odometer, at: date, source: .fuel, enteredBy: enteredBy,
                                   evidence: evidence, vehicle: vehicle, context: context)

        var expenseID: UUID?
        if createExpense && amount > 0 {
            let unit = FuelUnit.unit(for: vehicle.fuelType)
            let expense = Expense(
                date: date, category: .fuel, amount: amount,
                notes: "\(quantity.formatted()) \(unit.symbol) at \(odometer.formatted(.number.precision(.fractionLength(0)))) km",
                receiptImageData: receipt, isApproved: !isDriver, loggedByDriverName: isDriver ? enteredBy : nil
            )
            context.insert(expense)
            expense.vehicle = vehicle
            expense.trip = trip
            expenseID = expense.id
        }

        let record = FuelRecord(
            date: date, odometer: odometer, quantity: quantity, unit: FuelUnit.unit(for: vehicle.fuelType),
            isFullTank: isFullTank, amount: amount, fuelType: vehicle.fuelType, receiptData: receipt,
            enteredBy: enteredBy, evidence: evidence, expenseID: expenseID
        )
        context.insert(record)
        record.vehicle = vehicle
        VitalScoreManager.snapshot(vehicle, trigger: "Fuel record added", context: context)
        return record
    }
}

// MARK: - Maintenance & schedules

enum MaintenanceManager {
    /// Creates schedules from `SuggestedIntervals` for components the vehicle doesn't have yet.
    static func createSuggestedSchedules(
        for vehicle: Vehicle, lastServiceDate: Date, lastServiceOdometer: Double?, context: ModelContext
    ) {
        let existing = Set(vehicle.maintenanceSchedules.map(\.component))
        for component in ServiceComponent.allCases where component != .custom && !existing.contains(component) {
            guard let interval = SuggestedIntervals.interval(for: component, type: vehicle.vehicleType, fuel: vehicle.fuelType) else { continue }
            let schedule = MaintenanceSchedule(
                component: component, intervalKm: interval.km, intervalDays: interval.days,
                intervalSource: .suggested, lastServiceDate: lastServiceDate, lastServiceOdometer: lastServiceOdometer
            )
            context.insert(schedule)
            schedule.vehicle = vehicle
        }
    }

    /// Where the maker publishes a periodic service interval, engine oil and oil filter follow it
    /// (marked "Manufacturer schedule"). Other components keep their suggested intervals.
    static func applyMakerRoutine(_ specs: VehicleSpecs?, to vehicle: Vehicle) {
        guard let specs, specs.origin == .catalog, specs.serviceIntervalKm != nil || specs.serviceIntervalMonths != nil else { return }
        for schedule in vehicle.maintenanceSchedules where schedule.component == .engineOil || schedule.component == .oilFilter {
            schedule.intervalKm = specs.serviceIntervalKm ?? schedule.intervalKm
            if let months = specs.serviceIntervalMonths {
                schedule.intervalDays = months * 30
            }
            schedule.intervalSource = .manufacturer
        }
    }

    static func evaluation(
        for schedule: MaintenanceSchedule, vehicle: Vehicle, now: Date = .now, config: FleetHealthConfig = .standard
    ) -> ScheduleEvaluation {
        ServiceScheduleEngine.evaluate(
            ScheduleInput(
                lastServiceDate: schedule.lastServiceDate,
                lastServiceOdometer: schedule.lastServiceOdometer,
                intervalKm: schedule.intervalKm,
                intervalDays: schedule.intervalDays,
                currentOdometer: OdometerManager.currentForCalculations(vehicle, now: now, config: config).value,
                averageDailyKm: OdometerManager.averageDailyKm(vehicle, now: now, config: config),
                today: now
            ),
            config: config
        )
    }

    @discardableResult
    static func recordService(
        vehicle: Vehicle, date: Date, odometer: Double, schedules: [MaintenanceSchedule],
        serviceType: ServiceType, work: String, parts: String, provider: String, cost: Double,
        invoice: PickedFile?, verification: EvidenceLevel, enteredBy: String, context: ModelContext
    ) throws -> MaintenanceLog {
        try OdometerManager.record(odometer, at: date, source: .maintenance, enteredBy: enteredBy,
                                   evidence: verification, vehicle: vehicle, context: context)
        let log = MaintenanceLog(
            date: date, serviceType: serviceType, descriptionText: work,
            odometerAtService: odometer, cost: cost, vendorName: provider
        )
        log.scheduleIDs = schedules.map(\.id.uuidString)
        log.componentNames = schedules.map(\.displayName)
        log.partsReplaced = parts
        log.verification = verification
        log.enteredBy = enteredBy
        log.invoiceData = invoice?.data
        log.invoiceIsPDF = invoice?.type == .pdf
        context.insert(log)
        log.vehicle = vehicle

        if verification.isVerified {
            applyToSchedules(log, vehicle: vehicle)
        }
        VitalScoreManager.snapshot(vehicle, trigger: "Maintenance recorded", context: context)
        return log
    }

    /// Verifies a pending service record and only then advances the schedules it covers.
    static func verify(_ log: MaintenanceLog, as evidence: EvidenceLevel, vehicle: Vehicle, context: ModelContext) {
        guard evidence.isVerified else { return }
        log.verification = evidence
        applyToSchedules(log, vehicle: vehicle)
        VitalScoreManager.snapshot(vehicle, trigger: "Maintenance verified", context: context)
    }

    private static func applyToSchedules(_ log: MaintenanceLog, vehicle: Vehicle) {
        guard !log.appliedToSchedules else { return }
        let ids = Set(log.scheduleIDs)
        for schedule in vehicle.maintenanceSchedules where ids.contains(schedule.id.uuidString) {
            // A back-dated record never moves a schedule backwards.
            if log.date >= schedule.lastServiceDate {
                schedule.lastServiceDate = log.date
                schedule.lastServiceOdometer = log.odometerAtService
            }
        }
        log.appliedToSchedules = true
    }
}

// MARK: - Inspections

enum InspectionManager {
    @discardableResult
    static func submit(
        responses: [InspectionResponse], inspector: String, evidence: EvidenceLevel, date: Date = .now,
        odometer: Double?, vehicle: Vehicle, context: ModelContext
    ) throws -> InspectionRecord {
        guard responses.contains(where: { $0.result != nil }) else {
            throw HealthError.invalidValue("Check at least one item.")
        }
        if let odometer {
            try OdometerManager.record(odometer, at: date, source: .inspection, enteredBy: inspector,
                                       evidence: evidence, vehicle: vehicle, context: context)
        }

        let record = InspectionRecord(date: date, inspectorName: inspector, evidence: evidence,
                                      odometer: odometer, responses: responses)
        context.insert(record)
        record.vehicle = vehicle

        // Moderate and serious findings become (or link to) faults; serious safety-critical findings are critical.
        for response in responses {
            guard let result = response.result, result == .moderate || result == .serious else { continue }
            let severity: FaultSeverity = (result == .serious && response.component.isSafetyCritical) ? .critical : .moderate
            let note = response.note.trimmed
            FaultManager.report(
                category: response.component.faultCategory,
                description: note.isEmpty ? "\(response.component.title): \(result.title.lowercased()) issue found in inspection" : note,
                severity: severity, reportedBy: inspector, evidence: evidence,
                sourceInspectionID: record.id, vehicle: vehicle, context: context, recalculate: false
            )
        }
        VitalScoreManager.snapshot(vehicle, trigger: "Inspection completed", context: context)
        return record
    }

    /// The latest inspection's responses if it is recent enough to use, else a reason it can't be used.
    static func validResponses(
        _ vehicle: Vehicle, now: Date = .now, config: FleetHealthConfig = .standard
    ) -> (responses: [InspectionComponent: InspectionResult]?, problem: String?) {
        guard let latest = vehicle.latestInspection else {
            return (nil, "No driver inspection recorded")
        }
        let age = Calendar.current.dateComponents([.day], from: latest.date, to: now).day ?? 0
        if age > config.inspectionValidityDays {
            return (nil, "Last inspection (\(latest.date.shortDate)) is older than \(config.inspectionValidityDays) days")
        }
        var map: [InspectionComponent: InspectionResult] = [:]
        for response in latest.responses {
            if let result = response.result { map[response.component] = result }
        }
        if map.isEmpty {
            return (nil, "Last inspection has no checked items")
        }
        return (map, nil)
    }
}

// MARK: - Faults & repairs

enum FaultManager {
    /// Reports a fault. Inspection findings link to an existing unresolved fault of the same category
    /// instead of creating a duplicate. Critical faults place a safety hold.
    @discardableResult
    static func report(
        category: FaultCategory, description: String, severity: FaultSeverity, reportedBy: String,
        evidence: EvidenceLevel, sourceInspectionID: UUID? = nil, vehicle: Vehicle, context: ModelContext,
        recalculate: Bool = true
    ) -> VehicleFault {
        let fault: VehicleFault
        if sourceInspectionID != nil,
           let existing = vehicle.faults.first(where: { $0.isUnresolved && $0.category == category }) {
            if severity.value > existing.severity.value { existing.severity = severity }
            fault = existing
        } else {
            fault = VehicleFault(category: category, descriptionText: description, severity: severity,
                                 reportedBy: reportedBy, evidence: evidence, sourceInspectionID: sourceInspectionID)
            context.insert(fault)
            fault.vehicle = vehicle
        }

        if fault.severity == .critical {
            SafetyManager.placeHold(
                on: vehicle,
                reason: "\(fault.category.title): \(fault.descriptionText)",
                faultID: fault.id, inspectionID: sourceInspectionID, context: context
            )
        }
        if recalculate {
            VitalScoreManager.snapshot(vehicle, trigger: "Fault reported", context: context)
        }
        return fault
    }

    static func recordRepair(
        _ fault: VehicleFault, date: Date, work: String, provider: String, cost: Double, odometer: Double?,
        enteredBy: String, verification: EvidenceLevel, vehicle: Vehicle, context: ModelContext
    ) throws {
        if let odometer {
            try OdometerManager.record(odometer, at: date, source: .maintenance, enteredBy: enteredBy,
                                       evidence: verification, vehicle: vehicle, context: context)
        }
        fault.repairDate = date
        fault.repairWork = work
        fault.repairProvider = provider
        fault.repairCost = cost
        fault.repairOdometer = odometer
        fault.status = .repaired

        // Repair spend flows into maintenance spend and reports.
        if cost > 0 {
            let log = MaintenanceLog(
                date: date, serviceType: .repair,
                descriptionText: "\(fault.category.title) repair: \(work)",
                odometerAtService: odometer ?? vehicle.odometerKm, cost: cost, vendorName: provider
            )
            log.faultID = fault.id
            log.verification = verification
            log.enteredBy = enteredBy
            context.insert(log)
            log.vehicle = vehicle
        }

        if verification.isVerified {
            try verify(fault, by: enteredBy, evidence: verification, vehicle: vehicle, context: context)
        } else {
            VitalScoreManager.snapshot(vehicle, trigger: "Repair recorded", context: context)
        }
    }

    /// The penalty is removed only here, after a recorded repair is verified.
    static func verify(_ fault: VehicleFault, by person: String, evidence: EvidenceLevel,
                       vehicle: Vehicle, context: ModelContext) throws {
        guard fault.status == .repaired, fault.repairDate != nil else { throw HealthError.repairNotRecorded }
        guard evidence.isVerified else { throw HealthError.invalidValue("Verification must be by the owner or a mechanic.") }
        fault.status = .verified
        fault.verifiedAt = .now
        fault.verifiedBy = person
        fault.verificationEvidence = evidence
        VitalScoreManager.snapshot(vehicle, trigger: "Repair verified", context: context)
    }
}

// MARK: - Safety holds

enum SafetyManager {
    static func placeHold(on vehicle: Vehicle, reason: String, faultID: UUID?, inspectionID: UUID?, context: ModelContext) {
        if let faultID, vehicle.safetyHolds.contains(where: { $0.isActive && $0.sourceFaultID == faultID }) {
            return
        }
        let hold = SafetyHold(reason: reason, sourceFaultID: faultID, sourceInspectionID: inspectionID)
        context.insert(hold)
        hold.vehicle = vehicle
    }

    /// Why a hold can't be cleared yet, if anything.
    static func clearanceBlocker(_ hold: SafetyHold, vehicle: Vehicle) -> String? {
        guard let faultID = hold.sourceFaultID,
              let fault = vehicle.faults.first(where: { $0.id == faultID }),
              fault.isUnresolved
        else { return nil }
        return fault.status == .repaired
            ? "Verify the \(fault.category.title.lowercased()) repair before clearing this hold."
            : "Record and verify the \(fault.category.title.lowercased()) repair before clearing this hold."
    }

    static func clear(
        _ hold: SafetyHold, inspector: String, inspectionDate: Date, notes: String, authorizedBy: String,
        vehicle: Vehicle, context: ModelContext
    ) throws {
        if let blocker = clearanceBlocker(hold, vehicle: vehicle) { throw HealthError.holdBlocked(blocker) }
        guard !inspector.trimmed.isEmpty, !authorizedBy.trimmed.isEmpty else { throw HealthError.missingClearanceDetails }
        hold.isActive = false
        hold.clearedAt = .now
        hold.clearedBy = authorizedBy.trimmed
        hold.clearanceInspector = inspector.trimmed
        hold.clearanceInspectionDate = inspectionDate
        hold.clearanceNotes = notes.trimmed
        VitalScoreManager.snapshot(vehicle, trigger: "Safety hold cleared", context: context)
    }
}

// MARK: - Vital score

enum VitalScoreManager {
    static func input(for vehicle: Vehicle, now: Date = .now, config: FleetHealthConfig = .standard) -> VitalScoreInput {
        let odometer = OdometerManager.currentForCalculations(vehicle, now: now, config: config)
        let inspection = InspectionManager.validResponses(vehicle, now: now, config: config)
        let calendar = Calendar.current

        return VitalScoreInput(
            maintenance: vehicle.activeSchedules.map { schedule in
                VitalScoreInput.MaintenanceItem(
                    name: schedule.displayName,
                    lastServiceOdometer: schedule.lastServiceOdometer,
                    intervalKm: schedule.intervalKm,
                    daysSinceService: calendar.dateComponents(
                        [.day], from: calendar.startOfDay(for: schedule.lastServiceDate), to: calendar.startOfDay(for: now)
                    ).day,
                    intervalDays: schedule.intervalDays
                )
            },
            currentOdometer: odometer.value,
            odometerProblem: odometer.problem,
            fuelSegments: FuelManager.segments(vehicle),
            fuelUnitSymbol: FuelUnit.unit(for: vehicle.fuelType).symbol,
            inspection: inspection.responses,
            inspectionProblem: inspection.problem,
            unresolvedFaults: vehicle.unresolvedFaults.map {
                VitalScoreInput.Fault(title: $0.category.title, severity: $0.severity.value, daysOpen: $0.daysOpen(asOf: now))
            }
        )
    }

    static func evaluate(_ vehicle: Vehicle, now: Date = .now, config: FleetHealthConfig = .standard) -> VitalScoreResult {
        VitalScoreEngine.evaluate(input(for: vehicle, now: now, config: config), config: config)
    }

    /// Stores a history record when the result changed, so the trend is preserved without duplicates.
    static func snapshot(_ vehicle: Vehicle, trigger: String, context: ModelContext, now: Date = .now) {
        let result = evaluate(vehicle, now: now)
        let penalties = VitalCategory.allCases.map { result.category($0)?.penalty }

        if let last = vehicle.vitalScoreRecords.max(by: { $0.computedAt < $1.computedAt }) {
            let lastPenalties = [last.maintenancePenalty, last.fuelPenalty, last.inspectionPenalty, last.repairPenalty]
            let samePenalties = zip(penalties, lastPenalties).allSatisfy { lhs, rhs in
                switch (lhs, rhs) {
                case (nil, nil): true
                case (let a?, let b?): abs(a - b) < 0.01
                default: false
                }
            }
            if last.score == result.score && samePenalties && last.isProvisional == result.isProvisional {
                return
            }
        }

        let record = VitalScoreRecord(
            computedAt: now, score: result.score,
            maintenancePenalty: penalties[0], fuelPenalty: penalties[1],
            inspectionPenalty: penalties[2], repairPenalty: penalties[3],
            coverage: result.coverage, statusTitle: result.status.title,
            isProvisional: result.isProvisional, trigger: trigger
        )
        context.insert(record)
        record.vehicle = vehicle
    }
}

extension Vehicle {
    /// Live VVS from current records. History is kept separately in `vitalScoreRecords`.
    var vitalScore: VitalScoreResult {
        VitalScoreManager.evaluate(self)
    }

    /// The most pressing upcoming service: most urgent status first, then soonest.
    func nextService(now: Date = .now) -> NextService? {
        activeSchedules
            .map { NextService(schedule: $0, evaluation: MaintenanceManager.evaluation(for: $0, vehicle: self, now: now)) }
            .min { lhs, rhs in
                if lhs.evaluation.status != rhs.evaluation.status { return lhs.evaluation.status > rhs.evaluation.status }
                return (lhs.evaluation.remainingDays ?? Int.max) < (rhs.evaluation.remainingDays ?? Int.max)
            }
    }

    /// The latest service or repair on record.
    var lastService: MaintenanceLog? {
        maintenanceLogs.max { $0.date < $1.date }
    }
}

struct NextService {
    let schedule: MaintenanceSchedule
    let evaluation: ScheduleEvaluation

    /// e.g. "Engine Oil · 820 km left · 12 days left", or "Engine Oil · Overdue · 340 km over".
    var summary: String {
        var parts = [schedule.displayName]
        if evaluation.status >= .due { parts.append(evaluation.status.title) }
        if let km = evaluation.remainingKm {
            parts.append(km >= 0 ? "\(ServicePing.km(km)) left" : "\(ServicePing.km(-km)) over")
        }
        if let days = evaluation.remainingDays {
            parts.append(days >= 0 ? "\(days) day\(days == 1 ? "" : "s") left" : "\(-days) day\(days == -1 ? "" : "s") late")
        }
        return parts.joined(separator: " · ")
    }
}
