import Foundation
import SwiftData
import Observation

/// The owner's link to the FleetPulse cloud, which the FleetPulse Driver app and the driver website use.
///
/// This iPhone stays the source of truth. Each sync:
///   1. pulls what drivers sent (trip start/finish, fuel, bills, inspections, problems, odometer) and
///      records it here through the same managers the owner's own forms use, then deletes the photos;
///   2. pushes the current drivers, vehicles and trips so drivers see the latest.
@Observable
final class CloudSync {
    nonisolated struct AuthSession: Codable {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
        var email: String
        var userID: String
    }

    struct ImportedItem: Identifiable {
        let id: UUID
        let date: Date
        let driverName: String
        let title: String
        let note: String?
    }

    struct DriverInvite: Identifiable {
        let id = UUID()
        let url: URL
        let expiresAt: Date
        let driverName: String
    }

    struct DriverDevice: Identifiable {
        let id = UUID()
        let name: String
        let lastSeen: Date?
    }

    private(set) var auth: AuthSession?
    private(set) var isSyncing = false
    private(set) var lastSyncAt: Date?
    var lastError: String?
    private(set) var recentImports: [ImportedItem] = []

    private var orgID: UUID?
    /// What was last pushed per table, so an unchanged fleet costs one small request instead of three uploads.
    private var lastPushed: [String: Data] = [:]
    private var lastCleanup: Date?

    private static let importedKey = "cloud.importedSubmissionIDs"

    var isConfigured: Bool { CloudConfig.isConfigured }
    var isSignedIn: Bool { auth != nil }

    init() {
        if let data = CloudKeychain.load() {
            auth = try? JSONDecoder().decode(AuthSession.self, from: data)
        }
    }

    // MARK: - Account

    /// Signs in with the owner's cloud email and password. The password is sent to Supabase Auth and never stored.
    func signIn(email: String, password: String) async throws {
        let api = try client()
        let body = try CloudJSON.data(["email": email.trimmed.lowercased(), "password": password])
        let data = try await api.send("POST", "auth/v1/token", query: [URLQueryItem(name: "grant_type", value: "password")], body: body)
        try store(sessionFrom: data, fallbackEmail: email)
    }

    /// Creates the cloud account. Returns false when Supabase wants the email confirmed first.
    func signUp(email: String, password: String) async throws -> Bool {
        let api = try client()
        let body = try CloudJSON.data(["email": email.trimmed.lowercased(), "password": password])
        let data = try await api.send("POST", "auth/v1/signup", body: body)
        guard CloudJSON.object(data)?["access_token"] != nil else { return false }
        try store(sessionFrom: data, fallbackEmail: email)
        return true
    }

    func signOut() async {
        if let api = SupabaseREST.configured, let token = auth?.accessToken {
            _ = try? await api.send("POST", "auth/v1/logout", token: token)
        }
        CloudKeychain.delete()
        auth = nil
        orgID = nil
        lastPushed = [:]
        lastSyncAt = nil
        lastError = nil
    }

    /// Deletes everything this owner has in the cloud (company, drivers, vehicles, trips, driver updates,
    /// sign-ins). Nothing on this iPhone is touched. Drivers are signed out.
    func deleteCloudCopy() async throws {
        let api = try client()
        let token = try await accessToken()
        guard let userID = auth?.userID else { throw CloudError.notSignedIn }
        try await api.send("DELETE", "rest/v1/orgs", query: [URLQueryItem(name: "owner_id", value: "eq.\(userID)")], token: token)
        orgID = nil
        lastPushed = [:]
    }

    // MARK: - Sync

    /// Pulls driver updates, then pushes the fleet. Errors are kept in `lastError` for the settings screen.
    func sync(context: ModelContext, organization: Organization) async {
        guard isSignedIn, !isSyncing else { return }
        do {
            try await performSync(context: context, organization: organization)
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func performSync(context: ModelContext, organization: Organization) async throws {
        isSyncing = true
        defer { isSyncing = false }

        let api = try client()
        let token = try await accessToken()
        let org = try await ensureOrg(api: api, token: token, name: organization.name)
        try await pullSubmissions(api: api, token: token, context: context)
        try await pushFleet(api: api, token: token, org: org, context: context)
        try await cleanUp(api: api, token: token)
        lastSyncAt = .now
        lastError = nil
    }

    private func ensureOrg(api: SupabaseREST, token: String, name: String) async throws -> UUID {
        if let orgID { return orgID }
        let data = try await api.rpc("owner_ensure_org", ["p_name": name], token: token)
        guard let text = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) as? String,
              let id = UUID(uuidString: text) else { throw CloudError.badResponse }
        orgID = id
        return id
    }

    // MARK: Push

    private func pushFleet(api: SupabaseREST, token: String, org: UUID, context: ModelContext) async throws {
        let crew = (try? context.fetch(FetchDescriptor<CrewMember>())) ?? []
        let vehicles = (try? context.fetch(FetchDescriptor<Vehicle>())) ?? []
        let trips = (try? context.fetch(FetchDescriptor<Trip>())) ?? []
        let recent = Calendar.current.date(byAdding: .day, value: -14, to: .now) ?? .now

        let drivers = crew.filter { $0.role == .driver }
        let driverRows: [[String: Any]] = drivers.map {
            ["id": $0.id.uuidString, "org_id": org.uuidString, "name": String($0.name.prefix(120)),
             "phone": String($0.phone.prefix(30))]
        }

        let vehicleRows: [[String: Any]] = vehicles.map { vehicle in
            let hold = vehicle.activeSafetyHolds.first
            return [
                "id": vehicle.id.uuidString, "org_id": org.uuidString,
                "registration": String(vehicle.registrationNumber.prefix(20)),
                "make_model": String(vehicle.makeModel.prefix(120)),
                "vehicle_type": vehicle.vehicleType.rawValue,
                "fuel_type": vehicle.fuelType.rawValue,
                "fuel_unit": FuelUnit.unit(for: vehicle.fuelType).symbol,
                "odometer_km": vehicle.odometerKm,
                "on_hold": hold != nil,
                "hold_reason": CloudJSON.null(hold.map { String($0.reason.prefix(300)) })
            ]
        }

        let driverIDs = Set(drivers.map(\.id))
        let sharedTrips = trips.filter { trip in
            trip.assignedDrivers.contains { driverIDs.contains($0.id) }
                && (trip.status != .completed || (trip.endDate ?? trip.startDate) > recent)
        }
        let tripRows: [[String: Any]] = sharedTrips.map { trip in
            [
                "id": trip.id.uuidString, "org_id": org.uuidString,
                "trip_code": String(trip.tripCode.prefix(30)),
                "origin": String(trip.origin.prefix(200)), "destination": String(trip.destination.prefix(200)),
                "distance_km": trip.distanceKm,
                "start_date": CloudJSON.string(trip.startDate),
                "notes": String(trip.notes.prefix(2000)),
                "status": trip.status.rawValue,
                "vehicle_id": CloudJSON.null(trip.assignedVehicle?.id.uuidString),
                "driver_ids": trip.assignedDrivers.filter { driverIDs.contains($0.id) }.map(\.id.uuidString),
                "helper_name": CloudJSON.null(trip.assignedHelper?.name)
            ]
        }

        // Upsert parents first (trips point at vehicles), then remove what was deleted on this iPhone.
        try await upsert("drivers", driverRows, api: api, token: token)
        try await upsert("vehicles", vehicleRows, api: api, token: token)
        try await upsert("trips", tripRows, api: api, token: token)
        try await removeOthers("trips", keeping: sharedTrips.map(\.id), org: org, api: api, token: token)
        try await removeOthers("vehicles", keeping: vehicles.map(\.id), org: org, api: api, token: token)
        try await removeOthers("drivers", keeping: drivers.map(\.id), org: org, api: api, token: token)
    }

    private func upsert(_ table: String, _ rows: [[String: Any]], api: SupabaseREST, token: String) async throws {
        let body = try CloudJSON.data(rows)
        guard lastPushed[table] != body else { return }
        if !rows.isEmpty {
            try await api.send(
                "POST", "rest/v1/\(table)", query: [URLQueryItem(name: "on_conflict", value: "id")],
                body: body, token: token, prefer: "resolution=merge-duplicates,return=minimal"
            )
        }
        lastPushed[table] = body
        lastPushed["\(table).ids"] = nil   // the id list changed, so re-run the clean-up for this table
    }

    private func removeOthers(_ table: String, keeping ids: [UUID], org: UUID, api: SupabaseREST, token: String) async throws {
        let key = "\(table).ids"
        let marker = Data(ids.map(\.uuidString).sorted().joined(separator: ",").utf8)
        guard lastPushed[key] != marker else { return }
        var query = [URLQueryItem(name: "org_id", value: "eq.\(org.uuidString)")]
        if !ids.isEmpty {
            query.append(URLQueryItem(name: "id", value: "not.in.(\(ids.map(\.uuidString).joined(separator: ",")))"))
        }
        try await api.send("DELETE", "rest/v1/\(table)", query: query, token: token, prefer: "return=minimal")
        lastPushed[key] = marker
    }

    // MARK: Pull

    private func pullSubmissions(api: SupabaseREST, token: String, context: ModelContext) async throws {
        let data = try await api.send("GET", "rest/v1/driver_submissions", query: [
            URLQueryItem(name: "select", value: "*"),
            URLQueryItem(name: "imported_at", value: "is.null"),
            URLQueryItem(name: "order", value: "created_at.asc"),
            URLQueryItem(name: "limit", value: "100")
        ], token: token)
        let submissions = try JSONDecoder().decode([CloudSubmission].self, from: data)
        guard !submissions.isEmpty else { return }

        var imported = Set(UserDefaults.standard.stringArray(forKey: Self.importedKey) ?? [])
        for submission in submissions {
            var note: String?
            if !imported.contains(submission.id.uuidString) {
                var photo: Data?
                if submission.has_photo {
                    let photoData = try await api.rpc("owner_photo", ["p_submission": submission.id.uuidString], token: token)
                    if let base64 = try? JSONSerialization.jsonObject(with: photoData, options: .fragmentsAllowed) as? String {
                        photo = Data(base64Encoded: base64, options: .ignoreUnknownCharacters)
                    }
                }
                note = SubmissionImporter.apply(submission, photo: photo, context: context)
                try? context.save()
                imported.insert(submission.id.uuidString)
                UserDefaults.standard.set(Array(imported.suffix(500)), forKey: Self.importedKey)
                recentImports.insert(ImportedItem(
                    id: submission.id, date: CloudJSON.date(submission.created_at) ?? .now,
                    driverName: submission.driver_name, title: submission.title, note: note
                ), at: 0)
            }

            let mark = try CloudJSON.data(["imported_at": CloudJSON.string(.now), "import_note": CloudJSON.null(note)])
            try await api.send("PATCH", "rest/v1/driver_submissions",
                               query: [URLQueryItem(name: "id", value: "eq.\(submission.id.uuidString)")],
                               body: mark, token: token, prefer: "return=minimal")
            if submission.has_photo {
                try await api.send("DELETE", "rest/v1/submission_photos",
                                   query: [URLQueryItem(name: "submission_id", value: "eq.\(submission.id.uuidString)")],
                                   token: token, prefer: "return=minimal")
            }
        }
        recentImports = Array(recentImports.prefix(20))
    }

    /// Once a day, forget driver updates imported more than 30 days ago (the free plan has 500 MB).
    private func cleanUp(api: SupabaseREST, token: String) async throws {
        if let lastCleanup, Date.now.timeIntervalSince(lastCleanup) < 86_400 { return }
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: .now) ?? .now
        try await api.send("DELETE", "rest/v1/driver_submissions",
                           query: [URLQueryItem(name: "imported_at", value: "lt.\(CloudJSON.string(cutoff))")],
                           token: token, prefer: "return=minimal")
        lastCleanup = .now
    }

    // MARK: - Driver access

    /// Pushes the roster, then asks for a one-time sign-in link for this driver (valid 48 hours).
    func createInvite(for member: CrewMember, context: ModelContext, organization: Organization) async throws -> DriverInvite {
        guard CloudConfig.portalIsConfigured, let portal = URL(string: CloudConfig.driverPortalURL) else {
            throw CloudError.server(status: 0, message: "Add the driver website address (driverPortalURL) in CloudConfig.swift.")
        }
        try await performSync(context: context, organization: organization)
        let api = try client()
        let token = try await accessToken()
        let data = try await api.rpc("owner_create_invite", ["p_driver": member.id.uuidString], token: token)
        guard let object = CloudJSON.object(data), let code = object["token"] as? String,
              let url = URL(string: portal.absoluteString + "#join=" + code)
        else { throw CloudError.badResponse }
        let expires = CloudJSON.date(object["expires_at"] as? String) ?? .now.addingTimeInterval(48 * 3600)
        return DriverInvite(url: url, expiresAt: expires, driverName: member.name)
    }

    /// Phones this driver is signed in on.
    func devices(for member: CrewMember) async throws -> [DriverDevice] {
        let api = try client()
        let token = try await accessToken()
        let data = try await api.send("GET", "rest/v1/driver_sessions", query: [
            URLQueryItem(name: "select", value: "device,last_seen_at"),
            URLQueryItem(name: "driver_id", value: "eq.\(member.id.uuidString)"),
            URLQueryItem(name: "revoked_at", value: "is.null"),
            URLQueryItem(name: "expires_at", value: "gt.\(CloudJSON.string(.now))"),
            URLQueryItem(name: "order", value: "last_seen_at.desc")
        ], token: token)
        let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        return rows.map {
            let name = ($0["device"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Phone"
            return DriverDevice(name: name, lastSeen: CloudJSON.date($0["last_seen_at"] as? String))
        }
    }

    /// Signs the driver out on every phone and cancels any unused QR. Returns the number of phones signed out.
    @discardableResult
    func revoke(_ member: CrewMember) async throws -> Int {
        let api = try client()
        let token = try await accessToken()
        let data = try await api.rpc("owner_revoke_driver", ["p_driver": member.id.uuidString], token: token)
        return (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) as? Int) ?? 0
    }

    // MARK: - Tokens

    private func client() throws -> SupabaseREST {
        guard let api = SupabaseREST.configured else { throw CloudError.notConfigured }
        return api
    }

    /// A valid access token, refreshed when it is about to expire.
    private func accessToken() async throws -> String {
        guard let current = auth else { throw CloudError.notSignedIn }
        if current.expiresAt.timeIntervalSinceNow > 60 { return current.accessToken }
        let api = try client()
        do {
            let body = try CloudJSON.data(["refresh_token": current.refreshToken])
            let data = try await api.send("POST", "auth/v1/token",
                                          query: [URLQueryItem(name: "grant_type", value: "refresh_token")], body: body)
            try store(sessionFrom: data, fallbackEmail: current.email)
            return auth?.accessToken ?? current.accessToken
        } catch CloudError.server(let status, _) where (400..<500).contains(status) {
            // The sign-in was revoked or expired for good.
            await signOut()
            throw CloudError.notSignedIn
        }
    }

    private func store(sessionFrom data: Data, fallbackEmail: String) throws {
        guard let object = CloudJSON.object(data),
              let access = object["access_token"] as? String,
              let refresh = object["refresh_token"] as? String
        else { throw CloudError.badResponse }
        let expiresIn = (object["expires_in"] as? Double) ?? 3600
        let user = object["user"] as? [String: Any]
        let session = AuthSession(
            accessToken: access, refreshToken: refresh, expiresAt: .now.addingTimeInterval(expiresIn),
            email: (user?["email"] as? String) ?? fallbackEmail.trimmed.lowercased(),
            userID: (user?["id"] as? String) ?? auth?.userID ?? ""
        )
        if let encoded = try? JSONEncoder().encode(session) { CloudKeychain.save(encoded) }
        auth = session
    }
}

// MARK: - Submissions from drivers

nonisolated struct CloudSubmission: Decodable {
    nonisolated struct Payload: Decodable {
        nonisolated struct Item: Decodable {
            let component: String
            let result: String
            let note: String?
        }
        var odometer: Double?
        var quantity: Double?
        var amount: Double?
        var full_tank: Bool?
        var unit: String?
        var category: String?
        var notes: String?
        var severity: String?
        var description: String?
        var items: [Item]?
    }

    let id: UUID
    let driver_id: UUID?
    let driver_name: String
    let vehicle_id: UUID?
    let trip_id: UUID?
    let kind: String
    let payload: Payload
    let has_photo: Bool
    let created_at: String

    var title: String {
        switch kind {
        case "trip_start": "Started a trip"
        case "trip_complete": "Completed a trip"
        case "fuel": "Logged fuel"
        case "expense": "Sent a bill"
        case "inspection": "Did an inspection"
        case "fault": "Reported a problem"
        case "odometer": "Updated the odometer"
        default: "Sent an update"
        }
    }
}
