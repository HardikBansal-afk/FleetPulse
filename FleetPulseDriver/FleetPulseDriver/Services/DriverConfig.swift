import Foundation

/// The same Supabase project as the owner app (see SETUP-DRIVER-APPS.md).
/// The publishable key is safe to ship in an app; never put the secret key here.
nonisolated enum DriverConfig {
    static let projectURL = "https://YOUR-PROJECT-REF.supabase.co"
    static let publishableKey = "YOUR-PUBLISHABLE-KEY"

    static var isConfigured: Bool {
        !projectURL.contains("YOUR-") && !publishableKey.contains("YOUR-") && URL(string: projectURL) != nil
    }
}
