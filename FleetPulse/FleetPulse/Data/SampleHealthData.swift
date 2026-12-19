import Foundation
import SwiftData

/// Demo records for ServicePing and the Vehicle Vital Score. Each of the five demo slots is set up to
/// show a different situation, so every status and rule is visible after loading demo data:
/// 1. one component approaching service, clean inspection
/// 2. urgent inspections due, minor open fault, fuel efficiency down ~18%
/// 3. stale odometer (provisional score), engine oil overdue by time, repair awaiting verification
/// 4. serious tyre defect from today's inspection → critical fault → DO NOT DISPATCH hold
/// 5. a component due today, partial inspection (2 items not checked)
extension SampleData {
    static func seedHealth(fleet: [Vehicle], context: ModelContext, now: Date = .now) {
        let calendar = Calendar.current
        func day(_ offset: Int) -> Date {
            let base = calendar.date(byAdding: .day, value: offset, to: now) ?? now
            return calendar.date(bySettingHour: 10, minute: 0, second: 0, of: base) ?? base
        }

        let dailyKm: [Double] = [90, 210, 160, 240, 120]
        let fuelDrop: [Double] = [0.02, 0.18, 0.03, 0.01, 0.04]

        for (index, vehicle) in fleet.enumerated() where index < 5 {
            let current = vehicle.odometerKm
            let perDay = dailyKm[index]

            // ---- Odometer history (slot 3 stops 20 days ago, so it is stale) ----
            let readingDays = index == 2 ? [-40, -33, -27, -20] : [-28, -21, -14, -7, -1]
            for offset in readingDays {
                let lastOffset = readingDays.last ?? 0
                let km = current - perDay * Double(lastOffset - offset)
                let reading = OdometerReading(reading: max(km, 0), recordedAt: day(offset), source: .manual,
                                              enteredBy: "Demo data", evidence: .ownerVerified)
                context.insert(reading)
                reading.vehicle = vehicle
            }

            // ---- Schedules: 50% used by distance, 40% by time, then one scenario per slot ----
            for component in ServiceComponent.allCases where component != .custom {
                guard let interval = SuggestedIntervals.interval(for: component, type: vehicle.vehicleType, fuel: vehicle.fuelType)
                else { continue }
                var remainingKm = (interval.km ?? 0) * 0.5
                var remainingDays = Int(Double(interval.days ?? 0) * 0.6)

                switch (index, component) {
                case (0, .engineOil), (0, .oilFilter): remainingKm = 800; remainingDays = 40
                case (1, .brakeInspection): remainingKm = 250
                case (1, .tyreInspection): remainingDays = 5
                case (2, .engineOil), (2, .oilFilter): remainingDays = -10
                case (3, .coolant): remainingDays = 20
                case (4, .airFilter): remainingDays = 0
                default: break
                }
                // EVs lack engine-oil items; give their first component the slot's scenario instead.
                if index == 0, vehicle.fuelType == .electric, component == .brakeInspection { remainingKm = 800; remainingDays = 40 }
                if index == 4, vehicle.fuelType == .electric, component == .tyreInspection { remainingDays = 0 }

                let lastOdometer = interval.km.map { max(current - ($0 - remainingKm), 0) }
                let lastDate = interval.days.flatMap { calendar.date(byAdding: .day, value: remainingDays - $0, to: calendar.startOfDay(for: now)) } ?? day(-30)
                let schedule = MaintenanceSchedule(
                    component: component, intervalKm: interval.km, intervalDays: interval.days,
                    intervalSource: .suggested, lastServiceDate: lastDate, lastServiceOdometer: lastOdometer
                )
                context.insert(schedule)
                schedule.vehicle = vehicle
            }

            // ---- Fuel: six full-tank fills, the last two showing the slot's efficiency drop ----
            let baseline = demoMileage(vehicle)
            let fillDays = [-55, -45, -35, -25, -15, -5]
            let unit = FuelUnit.unit(for: vehicle.fuelType)
            var previousOdometer: Double?
            // Slot 3 hasn't moved since its last reading 20 days ago, so its fills are shifted back too.
            let shift = index == 2 ? 20 : 0
            for (fill, offset) in fillDays.enumerated() {
                let odometer = current - perDay * Double(-offset)
                guard odometer > 0 else { continue }
                let mileage = fill >= 4 ? baseline * (1 - fuelDrop[index]) : baseline * (1 + Double(fill % 2) * 0.02)
                let quantity = previousOdometer.map { ((odometer - $0) / mileage * 10).rounded() / 10 } ?? (perDay * 7 / baseline).rounded()
                let record = FuelRecord(
                    date: day(offset - shift), odometer: odometer, quantity: quantity, unit: unit, isFullTank: true,
                    amount: (quantity * pricePerUnit(unit)).rounded(), fuelType: vehicle.fuelType,
                    enteredBy: "Demo data", evidence: .receiptSupported
                )
                context.insert(record)
                record.vehicle = vehicle
                previousOdometer = odometer
            }
        }

        guard fleet.count >= 5 else { return }

        func addInspection(_ vehicle: Vehicle, daysAgo: Int, inspector: String, overrides: [InspectionComponent: InspectionResult?]) {
            let responses = InspectionComponent.allCases.map { component -> InspectionResponse in
                let result: InspectionResult? = overrides.keys.contains(component) ? (overrides[component] ?? nil) : .passed
                return InspectionResponse(component: component, result: result)
            }
            let record = InspectionRecord(date: day(-daysAgo), inspectorName: inspector, evidence: .driverEntered,
                                          odometer: nil, responses: responses)
            context.insert(record)
            record.vehicle = vehicle
        }

        // Slot 1: clean inspection.
        addInspection(fleet[0], daysAgo: 2, inspector: "Ramesh Negi", overrides: [:])

        // Slot 2: minor brake finding and a minor lights fault open for 10 days.
        addInspection(fleet[1], daysAgo: 1, inspector: "Suresh Rawat", overrides: [.brakes: .minor])
        let lightsFault = VehicleFault(category: .lights, descriptionText: "Left indicator flickering",
                                       severity: .minor, reportedAt: day(-10), reportedBy: "Imran Khan", evidence: .driverEntered)
        context.insert(lightsFault)
        lightsFault.vehicle = fleet[1]

        // Slot 3: last inspection is 20 days old (too old to score) and a repair awaits verification.
        addInspection(fleet[2], daysAgo: 20, inspector: "Vikram Thakur", overrides: [.fluidLeakage: .moderate])
        let leak = VehicleFault(category: .fluidLeak, descriptionText: "Oil seepage near gearbox",
                                severity: .moderate, reportedAt: day(-20), reportedBy: "Vikram Thakur", evidence: .driverEntered)
        leak.status = .repaired
        leak.repairDate = day(-3)
        leak.repairWork = "Replaced gearbox output seal"
        leak.repairProvider = "Sharma Motors"
        leak.repairCost = 3_200
        context.insert(leak)
        leak.vehicle = fleet[2]

        // Slot 4: today's inspection finds a serious tyre defect → critical fault → safety hold (via the real rules).
        let tyreResponses = InspectionComponent.allCases.map { component in
            InspectionResponse(component: component, result: component == .tyres ? .serious : .passed,
                               note: component == .tyres ? "Sidewall cut on rear left tyre, cord visible" : "")
        }
        _ = try? InspectionManager.submit(responses: tyreResponses, inspector: "Anil Joshi", evidence: .driverEntered,
                                          odometer: nil, vehicle: fleet[3], context: context)

        // Slot 5: partial inspection (mirrors and horn not checked).
        addInspection(fleet[4], daysAgo: 3, inspector: "Vikram Thakur", overrides: [.mirrors: nil, .horn: nil])

        for vehicle in fleet {
            VitalScoreManager.snapshot(vehicle, trigger: "Demo data loaded", context: context, now: now)
        }
    }

    /// Rough real-world efficiency so demo fuel numbers look plausible for each vehicle type.
    private static func demoMileage(_ vehicle: Vehicle) -> Double {
        if vehicle.fuelType == .electric {
            return vehicle.vehicleType == .cargoTwoWheeler ? 25 : (vehicle.vehicleType.carriesPassengers ? 7 : 9)
        }
        if vehicle.fuelType == .cng { return vehicle.vehicleType == .cargoThreeWheeler ? 30 : 24 }
        switch vehicle.vehicleType {
        case .hcv, .trailer, .tanker, .reefer: return 3.5
        case .seaterBus, .sleeperBus: return 4
        case .lcv, .miniBus: return 8
        case .miniTruck, .tempoTraveller: return 12
        case .suv, .muv, .luxury: return 13
        case .hatchback, .sedan: return 18
        case .cargoTwoWheeler: return 45
        case .cargoThreeWheeler, .autoRickshaw: return 28
        }
    }

    private static func pricePerUnit(_ unit: FuelUnit) -> Double {
        switch unit {
        case .liters: 92
        case .kilograms: 80
        case .kilowattHours: 12
        }
    }
}
