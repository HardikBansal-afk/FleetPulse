import Foundation

// MARK: - Configuration

/// Tunable thresholds. Values not fixed by the specification are marked as product assumptions.
nonisolated struct FleetHealthConfig: Sendable {
    // ServicePing alert thresholds (from the specification; configurable).
    var approachingKm: Double = 1_000
    var approachingDays: Int = 30
    var urgentKm: Double = 300
    var urgentDays: Int = 7
    /// Kilometres past the due point that still count as "Due" rather than "Overdue". The spec
    /// separates "limit reached" from "limit passed"; 0 applies that literally.
    var dueToleranceKm: Double = 0

    // Data-quality rules (product assumptions; adjust after piloting with fleet owners).
    var staleOdometerDays: Int = 14
    var inspectionValidityDays: Int = 14
    var predictionWindowDays: Int = 30
    var minPredictionSpanDays: Int = 7
    var minBaselineFuelSegments: Int = 3
    var recentFuelSegments: Int = 2

    static let standard = FleetHealthConfig()
}

// MARK: - Inputs

nonisolated struct VitalScoreInput: Sendable {
    nonisolated struct MaintenanceItem: Sendable {
        var name: String
        var lastServiceOdometer: Double?
        var intervalKm: Double?
        var daysSinceService: Int?
        var intervalDays: Int?
    }

    /// One full-tank-to-full-tank segment.
    nonisolated struct FuelSegment: Sendable {
        var distanceKm: Double
        var fuelConsumed: Double
    }

    nonisolated struct Fault: Sendable {
        var title: String
        var severity: Double
        var daysOpen: Int
    }

    var maintenance: [MaintenanceItem] = []
    /// `nil` when the odometer is missing, invalid or stale; distance-based usage is then skipped.
    var currentOdometer: Double?
    var odometerProblem: String?
    /// Chronological, oldest first.
    var fuelSegments: [FuelSegment] = []
    var fuelUnitSymbol = "L"
    /// `nil` when there is no valid (recent) inspection. Components missing from the dictionary were not checked.
    var inspection: [InspectionComponent: InspectionResult]?
    var inspectionProblem: String?
    var unresolvedFaults: [Fault] = []
}

// MARK: - Outputs

nonisolated enum VitalCategory: String, CaseIterable, Sendable {
    case maintenance, fuel, inspection, repairs

    var title: String {
        switch self {
        case .maintenance: "Maintenance Risk"
        case .fuel: "Fuel Efficiency Risk"
        case .inspection: "Driver Inspection Risk"
        case .repairs: "Unresolved Repair Risk"
        }
    }

    var maxPenalty: Double {
        switch self {
        case .maintenance: 25
        case .fuel: 20
        case .inspection: 30
        case .repairs: 25
        }
    }
}

nonisolated enum VitalStatus: String, Sendable {
    case good, monitor, attention, highRisk, insufficient

    var title: String {
        switch self {
        case .good: "Good Recorded Condition"
        case .monitor: "Monitor"
        case .attention: "Attention Required"
        case .highRisk: "High Recorded Risk"
        case .insufficient: "Insufficient Data"
        }
    }

    static func classify(_ score: Int) -> VitalStatus {
        switch score {
        case 85...: .good
        case 70..<85: .monitor
        case 50..<70: .attention
        default: .highRisk
        }
    }
}

nonisolated enum VitalConfidence: String, Sendable {
    /// Every category had usable data.
    case complete
    /// At least one category could not be scored; the score may understate risk.
    case provisional
    /// Essential data (maintenance and inspection) is missing; no score is shown.
    case insufficient
}

nonisolated struct VitalCategoryResult: Sendable {
    var category: VitalCategory
    /// `nil` = not scored because reliable data is unavailable. Never shown as zero risk.
    var penalty: Double?
    /// 0…1, used for data coverage.
    var completeness: Double
    var detail: String
}

nonisolated struct VitalScoreResult: Sendable {
    var score: Int?
    var rawScore: Double?
    var categories: [VitalCategoryResult]
    var coverage: Double
    var status: VitalStatus
    var confidence: VitalConfidence
    var reasons: [String]
    var missing: [String]
    var recommendedAction: String

    func category(_ category: VitalCategory) -> VitalCategoryResult? {
        categories.first { $0.category == category }
    }

    var isProvisional: Bool { confidence != .complete }
}

// MARK: - Engine

nonisolated enum VitalScoreEngine {
    static func clip(_ value: Double, _ lower: Double = 0, _ upper: Double = 1) -> Double {
        min(max(value, lower), upper)
    }

    static func evaluate(_ input: VitalScoreInput, config: FleetHealthConfig = .standard) -> VitalScoreResult {
        let maintenance = maintenanceRisk(input)
        let fuel = fuelRisk(input, config: config)
        let inspection = inspectionRisk(input)
        let repairs = repairRisk(input)
        let categories = [maintenance.result, fuel.result, inspection.result, repairs.result]

        let coverage = 100 * categories.reduce(0) { $0 + $1.category.maxPenalty * $1.completeness }
            / VitalCategory.allCases.reduce(0) { $0 + $1.maxPenalty }

        var missing = maintenance.missing + fuel.missing + inspection.missing
        if let problem = input.odometerProblem { missing.insert(problem, at: 0) }

        let essentialMissing = maintenance.result.penalty == nil && inspection.result.penalty == nil
        let anyUnscored = categories.contains { $0.penalty == nil }
        let confidence: VitalConfidence = essentialMissing ? .insufficient : (anyUnscored ? .provisional : .complete)

        let totalPenalty = categories.compactMap(\.penalty).reduce(0, +)
        let raw: Double? = confidence == .insufficient ? nil : max(0, 100 - totalPenalty)
        let score = raw.map { Int($0.rounded()) }
        let status = score.map(VitalStatus.classify) ?? .insufficient

        let reasons = categories
            .filter { ($0.penalty ?? 0) >= 0.5 }
            .sorted { ($0.penalty ?? 0) > ($1.penalty ?? 0) }
            .map { "\($0.category.title): −\(format($0.penalty ?? 0)) — \($0.detail)" }

        return VitalScoreResult(
            score: score,
            rawScore: raw,
            categories: categories,
            coverage: coverage,
            status: status,
            confidence: confidence,
            reasons: reasons,
            missing: missing,
            recommendedAction: recommendedAction(
                maintenance: maintenance, fuel: fuel, inspection: inspection, repairs: repairs,
                confidence: confidence, missing: missing
            )
        )
    }

    // MARK: A. Maintenance — 25

    nonisolated struct MaintenanceOutcome {
        var result: VitalCategoryResult
        var missing: [String]
        var drivingItem: String?
    }

    /// Usage of one service item: U = max(U_k, U_t). Returns nil when neither part can be computed.
    static func usage(_ item: VitalScoreInput.MaintenanceItem, currentOdometer: Double?) -> (value: Double, kmPart: Double?, timePart: Double?)? {
        var kmPart: Double?
        if let current = currentOdometer, let last = item.lastServiceOdometer,
           let interval = item.intervalKm, interval > 0, current >= last {
            kmPart = (current - last) / interval
        }
        var timePart: Double?
        if let days = item.daysSinceService, let interval = item.intervalDays, interval > 0, days >= 0 {
            timePart = Double(days) / Double(interval)
        }
        guard let value = [kmPart, timePart].compactMap({ $0 }).max() else { return nil }
        return (value, kmPart, timePart)
    }

    static func maintenancePenalty(usage: Double) -> Double {
        25 * clip((usage - 0.8) / 0.2)
    }

    static func maintenanceRisk(_ input: VitalScoreInput) -> MaintenanceOutcome {
        guard !input.maintenance.isEmpty else {
            return MaintenanceOutcome(
                result: VitalCategoryResult(category: .maintenance, penalty: nil, completeness: 0,
                                            detail: "No maintenance schedule recorded"),
                missing: ["Maintenance schedule and last service details"]
            )
        }

        var completenessSum = 0.0
        var missing: [String] = []
        var worst: (name: String, usage: Double, kmPart: Double?, timePart: Double?)?

        for item in input.maintenance {
            let hasKmInterval = (item.intervalKm ?? 0) > 0
            let hasTimeInterval = (item.intervalDays ?? 0) > 0
            let computed = usage(item, currentOdometer: input.currentOdometer)

            let kmOK = computed?.kmPart != nil
            let timeOK = computed?.timePart != nil
            switch (hasKmInterval, hasTimeInterval) {
            case (true, true): completenessSum += (kmOK ? 0.5 : 0) + (timeOK ? 0.5 : 0)
            case (true, false): completenessSum += kmOK ? 1 : 0
            case (false, true): completenessSum += timeOK ? 1 : 0
            case (false, false): break
            }
            if hasKmInterval && !kmOK && item.lastServiceOdometer == nil {
                missing.append("\(item.name): last service odometer")
            }
            if !hasKmInterval && !hasTimeInterval {
                missing.append("\(item.name): service interval")
            }

            if let computed, computed.value > (worst?.usage ?? -1) {
                worst = (item.name, computed.value, computed.kmPart, computed.timePart)
            }
        }

        let completeness = completenessSum / Double(input.maintenance.count)
        guard let worst else {
            return MaintenanceOutcome(
                result: VitalCategoryResult(category: .maintenance, penalty: nil, completeness: completeness,
                                            detail: "Service usage can't be calculated"),
                missing: missing
            )
        }

        let basis: String
        if let km = worst.kmPart, let time = worst.timePart {
            basis = km >= time ? "by distance" : "by time"
        } else {
            basis = worst.kmPart != nil ? "by distance" : "by time"
        }
        let percent = Int((worst.usage * 100).rounded())
        return MaintenanceOutcome(
            result: VitalCategoryResult(
                category: .maintenance,
                penalty: maintenancePenalty(usage: worst.usage),
                completeness: completeness,
                detail: "\(worst.name) at \(percent)% of its interval (\(basis))"
            ),
            missing: missing,
            drivingItem: worst.name
        )
    }

    // MARK: B. Fuel efficiency — 20

    nonisolated struct FuelOutcome {
        var result: VitalCategoryResult
        var missing: [String]
    }

    static func fuelPenalty(deterioration: Double) -> Double {
        20 * clip(deterioration / 0.30)
    }

    static func mileage(_ segments: ArraySlice<VitalScoreInput.FuelSegment>) -> Double? {
        let distance = segments.reduce(0) { $0 + $1.distanceKm }
        let fuel = segments.reduce(0) { $0 + $1.fuelConsumed }
        return fuel > 0 && distance > 0 ? distance / fuel : nil
    }

    static func fuelRisk(_ input: VitalScoreInput, config: FleetHealthConfig) -> FuelOutcome {
        let segments = input.fuelSegments.filter { $0.distanceKm > 0 && $0.fuelConsumed > 0 }
        let needed = config.minBaselineFuelSegments + config.recentFuelSegments

        guard segments.count >= needed else {
            return FuelOutcome(
                result: VitalCategoryResult(
                    category: .fuel, penalty: nil,
                    completeness: Double(segments.count) / Double(needed),
                    detail: "Needs \(needed) full-tank segments (has \(segments.count))"
                ),
                missing: ["Fuel history: \(needed - segments.count) more full-tank fill\(needed - segments.count == 1 ? "" : "s") needed"]
            )
        }

        let recent = segments.suffix(config.recentFuelSegments)
        let baseline = segments.dropLast(config.recentFuelSegments)
        guard let baseMileage = mileage(baseline), let recentMileage = mileage(recent) else {
            return FuelOutcome(
                result: VitalCategoryResult(category: .fuel, penalty: nil, completeness: 0,
                                            detail: "Fuel records are not usable"),
                missing: ["Valid fuel records"]
            )
        }

        let deterioration = max(0, (baseMileage - recentMileage) / baseMileage)
        let unit = "km/\(input.fuelUnitSymbol)"
        let detail = deterioration > 0
            ? "Recent \(format(recentMileage)) \(unit) vs baseline \(format(baseMileage)) \(unit) (−\(Int((deterioration * 100).rounded()))%)"
            : "Recent \(format(recentMileage)) \(unit), at or above baseline \(format(baseMileage)) \(unit)"
        return FuelOutcome(
            result: VitalCategoryResult(category: .fuel, penalty: fuelPenalty(deterioration: deterioration),
                                        completeness: 1, detail: detail),
            missing: []
        )
    }

    // MARK: C. Driver inspection — 30

    nonisolated struct InspectionOutcome {
        var result: VitalCategoryResult
        var missing: [String]
        var worstComponent: InspectionComponent?
    }

    static func inspectionRisk(_ input: VitalScoreInput) -> InspectionOutcome {
        let totalWeight = InspectionComponent.allCases.reduce(0) { $0 + $1.weight }

        guard let responses = input.inspection, !responses.isEmpty else {
            return InspectionOutcome(
                result: VitalCategoryResult(category: .inspection, penalty: nil, completeness: 0,
                                            detail: input.inspectionProblem ?? "No valid inspection"),
                missing: [input.inspectionProblem ?? "A recent driver inspection"]
            )
        }

        // Only answered components count; unchecked components are reported, never treated as passed.
        let answered = InspectionComponent.allCases.filter { responses[$0] != nil }
        let answeredWeight = answered.reduce(0) { $0 + $1.weight }
        let weighted = answered.reduce(0) { $0 + $1.weight * (responses[$1]?.severity ?? 0) }
        let penalty = 30 * weighted / answeredWeight

        let unchecked = InspectionComponent.allCases.filter { responses[$0] == nil }
        let worst = answered
            .filter { (responses[$0]?.severity ?? 0) > 0 }
            .max { $0.weight * (responses[$0]?.severity ?? 0) < $1.weight * (responses[$1]?.severity ?? 0) }

        var detail = worst.map { "\($0.title): \(responses[$0]?.title ?? "")" } ?? "All checked items passed"
        if !unchecked.isEmpty { detail += " · \(unchecked.count) not checked" }

        return InspectionOutcome(
            result: VitalCategoryResult(category: .inspection, penalty: penalty,
                                        completeness: answeredWeight / totalWeight, detail: detail),
            missing: unchecked.isEmpty ? [] : ["Inspection not checked: " + unchecked.map(\.title).joined(separator: ", ")],
            worstComponent: worst
        )
    }

    // MARK: D. Unresolved repairs — 25

    nonisolated struct RepairOutcome {
        var result: VitalCategoryResult
    }

    /// r = min(1, severity × (1 + min(daysOpen / 30, 1)))
    static func faultRisk(severity: Double, daysOpen: Int) -> Double {
        let age = 1 + min(Double(max(daysOpen, 0)) / 30, 1)
        return min(1, severity * age)
    }

    static func repairPenalty(_ faults: [VitalScoreInput.Fault]) -> Double {
        let survival = faults.reduce(1.0) { $0 * (1 - faultRisk(severity: $1.severity, daysOpen: $1.daysOpen)) }
        return 25 * (1 - survival)
    }

    static func repairRisk(_ input: VitalScoreInput) -> RepairOutcome {
        let faults = input.unresolvedFaults
        let detail: String
        if faults.isEmpty {
            detail = "No unresolved faults recorded"
        } else {
            let oldest = faults.map(\.daysOpen).max() ?? 0
            detail = "\(faults.count) unresolved fault\(faults.count == 1 ? "" : "s"), oldest open \(oldest) day\(oldest == 1 ? "" : "s")"
        }
        // Assumption: the fault log is always "known" (no faults recorded = none reported), so completeness is 1.
        return RepairOutcome(result: VitalCategoryResult(
            category: .repairs, penalty: repairPenalty(faults), completeness: 1, detail: detail
        ))
    }

    // MARK: Recommendation

    private static func recommendedAction(
        maintenance: MaintenanceOutcome, fuel: FuelOutcome, inspection: InspectionOutcome,
        repairs: RepairOutcome, confidence: VitalConfidence, missing: [String]
    ) -> String {
        if confidence == .insufficient {
            return "Record a driver inspection and the last service details to calculate a score."
        }
        let ranked = [maintenance.result, fuel.result, inspection.result, repairs.result]
            .filter { ($0.penalty ?? 0) >= 2 }
            .sorted { ($0.penalty ?? 0) > ($1.penalty ?? 0) }
        guard let top = ranked.first else {
            return confidence == .provisional
                ? "No recorded risks. Add the missing data to confirm the score."
                : "No action needed. Keep inspections and service records up to date."
        }
        switch top.category {
        case .maintenance:
            return "Schedule \(maintenance.drivingItem?.lowercased() ?? "the due") service."
        case .fuel:
            return "Investigate the drop in fuel efficiency (tyre pressure, air filter, injectors, driving pattern)."
        case .inspection:
            return "Inspect and fix \(inspection.worstComponent?.title.lowercased() ?? "the reported items") before the next trip."
        case .repairs:
            return "Complete and verify repairs for the open faults."
        }
    }

    static func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
}
