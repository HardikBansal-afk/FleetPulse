import SwiftUI

/// FleetPulse Driver: the driver's own app, separate from the owner's FleetPulse
/// (like a rider app and a captain app). Drivers sign in by scanning a QR from the owner.
@main
struct FleetPulseDriverApp: App {
    @State private var store = DriverStore()

    var body: some Scene {
        WindowGroup {
            DriverRootView()
                .environment(store)
                .fontDesign(.rounded)
                .tint(DriverTheme.accent)
        }
    }
}

struct DriverRootView: View {
    @Environment(DriverStore.self) private var store
    @State private var joinError: String?

    var body: some View {
        Group {
            if !DriverConfig.isConfigured {
                ContentUnavailableView(
                    "Not Connected Yet",
                    systemImage: "icloud.slash",
                    description: Text("Add the Supabase Project URL and publishable key in DriverConfig.swift, then build again.")
                )
            } else if store.isSignedIn {
                DriverTabView()
            } else {
                JoinView(externalError: $joinError)
            }
        }
        .animation(.default, value: store.isSignedIn)
        // Opened from the driver website ("Open in the iPhone app") or a shared link.
        .onOpenURL { url in
            guard !store.isSignedIn else { return }
            Task {
                do { try await store.join(with: url.absoluteString) } catch { joinError = error.localizedDescription }
            }
        }
    }
}
