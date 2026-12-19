import Foundation
import Testing
@testable import FleetPulse

/// Checks the calculation engines against the worked numbers in the VVS & ServicePing specification.
/// Add a Unit Testing Bundle target named "FleetPulseTests" in Xcode and include this folder.
struct VitalScoreEngineTests {
    private func approx(_ a: Double?, _ b: Double, tolerance: Double = 0.01) -> Bool {
        guard let a else { return false }
        return abs(a - b) < tolerance
    }

    @Test("Maintenance penalty matches the spec table", arguments: [
        (0.79, 0.0), (0.80, 0.0), (0.85, 6.25), (0.90, 12.5), (0.95, 18.75), (1.00, 25.0), (1.30, 25.0)
    ])
    func maintenancePenalty(usage: Double, expected: Double) {
        #expect(approx(VitalScoreEngine.maintenancePenalty(usage: usage), expected))
    }

    @Test("Whichever interval is reached first drives maintenance usage")
    func usageTakesMax() {
        let item = VitalScoreInput.MaintenanceItem(name: "Engine Oil", lastServiceOdometer: 50_000,
                                                   intervalKm: 50_000, daysSinceService: 170, intervalDays: 180)
        let usage = VitalScoreEngine.usage(item, currentOdometer: 95_000)
        #expect(approx(usage?.value, 170.0 / 180.0))
    }

    @Test("An odometer below the last service reading is ignored, not used")
    func invalidOdometerIgnored() {
        let item = VitalScoreInput.MaintenanceItem(name: "Engine Oil", lastServiceOdometer: 50_000,
                                                   intervalKm: 50_000, daysSinceService: 90, intervalDays: 180)
        let usage = VitalScoreEngine.usage(item, currentOdometer: 40_000)
        #expect(usage?.kmPart == nil)
        #expect(approx(usage?.value, 0.5))
    }

    @Test("Fuel penalty matches the spec table", arguments: [
        (0.0, 0.0), (0.10, 6.67), (0.15, 10.0), (0.30, 20.0), (0.50, 20.0)
    ])
    func fuelPenalty(deterioration: Double, expected: Double) {
        #expect(approx(VitalScoreEngine.fuelPenalty(deterioration: deterioration), expected))
    }

    @Test("Fuel uses baseline vs recent full-tank segments, and isn't scored without enough data")
    func fuelRisk() {
        var input = VitalScoreInput()
        input.fuelSegments = Array(repeating: .init(distanceKm: 500, fuelConsumed: 100), count: 3)
            + Array(repeating: .init(distanceKm: 425, fuelConsumed: 100), count: 2)
        #expect(approx(VitalScoreEngine.fuelRisk(input, config: .standard).result.penalty, 10))

        input.fuelSegments = Array(input.fuelSegments.prefix(4))
        #expect(VitalScoreEngine.fuelRisk(input, config: .standard).result.penalty == nil)
    }

    @Test("Inspection ignores unchecked items instead of treating them as passed")
    func inspectionRisk() {
        var input = VitalScoreInput()
        input.inspection = [.brakes: .serious, .steering: .passed]
        #expect(approx(VitalScoreEngine.inspectionRisk(input).result.penalty, 15))

        input.inspection = Dictionary(uniqueKeysWithValues: InspectionComponent.allCases.map { ($0, InspectionResult.serious) })
        #expect(approx(VitalScoreEngine.inspectionRisk(input).result.penalty, 30))

        input.inspection = nil
        #expect(VitalScoreEngine.inspectionRisk(input).result.penalty == nil)
    }

    @Test("Repair risk ages faults and combines them multiplicatively")
    func repairRisk() {
        #expect(approx(VitalScoreEngine.repairPenalty([.init(title: "x", severity: 1.0, daysOpen: 0)]), 25))
        #expect(approx(VitalScoreEngine.repairPenalty([.init(title: "x", severity: 0.2, daysOpen: 0)]), 5))
        #expect(approx(VitalScoreEngine.repairPenalty([.init(title: "x", severity: 0.2, daysOpen: 45)]), 10))
        #expect(approx(VitalScoreEngine.repairPenalty([
            .init(title: "a", severity: 0.5, daysOpen: 15), .init(title: "b", severity: 0.5, daysOpen: 15)
        ]), 23.4375))
        #expect(VitalScoreEngine.repairPenalty([]) == 0)
    }

    @Test("Classification thresholds", arguments: [
        (100, VitalStatus.good), (85, .good), (84, .monitor), (70, .monitor),
        (69, .attention), (50, .attention), (49, .highRisk), (0, .highRisk)
    ])
    func classification(score: Int, expected: VitalStatus) {
        #expect(VitalStatus.classify(score) == expected)
    }

    @Test("Missing essential data gives Insufficient Data, never a silent full score")
    func insufficientData() {
        let result = VitalScoreEngine.evaluate(VitalScoreInput())
        #expect(result.score == nil)
        #expect(result.confidence == .insufficient)
        #expect(!result.missing.isEmpty)
    }

    @Test("A category without data makes the score provisional")
    func provisional() {
        var input = VitalScoreInput()
        input.inspection = Dictionary(uniqueKeysWithValues: InspectionComponent.allCases.map { ($0, InspectionResult.passed) })
        let result = VitalScoreEngine.evaluate(input)
        #expect(result.score == 100)
        #expect(result.confidence == .provisional)
        #expect(result.category(.fuel)?.penalty == nil)
    }
}

struct ServiceScheduleEngineTests {
    private let today = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))

    private func status(remainingKm: Double?, remainingDays: Int?) -> ServiceStatus {
        let calendar = Calendar.current
        let intervalDays = 180
        let lastDate = remainingDays.flatMap { calendar.date(byAdding: .day, value: $0 - intervalDays, to: today) } ?? today
        let input = ScheduleInput(
            lastServiceDate: lastDate,
            lastServiceOdometer: remainingKm.map { 50_000 - (10_000 - $0) },
            intervalKm: remainingKm == nil ? nil : 10_000,
            intervalDays: remainingDays == nil ? nil : intervalDays,
            currentOdometer: 50_000,
            averageDailyKm: nil,
            today: today
        )
        return ServiceScheduleEngine.evaluate(input).status
    }

    @Test("Spec example card: 1,000 km and 18 days left is Approaching")
    func specExample() {
        #expect(status(remainingKm: 1_000, remainingDays: 18) == .approaching)
    }

    @Test("Thresholds, most urgent first")
    func thresholds() {
        #expect(status(remainingKm: 1_001, remainingDays: 31) == .normal)
        #expect(status(remainingKm: 300, remainingDays: 40) == .urgent)
        #expect(status(remainingKm: 5_000, remainingDays: 7) == .urgent)
        #expect(status(remainingKm: 0, remainingDays: 40) == .due)
        #expect(status(remainingKm: 5_000, remainingDays: 0) == .due)
        #expect(status(remainingKm: -1, remainingDays: 40) == .overdue)
        #expect(status(remainingKm: 5_000, remainingDays: -1) == .overdue)
        #expect(status(remainingKm: -50, remainingDays: 0) == .overdue)
    }

    @Test("Without a usable odometer, the time interval still works")
    func timeOnlyFallback() {
        let input = ScheduleInput(lastServiceDate: Calendar.current.date(byAdding: .day, value: -170, to: today)!,
                                  lastServiceOdometer: 40_000, intervalKm: 10_000, intervalDays: 180,
                                  currentOdometer: nil, averageDailyKm: nil, today: today)
        let evaluation = ServiceScheduleEngine.evaluate(input)
        #expect(evaluation.status == .approaching)
        #expect(evaluation.distanceUnavailable)
    }

    @Test("Predicted date uses whichever limit comes first")
    func prediction() {
        let input = ScheduleInput(lastServiceDate: today, lastServiceOdometer: 40_000, intervalKm: 10_000, intervalDays: 180,
                                  currentOdometer: 45_000, averageDailyKm: 500, today: today)
        let evaluation = ServiceScheduleEngine.evaluate(input)
        #expect(evaluation.predictedServiceDate == Calendar.current.date(byAdding: .day, value: 10, to: today))
    }

    @Test("Average daily distance needs enough recent history")
    func averageDailyDistance() {
        let calendar = Calendar.current
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today)! }
        let average = ServiceScheduleEngine.averageDailyKm(readings: [(day(-20), 1_000), (day(-1), 2_900)], today: today)
        #expect(abs((average ?? 0) - 100) < 0.5)   // tolerance covers a DST shift in the test machine's time zone
        #expect(ServiceScheduleEngine.averageDailyKm(readings: [(day(-3), 1_000), (day(-1), 1_200)], today: today) == nil)
        #expect(ServiceScheduleEngine.averageDailyKm(readings: [(day(-28), 1_000), (day(-20), 1_800)], today: today) == nil)
    }
}

/// OCR text → form fields, without Apple Intelligence (the fallback every device gets).
struct ScanPatternTests {
    @Test("Registration numbers are found and normalised", arguments: [
        ("VEH NO: MH 12 AB 1234", "MH12AB1234"),
        ("dl1cab1234 diesel", "DL1CAB1234"),
        ("KA-05-MN-0001", "KA05MN0001"),
        ("Vehicle: DL1L AB 6650", "DL1LAB6650"),
        ("22 BH 1234 AA", "22BH1234AA")
    ])
    func registration(text: String, expected: String) {
        #expect(Patterns.registration(in: text) == expected)
    }

    @Test("Fuel receipt fields")
    func fuelReceipt() {
        let text = """
        INDIAN OIL - CO CO
        Date: 08/12/2026 14:22
        Product: HSD
        Volume(L): 35.20
        Rate: 92.43
        Amount: Rs. 3,253.54
        Vehicle No: UK07 CA 4521
        Odometer: 48210
        """
        let scan = Patterns.fuel(text)
        #expect(scan.quantity == 35.20)
        #expect(scan.amount == 3_253.54)
        #expect(scan.odometer == 48_210)
        #expect(scan.registration == "UK07CA4521")
        #expect(scan.date != nil)
        #expect(Patterns.kind(of: text) == .fuelReceipt)
    }

    @Test("Long numbers aren't split")
    func numbers() {
        #expect(Patterns.numbers(in: "odo 48210 total 1,23,456.00") == [48_210, 123_456])
    }

    @Test("Oil grade and document expiry")
    func documentAndOil() {
        #expect(Patterns.oilGrade(in: "ENGINE OIL 15W-40 7L") == "15W-40")
        let puc = Patterns.document("POLLUTION UNDER CONTROL CERTIFICATE\nCertificate No: UK0700012345\nValid upto 15-Mar-2027")
        #expect(puc.kind == .pollution)
        #expect(puc.number == "UK0700012345")
        #expect(puc.expiry != nil)
    }

    @Test("Catalog matching needs enough of the name")
    func catalogMatch() {
        #expect(VehicleCatalog.match(in: "TATA ACE GOLD DIESEL", fuel: .diesel)?.id == "tata-ace-gold-diesel")
        #expect(VehicleCatalog.match(in: "Tata Signa 2830") == nil)
    }
}
