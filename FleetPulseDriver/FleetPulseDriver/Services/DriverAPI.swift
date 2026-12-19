import Foundation
import Security

// MARK: - Errors

nonisolated enum DriverError: LocalizedError {
    case notConfigured
    /// The owner signed this phone out, or the sign-in expired.
    case signedOut(String)
    case offline
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "This build isn't connected to a fleet yet."
        case .signedOut(let text): text
        case .offline: "No signal. Nothing was sent. Try again when you have network."
        case .message(let text): text
        }
    }
}

// MARK: - API

/// Calls the FleetPulse cloud functions. Drivers never read tables directly: every call carries the
/// session token, and the server checks it and only allows this driver's own trips and vehicles.
nonisolated struct DriverAPI: Sendable {
    let baseURL: URL
    let apiKey: String

    static var configured: DriverAPI? {
        guard DriverConfig.isConfigured, let url = URL(string: DriverConfig.projectURL) else { return nil }
        return DriverAPI(baseURL: url, apiKey: DriverConfig.publishableKey)
    }

    func call(_ function: String, _ arguments: [String: Any]) async throws -> Data {
        var request = URLRequest(url: baseURL.appending(path: "rest/v1/rpc/\(function)"), timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Publishable keys go only in `apikey`; a legacy anon key is a JWT and also goes in Authorization.
        request.setValue(apiKey, forHTTPHeaderField: "apikey")
        if apiKey.hasPrefix("eyJ") {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: arguments)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw DriverError.offline
        }
        guard let http = response as? HTTPURLResponse else { throw DriverError.message("No reply from the server.") }
        guard (200..<300).contains(http.statusCode) else {
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            let message = object["message"] as? String ?? "Something went wrong (\(http.statusCode))."
            let hint = object["hint"] as? String
            switch message {
            case "session_invalid":
                throw DriverError.signedOut(hint ?? "You've been signed out. Ask your fleet owner for a new sign-in QR.")
            case "invite_invalid":
                throw DriverError.message(hint ?? "This QR has expired or was already used.")
            default:
                throw DriverError.message(message)
            }
        }
        return data
    }

    /// Finds the 64-character sign-in code in a scanned QR, a pasted link
    /// (https://…#join=CODE or fleetpulsedriver://join?code=CODE), or the bare code.
    static func inviteCode(in text: String) -> String? {
        guard let range = text.lowercased().range(of: #"[0-9a-f]{64}"#, options: .regularExpression) else { return nil }
        return String(text.lowercased()[range])
    }
}

// MARK: - Data from the server

nonisolated struct HomeData: Decodable {
    let driver: DriverInfo
    let trips: [TripInfo]
    let vehicles: [VehicleInfo]
    let history: [HistoryItem]
}

nonisolated struct DriverInfo: Decodable {
    let id: UUID
    let name: String
    let phone: String
    let company: String?

    var firstName: String { name.split(separator: " ").first.map(String.init) ?? name }
}

nonisolated struct TripInfo: Decodable, Identifiable, Hashable {
    let id: UUID
    let tripCode: String
    let origin: String
    let destination: String
    let distanceKm: Double
    let startDate: String?
    let notes: String
    let status: String
    let vehicleId: UUID?
    let vehicleRegistration: String?
    let helperName: String?
    let startedAt: String?
    let completedAt: String?
    let startOdometer: Double?
    let endOdometer: Double?
    let coDrivers: [String]

    var isBooked: Bool { status == "booked" }
    var isOngoing: Bool { status == "ongoing" }
    var isCompleted: Bool { status == "completed" }
    var route: String { "\(origin) → \(destination)" }
    var start: Date? { ServerDate.parse(startDate) }

    var statusTitle: String {
        switch status {
        case "ongoing": "On the way"
        case "completed": "Completed"
        default: "Booked"
        }
    }
}

nonisolated struct VehicleInfo: Decodable, Identifiable, Hashable {
    let id: UUID
    let registration: String
    let makeModel: String
    let vehicleType: String
    let fuelType: String
    let fuelUnit: String
    let odometerKm: Double
    let onHold: Bool
    let holdReason: String?
}

nonisolated struct HistoryItem: Decodable, Identifiable {
    nonisolated struct Payload: Decodable {
        var odometer: Double?
        var quantity: Double?
        var amount: Double?
        var unit: String?
        var category: String?
        var severity: String?
        var description: String?
        var notes: String?
    }

    let id: UUID
    let kind: String
    let payload: Payload
    let createdAt: String
    let received: Bool
    let hasPhoto: Bool

    var date: Date? { ServerDate.parse(createdAt) }
}

nonisolated enum ServerDate {
    /// Reads Postgres timestamps such as "2026-12-10T10:15:30.123456+00:00".
    static func parse(_ text: String?) -> Date? {
        guard let text else { return nil }
        let trimmed = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: trimmed)
    }
}

// MARK: - Session storage

/// The device session from the QR. Kept in the Keychain on this iPhone only.
nonisolated enum SessionKeychain {
    private static let service = "FleetPulseDriver.session"

    static func save(_ token: String) {
        delete()
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "driver",
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(token.utf8)
        ]
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "driver",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "driver"
        ]
        SecItemDelete(query as CFDictionary)
    }
}
