import Foundation
import Security
import CommonCrypto

/// Stores the owner's password as a salted PBKDF2-SHA256 hash in the Keychain.
///
/// This is local, single-device sign-in: there is no server, so there is no password recovery and
/// no multi-user access. Replace with server-side auth (and keep only a session token here) before
/// supporting multiple managers or devices.
enum CredentialStore {
    enum StoreError: LocalizedError {
        case hashingFailed
        case keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .hashingFailed: "Couldn't secure the password. Please try again."
            case .keychain(let status): "Couldn't save the password (Keychain error \(status))."
            }
        }
    }

    private struct StoredCredential: Codable {
        let account: String
        let salt: Data
        let hash: Data
        let iterations: Int
    }

    private static let service = "FleetPulse.ownerCredential"
    private static let keychainAccount = "owner"
    private static let iterations = 600_000   // OWASP Password Storage Cheat Sheet value for PBKDF2-HMAC-SHA256

    static var hasCredential: Bool {
        load() != nil
    }

    static func save(account: String, password: String) throws {
        let salt = randomBytes(count: 16)
        guard let hash = derive(password: password, salt: salt, iterations: iterations) else {
            throw StoreError.hashingFailed
        }
        let credential = StoredCredential(account: normalize(account), salt: salt, hash: hash, iterations: iterations)
        let data = try JSONEncoder().encode(credential)

        delete()
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: keychainAccount,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: data
        ]
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw StoreError.keychain(status) }
    }

    static func verify(account: String, password: String) -> Bool {
        guard let stored = load(), stored.account == normalize(account),
              let candidate = derive(password: password, salt: stored.salt, iterations: stored.iterations)
        else { return false }
        return constantTimeEquals(candidate, stored.hash)
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func normalize(_ account: String) -> String {
        account.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    // MARK: Private

    private static func load() -> StoredCredential? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return try? JSONDecoder().decode(StoredCredential.self, from: data)
    }

    private static func derive(password: String, salt: Data, iterations: Int) -> Data? {
        let passwordBytes = Array(password.utf8).map { CChar(bitPattern: $0) }
        let saltBytes = Array(salt)
        let length = 32
        var derived = [UInt8](repeating: 0, count: length)

        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2),
            passwordBytes, passwordBytes.count,
            saltBytes, saltBytes.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
            UInt32(iterations),
            &derived, length
        )
        return Int(status) == Int(kCCSuccess) ? Data(derived) : nil
    }

    private static func randomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        if SecRandomCopyBytes(kSecRandomDefault, count, &bytes) != errSecSuccess {
            // Extremely unlikely; fall back to the system RNG rather than an all-zero salt.
            var generator = SystemRandomNumberGenerator()
            bytes = (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        }
        return Data(bytes)
    }

    private static func constantTimeEquals(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for (a, b) in zip(lhs, rhs) { difference |= a ^ b }
        return difference == 0
    }
}
