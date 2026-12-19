import SwiftUI
import SwiftData
import UIKit

@main
struct FleetPulseApp: App {
    @State private var session = AppSession()
    @State private var pingCenter = ServicePingCenter()
    @State private var cloud = CloudSync()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(pingCenter)
                .environment(cloud)
                // One type family and one accent across the whole app.
                .fontDesign(.rounded)
                .tint(Theme.accent)
        }
        .modelContainer(for: SampleData.modelTypes)
    }
}

/// Boot animation → welcome / login / guest → onboarding → the owner's tabs.
/// Drivers use the separate FleetPulse Driver app (iPhone) or the driver website (Android).
struct RootView: View {
    @Environment(AppSession.self) private var session
    @Query(sort: \Organization.createdAt) private var organizations: [Organization]

    @State private var showIntro = true
    @State private var guestContainer: ModelContainer?
    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.system

    var body: some View {
        ZStack {
            content
                .animation(.default, value: session.isSignedIn)
                .animation(.default, value: session.isGuest)

            if showIntro {
                IntroAnimationView {
                    withAnimation(.easeOut(duration: 0.45)) { showIntro = false }
                }
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .task {
            DocumentPreviewFiles.purge()
        }
        // Applied to the window itself, so every screen and sheet switches at once,
        // and "Match iPhone" hands control back to the system setting immediately.
        .onChange(of: appearance, initial: true) { _, mode in
            AppearanceMode.apply(mode)
        }
        .onChange(of: session.isGuest) { _, isGuest in
            // The guest demo lives in memory only and is thrown away on exit.
            guestContainer = isGuest ? SampleData.makeGuestContainer() : nil
        }
    }

    @ViewBuilder
    private var content: some View {
        if session.isGuest {
            if let guestContainer {
                GuestRootView()
                    .modelContainer(guestContainer)
            } else {
                ProgressView("Loading demo fleet…")
                    .task { guestContainer = SampleData.makeGuestContainer() }
            }
        } else if let organization = organizations.first {
            if !session.isSignedIn {
                LoginView(organization: organization)
            } else if !organization.hasCompletedOnboarding {
                OnboardingView(organization: organization)
            } else {
                ManagerTabView()
            }
        } else {
            WelcomeView()
        }
    }
}

/// The read-only demo. Same screens as a signed-in owner, with a banner and save prompts.
struct GuestRootView: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        VStack(spacing: 0) {
            GuestBanner()
            ManagerTabView()
        }
        .guestPrompt()
    }
}

struct ManagerTabView: View {
    @Environment(ServicePingCenter.self) private var pingCenter
    @Environment(CloudSync.self) private var cloud
    @Environment(AppSession.self) private var session
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var vehicles: [Vehicle]
    @Query(sort: \Organization.createdAt) private var organizations: [Organization]
    @State private var showPings = false

    /// Sync with the driver apps only for a signed-in owner (never the guest demo) while the app is open.
    private var shouldSync: Bool {
        scenePhase == .active && cloud.isSignedIn && !session.isGuest
    }

    var body: some View {
        let pings = pingCenter.pings(for: vehicles)

        TabView {
            DashboardView()
                .tabItem { Label("Dashboard", systemImage: "square.grid.2x2.fill") }

            TripsView()
                .tabItem { Label("Trips", systemImage: "road.lanes") }

            VehiclesView()
                .tabItem { Label("Fleet", systemImage: "box.truck.fill") }

            CrewView()
                .tabItem { Label("Crew", systemImage: "person.2.fill") }
        }
        .overlay(alignment: .top) {
            // Only alerts (service due or overdue) interrupt with a banner. Upcoming reminders are under the bell
            // on the Dashboard, and each vehicle, crew member and trip has its own log in its "…" menu.
            if let ping = pingCenter.banner {
                ServicePingBanner(
                    ping: ping,
                    onOpen: {
                        pingCenter.banner = nil
                        showPings = true
                    },
                    onDismiss: { pingCenter.markRead(ping) }
                )
                .padding(.top, Theme.Space.xs)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: ping.id) {
                    try? await Task.sleep(for: .seconds(6))
                    if pingCenter.banner?.id == ping.id { pingCenter.banner = nil }
                }
            }
        }
        .animation(.spring(duration: 0.35), value: pingCenter.banner?.id)
        .task(id: pings.map(\.id)) {
            pingCenter.presentBannerIfNeeded(from: pings)
        }
        .sheet(isPresented: $showPings) {
            ServicePingListView(initialFilter: .dueOverdue)
        }
        .task(id: shouldSync) {
            // Every minute: bring in what drivers sent, then upload trips and vehicles for them.
            guard shouldSync, let organization = organizations.first else { return }
            while !Task.isCancelled {
                await cloud.sync(context: context, organization: organization)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

#Preview("Fresh install") {
    RootView()
        .modelContainer(SampleData.emptyPreviewContainer)
        .environment(AppSession())
        .environment(ServicePingCenter())
        .environment(CloudSync())
}
