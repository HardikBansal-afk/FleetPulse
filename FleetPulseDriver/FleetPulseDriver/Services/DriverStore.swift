import Foundation
import Observation
import UIKit

/// The driver's session and the latest data from the owner. Every action goes straight to the cloud;
/// nothing is kept on the phone except the sign-in token.
@Observable
final class DriverStore {
    private(set) var session: String?
    private(set) var home: HomeData?
    private(set) var isLoading = false
    private(set) var lastUpdated: Date?
    /// Shown at the top of the screen after a successful send.
    var toast: String?
    /// Set when the owner signed this phone out, so the join screen can say why.
    var signedOutReason: String?
    var loadError: String?

    var isSignedIn: Bool { session != nil }

    init() {
        session = SessionKeychain.load()
    }

    // MARK: Data the screens use

    var currentTrip: TripInfo? {
        home?.trips.first(where: \.isOngoing) ?? home?.trips.first(where: \.isBooked)
    }

    var openTrips: [TripInfo] { home?.trips.filter { !$0.isCompleted } ?? [] }
    var completedTrips: [TripInfo] { home?.trips.filter(\.isCompleted) ?? [] }
    var vehicles: [VehicleInfo] { home?.vehicles ?? [] }

    func vehicle(_ id: UUID?) -> VehicleInfo? {
        guard let id else { return nil }
        return vehicles.first { $0.id == id }
    }

    // MARK: Sign in / out

    /// Signs in with the code inside a scanned QR or a pasted link.
    func join(with text: String) async throws {
        guard let api = DriverAPI.configured else { throw DriverError.notConfigured }
        guard let code = DriverAPI.inviteCode(in: text) else {
            throw DriverError.message("That isn't a FleetPulse sign-in QR.")
        }
        let data = try await api.call("driver_claim", ["p_invite": code, "p_device": "iPhone app"])
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let token = object["session"] as? String else {
            throw DriverError.message("The server sent a reply the app couldn't read.")
        }
        SessionKeychain.save(token)
        session = token
        signedOutReason = nil
        await refresh()
    }

    func signOut() async {
        if let api = DriverAPI.configured, let session {
            _ = try? await api.call("driver_sign_out", ["p_session": session])
        }
        clearSession(reason: nil)
    }

    private func clearSession(reason: String?) {
        SessionKeychain.delete()
        session = nil
        home = nil
        signedOutReason = reason
    }

    // MARK: Loading

    func refresh() async {
        guard let api = DriverAPI.configured, let session else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await api.call("driver_home", ["p_session": session])
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            home = try decoder.decode(HomeData.self, from: data)
            lastUpdated = .now
            loadError = nil
        } catch DriverError.signedOut(let reason) {
            clearSession(reason: reason)
        } catch {
            loadError = error.localizedDescription
        }
    }

    // MARK: Actions

    func startTrip(_ trip: TripInfo, odometer: Double) async throws {
        try await send("driver_start_trip", ["p_trip": trip.id.uuidString, "p_odometer": odometer],
                       done: "Trip started. Drive safe!")
    }

    func completeTrip(_ trip: TripInfo, odometer: Double) async throws {
        try await send("driver_complete_trip", ["p_trip": trip.id.uuidString, "p_odometer": odometer],
                       done: "Trip completed")
    }

    func logFuel(vehicle: VehicleInfo, trip: TripInfo?, odometer: Double, quantity: Double,
                 amount: Double, fullTank: Bool, photo: Data?) async throws {
        try await send("driver_log_fuel", [
            "p_vehicle": vehicle.id.uuidString,
            "p_trip": orNull(trip?.id.uuidString),
            "p_odometer": odometer, "p_quantity": quantity, "p_amount": amount,
            "p_full_tank": fullTank, "p_photo": orNull(photo?.base64EncodedString())
        ], done: "Fuel sent")
    }

    func logExpense(trip: TripInfo, category: String, amount: Double, notes: String, photo: Data?) async throws {
        try await send("driver_log_expense", [
            "p_trip": trip.id.uuidString, "p_category": category, "p_amount": amount,
            "p_notes": notes, "p_photo": orNull(photo?.base64EncodedString())
        ], done: "Bill sent for approval")
    }

    func submitInspection(vehicle: VehicleInfo, odometer: Double?, items: [[String: String]]) async throws {
        try await send("driver_submit_inspection", [
            "p_vehicle": vehicle.id.uuidString, "p_odometer": orNull(odometer), "p_items": items
        ], done: "Inspection sent")
    }

    func reportFault(vehicle: VehicleInfo, category: String, severity: String, description: String) async throws {
        try await send("driver_report_fault", [
            "p_vehicle": vehicle.id.uuidString, "p_category": category,
            "p_severity": severity, "p_description": description
        ], done: severity == "critical" ? "Reported. Don't drive this vehicle." : "Problem reported")
    }

    func updateOdometer(vehicle: VehicleInfo, odometer: Double) async throws {
        try await send("driver_update_odometer", ["p_vehicle": vehicle.id.uuidString, "p_odometer": odometer],
                       done: "Odometer updated")
    }

    /// JSON null for a missing value.
    private func orNull(_ value: Any?) -> Any { value ?? NSNull() }

    private func send(_ function: String, _ arguments: [String: Any], done: String) async throws {
        guard let api = DriverAPI.configured else { throw DriverError.notConfigured }
        guard let session else { throw DriverError.signedOut("Please sign in again.") }
        var arguments = arguments
        arguments["p_session"] = session
        do {
            _ = try await api.call(function, arguments)
        } catch DriverError.signedOut(let reason) {
            clearSession(reason: reason)
            throw DriverError.signedOut(reason)
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        toast = done
        await refresh()
    }
}
