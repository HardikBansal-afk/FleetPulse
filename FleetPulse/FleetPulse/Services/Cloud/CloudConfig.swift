import Foundation

/// Connection details for the FleetPulse cloud (a free Supabase project). See SETUP-DRIVER-APPS.md.
///
/// The publishable key is designed to ship inside apps and websites: on its own it can't read or change
/// any table, because Row Level Security only lets a signed-in owner reach their own company, and
/// drivers only go through the checked `driver_*` functions. Never put the secret (service_role) key here.
nonisolated enum CloudConfig {
    /// Supabase → Project Settings → API → Project URL.
    static let projectURL = "https://YOUR-PROJECT-REF.supabase.co"
    /// Supabase → Project Settings → API Keys → Publishable key (or the legacy "anon" key).
    static let publishableKey = "YOUR-PUBLISHABLE-KEY"
    /// Where the driver website is hosted, for example https://your-github-name.github.io/fleetpulse-driver/
    static let driverPortalURL = "https://YOUR-GITHUB-NAME.github.io/fleetpulse-driver/"

    static var isConfigured: Bool {
        !projectURL.contains("YOUR-") && !publishableKey.contains("YOUR-") && URL(string: projectURL) != nil
    }

    static var portalIsConfigured: Bool {
        !driverPortalURL.contains("YOUR-") && URL(string: driverPortalURL) != nil
    }
}
