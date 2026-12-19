import Foundation
import SwiftData

/// Records a driver's update on this iPhone through the same managers the owner's own forms use, so
/// odometer checks, fuel flags, faults, safety holds and the Vital Score all behave as usual.
/// Everything a driver sends is marked "Driver Entered" (or "Receipt Supported" with a photo), and bills
/// arrive unapproved, waiting for the owner's tick.
enum SubmissionImporter {
    /// Applies one update. Returns a note when it could only be partly recorded, or nil when all went in.
    static func apply(_ submission: CloudSubmission, photo: Data?, context: ModelContext) -> String? {
        let payload = submission.payload
        let name = submission.driver_name.isEmpty ? "Driver" : submission.driver_name
        let date = CloudJSON.date(submission.created_at) ?? .now
        let vehicle = fetch(Vehicle.self, id: submission.vehicle_id, context: context)
        let trip = fetch(Trip.self, id: submission.trip_id, context: context)

        switch submission.kind {
        case "trip_start":
            guard let trip else { return "Trip no longer on this iPhone." }
            guard trip.status == .booked else { return nil }
            trip.transition(to: .ongoing, at: date, odometer: payload.odometer, recordedBy: name)
            return nil

        case "trip_complete":
            guard let trip else { return "Trip no longer on this iPhone." }
            guard trip.status != .completed else { return nil }
            if trip.status == .booked { trip.transition(to: .ongoing, at: date, recordedBy: name) }
            trip.transition(to: .completed, at: date, odometer: payload.odometer, recordedBy: name)
            return nil

        case "fuel":
            guard let vehicle, let odometer = payload.odometer, let quantity = payload.quantity else {
                return "Vehicle no longer on this iPhone."
            }
            let amount = payload.amount ?? 0
            do {
                try FuelManager.add(
                    date: date, odometer: odometer, quantity: quantity, isFullTank: payload.full_tank ?? true,
                    amount: amount, receipt: photo, enteredBy: name, isDriver: true, trip: trip,
                    createExpense: true, vehicle: vehicle, context: context
                )
                return nil
            } catch {
                // Keep the money side even if the reading doesn't fit the fuel log.
                if amount > 0 {
                    addExpense(.fuel, amount: amount,
                               notes: "\(quantity.formatted()) \(payload.unit ?? "") at \(odometer.formatted()) km (not added to fuel log)",
                               photo: photo, driver: name, date: date, trip: trip, vehicle: vehicle, context: context)
                }
                return "Saved as a bill only: \(error.localizedDescription)"
            }

        case "expense":
            guard let amount = payload.amount, amount > 0 else { return "No amount." }
            let category = ExpenseCategory(rawValue: payload.category ?? "") ?? .other
            addExpense(category, amount: amount, notes: payload.notes ?? "", photo: photo, driver: name,
                       date: date, trip: trip, vehicle: vehicle ?? trip?.assignedVehicle, context: context)
            return trip == nil ? "Trip no longer on this iPhone; bill kept on the vehicle." : nil

        case "inspection":
            guard let vehicle else { return "Vehicle no longer on this iPhone." }
            let responses: [InspectionResponse] = (payload.items ?? []).compactMap { item in
                guard let component = InspectionComponent(rawValue: item.component),
                      let result = InspectionResult(rawValue: item.result) else { return nil }
                return InspectionResponse(component: component, result: result, note: item.note ?? "")
            }
            do {
                try InspectionManager.submit(responses: responses, inspector: name, evidence: .driverEntered,
                                             date: date, odometer: payload.odometer, vehicle: vehicle, context: context)
                return nil
            } catch {
                // A bad odometer shouldn't lose the safety findings.
                if (try? InspectionManager.submit(responses: responses, inspector: name, evidence: .driverEntered,
                                                  date: date, odometer: nil, vehicle: vehicle, context: context)) != nil {
                    return "Odometer left out: \(error.localizedDescription)"
                }
                return error.localizedDescription
            }

        case "fault":
            guard let vehicle else { return "Vehicle no longer on this iPhone." }
            FaultManager.report(
                category: FaultCategory(rawValue: payload.category ?? "") ?? .other,
                description: payload.description ?? "Reported by driver",
                severity: FaultSeverity(rawValue: payload.severity ?? "") ?? .moderate,
                reportedBy: name, evidence: .driverEntered, vehicle: vehicle, context: context
            )
            return nil

        case "odometer":
            guard let vehicle, let odometer = payload.odometer else { return "Vehicle no longer on this iPhone." }
            do {
                try OdometerManager.record(odometer, at: date, source: .manual, enteredBy: name,
                                           evidence: .driverEntered, vehicle: vehicle, context: context)
                return nil
            } catch {
                return error.localizedDescription
            }

        default:
            return "Unknown update type."
        }
    }

    private static func addExpense(
        _ category: ExpenseCategory, amount: Double, notes: String, photo: Data?, driver: String,
        date: Date, trip: Trip?, vehicle: Vehicle?, context: ModelContext
    ) {
        let expense = Expense(date: date, category: category, amount: amount, notes: notes,
                              receiptImageData: photo, isApproved: false, loggedByDriverName: driver)
        context.insert(expense)
        expense.trip = trip
        expense.vehicle = vehicle
    }

    private static func fetch(_ type: Vehicle.Type, id: UUID?, context: ModelContext) -> Vehicle? {
        guard let id else { return nil }
        var descriptor = FetchDescriptor<Vehicle>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    private static func fetch(_ type: Trip.Type, id: UUID?, context: ModelContext) -> Trip? {
        guard let id else { return nil }
        var descriptor = FetchDescriptor<Trip>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}
