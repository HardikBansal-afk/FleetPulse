import SwiftUI
import SwiftData

/// "Driver App Access" on a driver's profile: show a sign-in QR, see where they are signed in,
/// and sign them out everywhere.
struct DriverAccessSection: View {
    let member: CrewMember

    @Environment(CloudSync.self) private var cloud
    @Environment(AppSession.self) private var session
    @Environment(\.modelContext) private var context
    @Query(sort: \Organization.createdAt) private var organizations: [Organization]

    @State private var devices: [CloudSync.DriverDevice]?
    @State private var invite: CloudSync.DriverInvite?
    @State private var isWorking = false
    @State private var errorText: String?
    @State private var showSetup = false
    @State private var confirmRevoke = false

    var body: some View {
        Section {
            if cloud.isConfigured && cloud.isSignedIn {
                statusRow
                Button {
                    session.guarded(makeInvite)
                } label: {
                    HStack {
                        Label("Show Sign-in QR", systemImage: "qrcode")
                        Spacer()
                        if isWorking { ProgressView() }
                    }
                }
                .disabled(isWorking)

                if let devices, !devices.isEmpty {
                    Button("Sign Out of All Phones", systemImage: "iphone.slash", role: .destructive) {
                        confirmRevoke = true
                    }
                }
            } else {
                Button {
                    showSetup = true
                } label: {
                    Label("Set Up Driver App Access", systemImage: "iphone.and.arrow.forward")
                }
            }
        } header: {
            InfoHeader(
                title: "Driver App Access",
                info: "\(member.name.split(separator: " ").first.map(String.init) ?? "The driver") can use the FleetPulse Driver app on iPhone, or the driver website on Android. Show the QR once to sign in. Each QR works one time, for 48 hours."
            )
        } footer: {
            if let errorText {
                Text(errorText).foregroundStyle(Theme.caution)
            }
        }
        .task(id: cloud.isSignedIn) { await loadDevices() }
        .sheet(item: $invite, onDismiss: { Task { await loadDevices() } }) { invite in
            DriverInviteSheet(invite: invite)
        }
        .sheet(isPresented: $showSetup) {
            CloudSettingsView()
        }
        .confirmationDialog("Sign \(member.name) out of every phone?", isPresented: $confirmRevoke, titleVisibility: .visible) {
            Button("Sign Out Everywhere", role: .destructive) {
                session.guarded {
                    Task {
                        do {
                            try await cloud.revoke(member)
                            await loadDevices()
                        } catch {
                            errorText = error.localizedDescription
                        }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Use this if a phone is lost or the driver leaves. Anything they already sent is kept. They'll need a new QR to sign in again.")
        }
    }

    @ViewBuilder
    private var statusRow: some View {
        if let devices {
            if devices.isEmpty {
                Label("Not signed in on any phone", systemImage: "iphone")
                    .foregroundStyle(.secondary)
            } else {
                let latest = devices.compactMap(\.lastSeen).max()
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Label("Signed in on \(devices.count) phone\(devices.count == 1 ? "" : "s")", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.good)
                    Text(devices.map(\.name).joined(separator: ", ")
                         + (latest.map { " · active \($0.formatted(.relative(presentation: .named)))" } ?? ""))
                        .font(Theme.Font.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            Label("Checking…", systemImage: "iphone")
                .foregroundStyle(.secondary)
        }
    }

    private func loadDevices() async {
        guard cloud.isConfigured, cloud.isSignedIn, !session.isGuest else { return }
        do {
            devices = try await cloud.devices(for: member)
        } catch {
            // The driver may simply not be in the cloud yet; the next sync adds them.
            devices = []
        }
    }

    private func makeInvite() {
        guard let organization = organizations.first else { return }
        isWorking = true
        errorText = nil
        Task {
            do {
                invite = try await cloud.createInvite(for: member, context: context, organization: organization)
            } catch {
                errorText = error.localizedDescription
            }
            isWorking = false
        }
    }
}

/// The one-time sign-in QR, shown on the owner's screen for the driver to scan.
struct DriverInviteSheet: View {
    let invite: CloudSync.DriverInvite
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.l) {
                    Text("Sign in \(invite.driverName)")
                        .font(Theme.Font.title)
                        .multilineTextAlignment(.center)

                    QRCodeView(text: invite.url.absoluteString)
                        .frame(maxWidth: 300)

                    Label("Works once · valid until \(invite.expiresAt.formatted(date: .abbreviated, time: .shortened))",
                          systemImage: "clock")
                        .font(Theme.Font.detail)
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: Theme.Space.m) {
                        instruction("candybarphone", "Android", "Scan with the camera or Google Lens and open the link. The driver website opens, signed in.")
                        instruction("iphone", "iPhone", "Open FleetPulse Driver and tap Scan Sign-in QR. (Scanning with the Camera app opens the website, which also works.)")
                    }
                    .cardStyle()

                    ShareLink(
                        item: invite.url,
                        subject: Text("FleetPulse Driver sign-in"),
                        message: Text("Your FleetPulse Driver sign-in link for \(invite.driverName). It works once.")
                    ) {
                        Label("Send Link Instead", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Label("Anyone with this link can sign in as \(invite.driverName) until it is used. Send it only to them.",
                          systemImage: "lock.fill")
                        .font(Theme.Font.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(Theme.Space.l)
            }
            .background(Theme.background)
            .navigationTitle("Driver Sign-in QR")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func instruction(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.good)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(title).font(Theme.Font.rowTitle)
                Text(text).font(Theme.Font.detail).foregroundStyle(.secondary)
            }
        }
    }
}
