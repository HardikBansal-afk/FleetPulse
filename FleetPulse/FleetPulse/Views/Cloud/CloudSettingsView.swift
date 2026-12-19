import SwiftUI
import SwiftData

/// "Driver Apps & Sync": connects the owner to the cloud that the FleetPulse Driver app
/// and the driver website use. Opened from the account menu.
struct CloudSettingsView: View {
    @Environment(CloudSync.self) private var cloud
    @Environment(AppSession.self) private var session
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Organization.createdAt) private var organizations: [Organization]

    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var message: String?
    @State private var confirmDelete = false
    @State private var confirmSignOut = false

    private var organization: Organization? { organizations.first }

    var body: some View {
        NavigationStack {
            Form {
                if !cloud.isConfigured {
                    notConfiguredSection
                } else if !cloud.isSignedIn {
                    signInSections
                } else {
                    accountSection
                    howDriversJoinSection
                    recentSection
                    dangerSection
                }
            }
            .navigationTitle("Driver Apps & Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                if email.isEmpty { email = organization?.email ?? "" }
            }
            .confirmationDialog("Delete the cloud copy?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Cloud Copy", role: .destructive) { run { try await cloud.deleteCloudCopy() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Drivers, vehicles, trips, unsent driver updates and every driver sign-in are removed from the cloud. Nothing on this iPhone is deleted. The next sync uploads a fresh copy.")
            }
            .confirmationDialog("Sign out of the cloud?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { Task { await cloud.signOut() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Drivers stay signed in, but they won't get new trips and their updates wait until you sign in again.")
            }
        }
    }

    // MARK: Sections

    private var notConfiguredSection: some View {
        Section {
            Label("The cloud isn't set up in this build", systemImage: "icloud.slash")
                .font(Theme.Font.rowTitle)
            Text("Driver apps need a small free cloud database. Create a Supabase project, run fleetpulse-supabase.sql, then paste the Project URL, publishable key and driver website address into CloudConfig.swift. SETUP-DRIVER-APPS.md walks through it.")
                .font(Theme.Font.detail)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var signInSections: some View {
        Section {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Label("Give drivers their own app", systemImage: "iphone.and.arrow.forward")
                    .font(Theme.Font.rowTitle)
                Text("A cloud account keeps a copy of your drivers, vehicles and trips, so drivers can see their trips on the FleetPulse Driver app (iPhone) or the driver website (Android), and send fuel, bills and checks back to you.")
                    .font(Theme.Font.detail)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, Theme.Space.xs)
        }

        Section {
            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Cloud password (8+ characters)", text: $password)
                .textContentType(.password)
        } header: {
            InfoHeader(title: "Cloud Account", info: "This is a separate password for the cloud, used only by you, the owner. It is sent securely to Supabase and not stored on this iPhone; only a sign-in token is kept in the Keychain.")
        } footer: {
            if let message {
                Text(message).foregroundStyle(Theme.caution)
            }
        }

        Section {
            Button {
                session.guarded { run { try await cloud.signIn(email: email, password: password) } }
            } label: {
                Label("Sign In", systemImage: "person.crop.circle.badge.checkmark")
            }
            .disabled(!canSubmit)

            Button {
                session.guarded {
                    run {
                        let signedIn = try await cloud.signUp(email: email, password: password)
                        if !signedIn {
                            message = "Check \(email) for a confirmation link, then come back and tap Sign In."
                        }
                    }
                }
            } label: {
                Label("Create Cloud Account", systemImage: "person.crop.circle.badge.plus")
            }
            .disabled(!canSubmit)

            if isWorking { ProgressView() }
        }
    }

    private var accountSection: some View {
        Section {
            LabeledContent("Signed in as", value: cloud.auth?.email ?? "")
            LabeledContent("Last synced") {
                if cloud.isSyncing {
                    ProgressView()
                } else {
                    Text(cloud.lastSyncAt.map { $0.formatted(.relative(presentation: .named)) } ?? "Not yet")
                }
            }
            Button {
                guard let organization else { return }
                Task { await cloud.sync(context: context, organization: organization) }
            } label: {
                Label("Sync Now", systemImage: "arrow.triangle.2.circlepath")
            }
            .disabled(cloud.isSyncing || session.isGuest)
        } header: {
            InfoHeader(title: "Cloud", info: "FleetPulse syncs every minute while the app is open: it brings in what drivers sent, then uploads your current drivers, vehicles and trips. This iPhone stays the main copy.")
        } footer: {
            if let error = cloud.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.caution)
            }
        }
    }

    private var howDriversJoinSection: some View {
        Section("How Drivers Join") {
            step(1, "Open Crew, tap a driver, then Show Sign-in QR.")
            step(2, "Android: the driver scans it with the camera or Google Lens. The driver website opens, already signed in.")
            step(3, "iPhone: the driver opens FleetPulse Driver and taps Scan Sign-in QR.")
            step(4, "Each QR works once and for 48 hours. Bills arrive here unapproved, for you to tick.")
        }
    }

    @ViewBuilder
    private var recentSection: some View {
        if !cloud.recentImports.isEmpty {
            Section("Latest From Drivers") {
                ForEach(cloud.recentImports) { item in
                    VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                        Text("\(item.driverName) · \(item.title)")
                            .font(Theme.Font.rowTitle)
                        Text(item.date.formatted(date: .abbreviated, time: .shortened))
                            .font(Theme.Font.caption)
                            .foregroundStyle(.secondary)
                        if let note = item.note {
                            Text(note)
                                .font(Theme.Font.caption)
                                .foregroundStyle(Theme.caution)
                        }
                    }
                }
            }
        }
    }

    private var dangerSection: some View {
        Section {
            Button("Sign Out of Cloud", systemImage: "rectangle.portrait.and.arrow.right") { confirmSignOut = true }
            Button("Delete Cloud Copy", systemImage: "trash", role: .destructive) { confirmDelete = true }
                .disabled(session.isGuest)
        } footer: {
            if let message { Text(message).foregroundStyle(Theme.caution) }
        }
    }

    // MARK: Helpers

    private var canSubmit: Bool {
        email.contains("@") && password.count >= 8 && !isWorking
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Text("\(number)")
                .font(Theme.Font.badge)
                .frame(width: 22, height: 22)
                .background(Theme.goodFill, in: Circle())
                .foregroundStyle(Theme.good)
            Text(text)
                .font(Theme.Font.detail)
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        isWorking = true
        message = nil
        Task {
            do {
                try await action()
                password = ""
            } catch {
                message = error.localizedDescription
            }
            isWorking = false
        }
    }
}
