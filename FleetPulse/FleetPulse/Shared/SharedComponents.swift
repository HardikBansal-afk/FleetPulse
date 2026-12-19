import SwiftUI
import SwiftData
import UIKit

// MARK: - App session

/// The owner's sign-in and guest state. Drivers have their own app (FleetPulse Driver) and website,
/// so this app is for the owner only.
@Observable
final class AppSession {
    private(set) var isSignedIn: Bool

    /// Guest mode: a read-only demo fleet in memory. Nothing a guest does is saved, and the real
    /// company data on this device is never shown.
    private(set) var isGuest = false
    /// Shown when a guest tries to save something.
    var showGuestPrompt = false
    /// Set when a guest taps "Create Account", so the welcome screen opens sign-up straight away.
    var wantsSignUp = false

    private let defaults: UserDefaults
    private static let signedInKey = "session.isSignedIn"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isSignedIn = defaults.bool(forKey: Self.signedInKey)
    }

    func signIn() {
        isSignedIn = true
        defaults.set(true, forKey: Self.signedInKey)
    }

    func signOut() {
        isSignedIn = false
        defaults.set(false, forKey: Self.signedInKey)
    }

    func enterGuest() {
        isGuest = true
    }

    func leaveGuest(toSignUp: Bool = false) {
        isGuest = false
        showGuestPrompt = false
        wantsSignUp = toSignUp
    }

    /// Runs `action` unless this is a guest, in which case it asks them to create an account.
    func guarded(_ action: () -> Void) {
        if isGuest {
            showGuestPrompt = true
        } else {
            action()
        }
    }
}

/// Attach to any screen or form that has Save buttons, so a guest sees the sign-up prompt there.
struct GuestPromptModifier: ViewModifier {
    @Environment(AppSession.self) private var session

    func body(content: Content) -> some View {
        @Bindable var session = session
        content.alert("Create an Account to Save", isPresented: $session.showGuestPrompt) {
            Button("Create Account") { session.leaveGuest(toSignUp: true) }
            Button("Keep Exploring", role: .cancel) {}
        } message: {
            Text("You're exploring a read-only demo. Create your company account to add your own fleet and save changes.")
        }
    }
}

extension View {
    func guestPrompt() -> some View { modifier(GuestPromptModifier()) }
}

/// A slim banner shown at the top of every guest screen.
struct GuestBanner: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Image(systemName: "eye.fill")
            Text("Guest preview · read-only demo")
                .font(Theme.Font.badge)
            Spacer()
            Button("Create Account") { session.leaveGuest(toSignUp: true) }
                .font(Theme.Font.badge)
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
        }
        .foregroundStyle(Theme.good)
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.s)
        .background(Theme.goodFill)
    }
}

// MARK: - Formatting

extension Double {
    var inr: String {
        formatted(.currency(code: "INR").precision(.fractionLength(0)))
    }

    var compact: String {
        formatted(.number.notation(.compactName))
    }

    /// Short rupee amount using Indian units: ₹950, ₹12.5K, ₹4.2L, ₹1.3Cr.
    var inrCompact: String {
        let sign = self < 0 ? "-" : ""
        let value = abs(self)
        func short(_ number: Double, _ unit: String) -> String {
            "\(sign)₹\(number.formatted(.number.precision(.fractionLength(0...1))))\(unit)"
        }
        switch value {
        case 10_000_000...: return short(value / 10_000_000, "Cr")
        case 100_000...: return short(value / 100_000, "L")
        case 1_000...: return short(value / 1_000, "K")
        default: return short(value, "")
        }
    }
}

extension Date {
    var shortDate: String {
        formatted(date: .abbreviated, time: .omitted)
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Status colours

extension VehicleStatus {
    var color: Color {
        switch self {
        case .readyForTrip: Theme.good
        case .onTrip: Theme.good
        case .underMaintenance: Theme.caution
        case .inactive: Theme.neutral
        }
    }
}

extension TripStatus {
    var color: Color {
        switch self {
        case .booked: Theme.caution
        case .ongoing: Theme.good
        case .completed: Theme.neutral
        }
    }
}

extension ExpiryState {
    /// Expired papers are an alert (red); expiring soon is a caution (orange).
    var color: Color {
        switch self {
        case .valid: .secondary
        case .expiringSoon: Theme.caution
        case .expired: Theme.alert
        }
    }
}

// MARK: - Reusable views

extension View {
    func cardStyle() -> some View {
        self
            .padding(Theme.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    /// A card tinted with a pastel, e.g. for alerts or highlights.
    func tintedCard(_ fill: Color) -> some View {
        self
            .padding(Theme.Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}

struct StatusBadge: View {
    let text: String
    let color: Color
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            if let symbol {
                Image(systemName: symbol)
            }
            Text(text)
                .lineLimit(1)
        }
        .font(Theme.Font.badge)
        .padding(.horizontal, Theme.Space.s)
        .padding(.vertical, Theme.Space.xs)
        .background(color.pastelFill, in: Capsule())
        .foregroundStyle(color)
    }
}

struct KPICard: View {
    let title: String
    let value: String
    let symbol: String
    let tint: Color
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
            Text(value)
                .font(Theme.Font.bigNumber)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let subtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .cardStyle()
        .accessibilityElement(children: .combine)
    }
}

/// Compact, tappable money tile for the dashboard. Three fit side by side on a phone.
struct FinanceTile: View {
    let title: String
    let amount: Double
    let symbol: String
    let tint: Color
    var note: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            Text(amount.inrCompact)
                .font(Theme.Font.number)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let note {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(amount.inr)\(note.map { ", \($0)" } ?? "")")
        .accessibilityHint("Opens the \(title.lowercased()) report")
        .accessibilityAddTraits(.isButton)
    }
}

/// A form row showing a compliance date with a warning icon when it is close or past.
struct ExpiryRow: View {
    let title: String
    let date: Date?

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                if let date {
                    Text(date.shortDate)
                    switch date.expiryState {
                    case .valid:
                        EmptyView()
                    case .expiringSoon:
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.caution)
                    case .expired:
                        Image(systemName: "xmark.octagon.fill").foregroundStyle(Theme.alert)
                    }
                } else {
                    Text("—").foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Compact warning badge for list rows. Renders nothing when the date is comfortably valid.
struct ExpiryBadge: View {
    let title: String
    let date: Date

    var body: some View {
        switch date.expiryState {
        case .valid:
            EmptyView()
        case .expiringSoon(let days):
            StatusBadge(
                text: days == 0 ? "\(title) expires today" : "\(title) expires in \(days)d",
                color: Theme.caution,
                symbol: "exclamationmark.triangle.fill"
            )
        case .expired:
            StatusBadge(text: "\(title) expired", color: Theme.alert, symbol: "xmark.octagon.fill")
        }
    }
}

/// Inline validation messages for forms, shown after the first failed save attempt.
struct ValidationSection: View {
    let errors: [String]

    var body: some View {
        if !errors.isEmpty {
            Section {
                ForEach(errors, id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.Font.detail)
                        .foregroundStyle(Theme.caution)
                }
            } header: {
                Text("Please fix")
            }
        }
    }
}

// MARK: - Receipts

struct ReceiptThumbnail: View {
    let data: Data
    @State private var showViewer = false

    var body: some View {
        if let image = UIImage(data: data) {
            Button {
                showViewer = true
            } label: {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(.quaternary)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View receipt")
            .sheet(isPresented: $showViewer) {
                ReceiptViewer(image: image)
            }
        }
    }
}

struct ReceiptViewer: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView([.horizontal, .vertical]) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .navigationTitle("Receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

nonisolated enum ImageCompressor {
    /// Downscales so the longest edge is at most `maxDimension`, then JPEG-encodes.
    static func compressedJPEG(from data: Data, maxDimension: CGFloat = 1280, quality: CGFloat = 0.6) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: target, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}

// MARK: - Account menu

/// The account menu in each tab's toolbar: company, appearance, driver apps & sync, demo data, sign out.
/// (Kept its old name so every screen that shows it stays unchanged.)
struct RoleSwitcherButton: View {
    @Environment(AppSession.self) private var session
    @Environment(\.modelContext) private var context
    @Environment(ServicePingCenter.self) private var pingCenter
    @Query private var organizations: [Organization]
    @State private var showCloud = false
    @State private var confirmReset = false
    @State private var confirmClearDemo = false
    @State private var confirmSignOut = false
    @AppStorage(AppearanceMode.storageKey) private var appearance = AppearanceMode.system

    private var organization: Organization? { organizations.first }

    var body: some View {
        @Bindable var session = session

        Menu {
            if session.isGuest {
                Section("Guest preview") {
                    Button("Create Company Account", systemImage: "person.crop.circle.badge.plus") {
                        session.leaveGuest(toSignUp: true)
                    }
                    Button("Exit Guest Preview", systemImage: "rectangle.portrait.and.arrow.right") {
                        session.leaveGuest()
                    }
                }
            } else if let organization {
                Section(organization.name) {
                    Label(organization.ownerName, systemImage: "person.crop.circle")
                }
            }

            Picker(selection: $appearance) {
                ForEach(AppearanceMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbol).tag(mode)
                }
            } label: {
                Label("Appearance", systemImage: appearance == .dark ? "moon.fill" : "circle.lefthalf.filled")
            }
            .pickerStyle(.menu)

            if !session.isGuest {
                Button("Driver Apps & Sync", systemImage: "qrcode") { showCloud = true }
            }

            Divider()

            if !session.isGuest, let organization {
                Button(
                    organization.isUsingDemoData ? "Reset Demo Data" : "Replace with Demo Data",
                    systemImage: "arrow.counterclockwise",
                    role: .destructive
                ) {
                    confirmReset = true
                }
                if organization.isUsingDemoData {
                    Button("Clear Demo Data & Set Up My Fleet", systemImage: "square.and.pencil") {
                        confirmClearDemo = true
                    }
                }
            }

            if !session.isGuest {
                Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right") {
                    confirmSignOut = true
                }
            }
        } label: {
            Image(systemName: "person.crop.circle")
                .accessibilityLabel("Account")
        }
        .sheet(isPresented: $showCloud) {
            CloudSettingsView()
        }
        .confirmationDialog(
            "Load demo data?",
            isPresented: $confirmReset,
            titleVisibility: .visible
        ) {
            Button("Load Demo Data", role: .destructive) {
                if let organization {
                    DemoMode.start(for: organization, in: context)
                }
                pingCenter.reset()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every vehicle, crew member, trip and document will be replaced with demo data. Your company account is kept.")
        }
        .confirmationDialog("Clear demo data?", isPresented: $confirmClearDemo, titleVisibility: .visible) {
            Button("Clear & Set Up My Fleet", role: .destructive) {
                if let organization {
                    DemoMode.exit(for: organization, in: context)
                }
                pingCenter.reset()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All demo vehicles, crew, trips and documents will be deleted, and setup will open so you can add your own.")
        }
        .confirmationDialog("Sign out of \(organization?.name ?? "FleetPulse")?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) {
                session.signOut()
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}
