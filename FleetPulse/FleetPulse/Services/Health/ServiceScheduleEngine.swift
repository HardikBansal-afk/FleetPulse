import Foundation

nonisolated enum ServiceStatus: Int, Comparable, CaseIterable, Sendable {
    case normal, approaching, urgent, due, overdue

    static func < (lhs: ServiceStatus, rhs: ServiceStatus) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .normal: "Normal"
        case .approaching: "Approaching"
        case .urgent: "Urgent"
        case .due: "Due"
        case .overdue: "Overdue"
        }
    }
}

nonisolated struct ScheduleInput: Sendable {
    var lastServiceDate: Date
    var lastServiceOdometer: Double?
    var intervalKm: Double?
    var intervalDays: Int?
    /// `nil` when the odometer is missing or stale; distance is then not evaluated.
    var currentOdometer: Double?
    /// `nil` when there isn't enough recent odometer history for a distance-based prediction.
    var averageDailyKm: Double?
    var today: Date
}

nonisolated struct ScheduleEvaluation: Sendable {
    var nextServiceKm: Double?
    var nextServiceDate: Date?
    var remainingKm: Double?
    var remainingDays: Int?
    var predictedServiceDate: Date?
    var status: ServiceStatus
    var isDue: Bool
    /// True when a km interval exists but couldn't be checked (missing/stale odometer).
    var distanceUnavailable: Bool
}

nonisolated enum ServiceScheduleEngine {
    static func evaluate(_ input: ScheduleInput, config: FleetHealthConfig = .standard, calendar: Calendar = .current) -> ScheduleEvaluation {
        // Next Service KM = Last Service KM + Interval KM; Remaining KM = Next − Current
        var nextKm: Double?
        if let last = input.lastServiceOdometer, let interval = input.intervalKm, interval > 0 {
            nextKm = last + interval
        }
        var remainingKm: Double?
        if let nextKm, let current = input.currentOdometer {
            remainingKm = nextKm - current
        }

        // Next Service Date = Last Service Date + Interval; Remaining Days = Next − Today
        var nextDate: Date?
        var remainingDays: Int?
        if let days = input.intervalDays, days > 0,
           let date = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: input.lastServiceDate)) {
            nextDate = date
            remainingDays = calendar.dateComponents([.day], from: calendar.startOfDay(for: input.today), to: date).day
        }

        // Predicted Service Date = Today + MIN(Remaining KM / Avg Daily KM, Remaining Days)
        var predicted: Date?
        var candidateDays: [Double] = []
        if let remainingKm, let average = input.averageDailyKm, average > 0 {
            candidateDays.append(max(remainingKm, 0) / average)
        }
        if let remainingDays {
            candidateDays.append(Double(max(remainingDays, 0)))
        }
        if let soonest = candidateDays.min() {
            predicted = calendar.date(byAdding: .day, value: Int(soonest.rounded(.down)), to: calendar.startOfDay(for: input.today))
        }

        // Most urgent condition wins; overdue is checked before due, due before approaching.
        let status: ServiceStatus
        if (remainingKm.map { $0 < -config.dueToleranceKm } ?? false) || (remainingDays.map { $0 < 0 } ?? false) {
            status = .overdue
        } else if (remainingKm.map { $0 <= 0 } ?? false) || (remainingDays.map { $0 == 0 } ?? false) {
            status = .due
        } else if (remainingKm.map { $0 <= config.urgentKm } ?? false) || (remainingDays.map { $0 <= config.urgentDays } ?? false) {
            status = .urgent
        } else if (remainingKm.map { $0 <= config.approachingKm } ?? false) || (remainingDays.map { $0 <= config.approachingDays } ?? false) {
            status = .approaching
        } else {
            status = .normal
        }

        return ScheduleEvaluation(
            nextServiceKm: nextKm,
            nextServiceDate: nextDate,
            remainingKm: remainingKm,
            remainingDays: remainingDays,
            predictedServiceDate: predicted,
            status: status,
            isDue: status >= .due,
            distanceUnavailable: nextKm != nil && input.currentOdometer == nil
        )
    }

    /// Average daily distance from readings in the observation window, or nil if the history is too short.
    /// `readings` must be valid (non-flagged) and may be in any order.
    static func averageDailyKm(
        readings: [(date: Date, km: Double)], today: Date,
        config: FleetHealthConfig = .standard, calendar: Calendar = .current
    ) -> Double? {
        guard let windowStart = calendar.date(byAdding: .day, value: -config.predictionWindowDays, to: today) else { return nil }
        let window = readings.filter { $0.date >= windowStart && $0.date <= today }.sorted { $0.date < $1.date }
        guard let first = window.first, let last = window.last,
              let latestAge = calendar.dateComponents([.day], from: last.date, to: today).day,
              latestAge <= config.staleOdometerDays
        else { return nil }

        let span = last.date.timeIntervalSince(first.date) / 86_400
        guard span >= Double(config.minPredictionSpanDays), last.km >= first.km else { return nil }
        return (last.km - first.km) / span
    }
}

// MARK: - Suggested intervals

/// Starting-point intervals used when a schedule is first created. They are NOT manufacturer data:
/// every schedule created from these is marked `.suggested` and the UI asks the owner to confirm it
/// against the vehicle's service manual.
nonisolated enum SuggestedIntervals {
    private nonisolated enum Group { case heavy, medium, car, small }

    private static func group(for type: VehicleType) -> Group {
        switch type {
        case .hcv, .trailer, .tanker, .reefer, .seaterBus, .sleeperBus: .heavy
        case .lcv, .miniTruck, .miniBus, .tempoTraveller: .medium
        case .hatchback, .sedan, .suv, .muv, .luxury: .car
        case .cargoTwoWheeler, .cargoThreeWheeler, .autoRickshaw: .small
        }
    }

    /// (km, days) or nil when the component doesn't apply (e.g. engine oil on an EV).
    static func interval(for component: ServiceComponent, type: VehicleType, fuel: FuelType) -> (km: Double?, days: Int?)? {
        if fuel == .electric, [.engineOil, .oilFilter, .airFilter, .fuelFilter].contains(component) {
            return nil
        }
        switch (group(for: type), component) {
        case (_, .custom): return nil

        case (.heavy, .engineOil), (.heavy, .oilFilter): return (20_000, 180)
        case (.heavy, .airFilter), (.heavy, .fuelFilter): return (40_000, 365)
        case (.heavy, .coolant), (.heavy, .gearboxOil), (.heavy, .differentialOil): return (80_000, 730)
        case (.heavy, .brakeInspection): return (10_000, 60)
        case (.heavy, .tyreInspection): return (5_000, 30)

        case (.medium, .engineOil), (.medium, .oilFilter): return (15_000, 180)
        case (.medium, .airFilter), (.medium, .fuelFilter): return (30_000, 365)
        case (.medium, .coolant), (.medium, .gearboxOil), (.medium, .differentialOil): return (60_000, 730)
        case (.medium, .brakeInspection): return (10_000, 90)
        case (.medium, .tyreInspection): return (5_000, 30)

        case (.car, .engineOil), (.car, .oilFilter): return (10_000, 365)
        case (.car, .airFilter): return (20_000, 365)
        case (.car, .fuelFilter), (.car, .coolant): return (40_000, 730)
        case (.car, .gearboxOil): return (60_000, 1_460)
        case (.car, .differentialOil): return nil
        case (.car, .brakeInspection): return (10_000, 180)
        case (.car, .tyreInspection): return (5_000, 90)

        case (.small, .engineOil): return (3_000, 120)
        case (.small, .oilFilter), (.small, .airFilter): return (6_000, 365)
        case (.small, .fuelFilter), (.small, .coolant), (.small, .gearboxOil), (.small, .differentialOil): return nil
        case (.small, .brakeInspection): return (3_000, 90)
        case (.small, .tyreInspection): return (3_000, 60)
        }
    }
}
