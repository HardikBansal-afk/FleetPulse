import Foundation
import Security

// MARK: - Errors

nonisolated enum CloudError: LocalizedError {
    case notConfigured
    case notSignedIn
    case server(status: Int, message: String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "The cloud isn't set up in this build yet. Add your Supabase details in CloudConfig.swift."
        case .notSignedIn:
            "Sign in to your FleetPulse cloud account first."
        case .server(let status, let message):
            status == 0 ? message : (message.isEmpty ? "The server returned an error (\(status))." : message)
        case .badResponse:
            "The server sent a reply FleetPulse couldn't read."
        }
    }

    /// Turns a Supabase error body into a readable message. Auth and the database API use
    /// different field names, so each is tried.
    static func from(data: Data, status: Int) -> CloudError {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let message = (object["message"] ?? object["msg"] ?? object["error_description"] ?? object["error"]) as? String ?? ""
        let hint = object["hint"] as? String
        // Our database functions raise short codes with a friendly hint.
        if let hint, ["session_invalid", "invite_invalid"].contains(message) {
            return .server(status: status, message: hint)
        }
        return .server(status: status, message: message)
    }
}

// MARK: - REST client

/// A small client for Supabase's REST endpoints (Auth, database API and RPC), using URLSession only.
nonisolated struct SupabaseREST: Sendable {
    let baseURL: URL
    let apiKey: String

    static var configured: SupabaseREST? {
        guard CloudConfig.isConfigured, let url = URL(string: CloudConfig.projectURL) else { return nil }
        return SupabaseREST(baseURL: url, apiKey: CloudConfig.publishableKey)
    }

    /// Sends a request and returns the body of a 2xx reply.
    /// - Parameters:
    ///   - token: the signed-in owner's access token. Without it the request runs with the publishable key's low rights.
    ///   - prefer: the database API's `Prefer` header, for upserts and minimal replies.
    @discardableResult
    func send(
        _ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
        token: String? = nil, prefer: String? = nil
    ) async throws -> Data {
        guard var components = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false) else {
            throw CloudError.badResponse
        }
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw CloudError.badResponse }

        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = method
        // New publishable keys go only in `apikey`. Legacy anon keys are JWTs and also go in Authorization.
        request.setValue(apiKey, forHTTPHeaderField: "apikey")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else if apiKey.hasPrefix("eyJ") {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let prefer { request.setValue(prefer, forHTTPHeaderField: "Prefer") }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw CloudError.server(status: 0, message: "No connection to the cloud. Check the internet and try again.")
        }
        guard let http = response as? HTTPURLResponse else { throw CloudError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw CloudError.from(data: data, status: http.statusCode)
        }
        return data
    }

    /// Calls a database function: POST /rest/v1/rpc/<name>.
    @discardableResult
    func rpc(_ name: String, _ arguments: [String: Any], token: String? = nil) async throws -> Data {
        try await send("POST", "rest/v1/rpc/\(name)", body: try JSONSerialization.data(withJSONObject: arguments), token: token)
    }
}

// MARK: - JSON helpers

nonisolated enum CloudJSON {
    static func data(_ object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// ISO 8601 in UTC with a "Z", which is safe to put in a URL (no "+").
    static func string(_ date: Date) -> String {
        date.formatted(.iso8601)
    }

    /// Reads Postgres timestamps such as "2026-12-10T10:15:30.123456+00:00".
    static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        let trimmed = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: trimmed)
    }

    static func null(_ value: Any?) -> Any { value ?? NSNull() }
}

// MARK: - Keychain

/// Keeps the owner's cloud sign-in (tokens only, never the password) in the Keychain.
nonisolated enum CloudKeychain {
    private static let service = "FleetPulse.cloudSession"
    private static let account = "owner"

    static func save(_ data: Data) {
        delete()
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data
        ]
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func load() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
