import SwiftUI
import SwiftData

// MARK: - Validation helpers

enum AccountValidation {
    static func isValidEmail(_ email: String) -> Bool {
        email.trimmed.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]{2,}$"#, options: .regularExpression) != nil
    }

    static func passwordProblems(_ password: String) -> [String] {
        var problems: [String] = []
        if password.count < 8 { problems.append("Password must be at least 8 characters.") }
        if !password.contains(where: \.isLetter) || !password.contains(where: \.isNumber) {
            problems.append("Password must include a letter and a number.")
        }
        return problems
    }

    /// 0…3 for the strength meter.
    static func strength(_ password: String) -> Int {
        var score = 0
        if password.count >= 8 { score += 1 }
        if password.contains(where: \.isLetter) && password.contains(where: \.isNumber) { score += 1 }
        if password.count >= 12 || password.contains(where: { !$0.isLetter && !$0.isNumber }) { score += 1 }
        return score
    }
}

// MARK: - Staged sign-up

/// Sign-up in short stages instead of one long form: company → business type → owner → password → review.
/// A small truck drives along the progress road as you go.
struct SignUpFlowView: View {
    var onCancel: () -> Void = {}

    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session

    enum Stage: Int, CaseIterable {
        case company, business, owner, security, review

        var title: String {
            switch self {
            case .company: "Your company"
            case .business: "What do you run?"
            case .owner: "Owner details"
            case .security: "Secure the account"
            case .review: "All set?"
            }
        }

        var subtitle: String {
            switch self {
            case .company: "Your company name appears on reports. Location helps with trips and nearby services."
            case .business: "We'll offer the vehicle types that fit your business."
            case .owner: "Used to sign in on this device."
            case .security: "Stored securely on this device only. It can't be recovered."
            case .review: "Check your details, then create the account."
            }
        }

        var symbol: String {
            switch self {
            case .company: "building.2.fill"
            case .business: "square.grid.2x2.fill"
            case .owner: "person.crop.circle.fill"
            case .security: "lock.fill"
            case .review: "checkmark.seal.fill"
            }
        }

        var shortTitle: String {
            switch self {
            case .company: "Company"
            case .business: "Business"
            case .owner: "Owner"
            case .security: "Password"
            case .review: "Review"
            }
        }
    }

    @State private var stage: Stage = .company
    @State private var movingForward = true

    @State private var companyName = ""
    @State private var state = ""
    @State private var city = ""
    @State private var businessType: OrganizationType = .truckRental
    @State private var ownerName = ""
    @State private var email = ""
    @State private var phone = ""
    @State private var password = ""
    @State private var confirmPassword = ""

    @State private var showErrors = false
    @State private var isCreating = false
    @State private var saveError: String?
    @FocusState private var focused: Field?

    enum Field { case company, city, owner, email, phone, password, confirm }

    private func errors(for stage: Stage) -> [String] {
        var list: [String] = []
        switch stage {
        case .company:
            if companyName.trimmed.isEmpty { list.append("Enter your company name.") }
            if state.isEmpty { list.append("Choose your state or union territory.") }
            if city.isEmpty { list.append("Choose your city.") }
        case .business:
            break
        case .owner:
            if ownerName.trimmed.isEmpty { list.append("Enter the owner's name.") }
            if !AccountValidation.isValidEmail(email) { list.append("Enter a valid email address.") }
            if phone.filter(\.isNumber).count != 10 { list.append("Phone number must have 10 digits.") }
        case .security:
            list += AccountValidation.passwordProblems(password)
            if password != confirmPassword { list.append("Passwords don't match.") }
        case .review:
            list = Stage.allCases.filter { $0 != .review }.flatMap { errors(for: $0) }
        }
        return list
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            RoadProgressView(stages: Stage.allCases.map(\.shortTitle), current: stage.rawValue)
                .padding(.horizontal, Theme.Space.xl)
                .padding(.bottom, Theme.Space.m)

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    VStack(alignment: .leading, spacing: Theme.Space.xs) {
                        Label(stage.title, systemImage: stage.symbol)
                            .font(Theme.Font.title)
                            .foregroundStyle(.primary)
                        Text(stage.subtitle)
                            .font(Theme.Font.detail)
                            .foregroundStyle(.secondary)
                    }

                    stageContent
                        .id(stage)
                        .transition(.asymmetric(
                            insertion: .move(edge: movingForward ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: movingForward ? .leading : .trailing).combined(with: .opacity)
                        ))

                    if showErrors {
                        let problems = errors(for: stage)
                        if !problems.isEmpty {
                            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                                ForEach(problems, id: \.self) { message in
                                    Label(message, systemImage: "exclamationmark.triangle.fill")
                                }
                            }
                            .font(Theme.Font.detail)
                            .foregroundStyle(Theme.caution)
                            .tintedCard(Theme.cautionFill)
                        }
                    }
                }
                .padding(Theme.Space.xl)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)

            footer
        }
        .background(Theme.background)
        .alert(
            "Couldn't Create Account",
            isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    // MARK: Chrome

    private var header: some View {
        HStack {
            Button(stage == .company ? "Cancel" : "Back") {
                if stage == .company { onCancel() } else { go(by: -1) }
            }
            Spacer()
            Text("Step \(stage.rawValue + 1) of \(Stage.allCases.count)")
                .font(Theme.Font.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, Theme.Space.xl)
        .padding(.vertical, Theme.Space.m)
    }

    private var footer: some View {
        Button {
            if stage == .review { createAccount() } else { go(by: 1) }
        } label: {
            HStack {
                if isCreating { ProgressView().tint(.white) }
                Text(stage == .review ? (isCreating ? "Creating…" : "Create Account") : "Continue")
                    .font(Theme.Font.section)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isCreating)
        .padding(.horizontal, Theme.Space.xl)
        .padding(.vertical, Theme.Space.m)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func go(by offset: Int) {
        if offset > 0 && !errors(for: stage).isEmpty {
            withAnimation { showErrors = true }
            return
        }
        guard let next = Stage(rawValue: stage.rawValue + offset) else { return }
        showErrors = false
        movingForward = offset > 0
        withAnimation(.spring(duration: 0.45, bounce: 0.2)) { stage = next }
        focused = switch next {
        case .company: .company
        case .owner: .owner
        case .security: .password
        default: nil
        }
    }

    // MARK: Stages

    @ViewBuilder
    private var stageContent: some View {
        switch stage {
        case .company:
            VStack(spacing: Theme.Space.m) {
                field("Company name", text: $companyName, field: .company)
                    .textInputAutocapitalization(.words)
                    .textContentType(.organizationName)
                StateCityPicker(state: $state, city: $city)
            }
        case .business:
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Space.m), GridItem(.flexible(), spacing: Theme.Space.m)],
                      spacing: Theme.Space.m) {
                ForEach(OrganizationType.allCases) { type in
                    businessCard(type)
                }
            }
        case .owner:
            VStack(spacing: Theme.Space.m) {
                field("Full name", text: $ownerName, field: .owner)
                    .textInputAutocapitalization(.words)
                    .textContentType(.name)
                field("Email", text: $email, field: .email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                field("Phone (10 digits)", text: $phone, field: .phone)
                    .keyboardType(.phonePad)
                    .textContentType(.telephoneNumber)
            }
        case .security:
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                SecureField("Password", text: $password)
                    .textContentType(.newPassword)
                    .focused($focused, equals: .password)
                    .modifier(AuthFieldStyle())
                SecureField("Confirm password", text: $confirmPassword)
                    .textContentType(.newPassword)
                    .focused($focused, equals: .confirm)
                    .modifier(AuthFieldStyle())
                StrengthMeter(score: AccountValidation.strength(password))
                Text("At least 8 characters with a letter and a number.")
                    .font(Theme.Font.caption)
                    .foregroundStyle(.secondary)
            }
        case .review:
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                reviewRow("Company", companyName.trimmed, stage: .company)
                reviewRow("Location", "\(city), \(state)", stage: .company)
                reviewRow("Business", businessType.title, stage: .business)
                reviewRow("Owner", ownerName.trimmed, stage: .owner)
                reviewRow("Email", email.trimmed.lowercased(), stage: .owner)
                reviewRow("Phone", phone.filter(\.isNumber), stage: .owner)
                reviewRow("Password", String(repeating: "•", count: min(password.count, 12)), stage: .security)
            }
            .cardStyle()
        }
    }

    private func field(_ title: String, text: Binding<String>, field: Field) -> some View {
        TextField(title, text: text)
            .focused($focused, equals: field)
            .submitLabel(.next)
            .onSubmit { go(by: 1) }
            .modifier(AuthFieldStyle())
    }

    private func businessCard(_ type: OrganizationType) -> some View {
        let selected = businessType == type
        return Button {
            withAnimation(.snappy) { businessType = type }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack {
                    VehicleIcon(type: type.allowedVehicleTypes.first ?? .lcv, size: 36)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Theme.accent : Color.secondary)
                }
                Text(type.title)
                    .font(Theme.Font.rowTitle)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text(type.subtitle)
                    .font(Theme.Font.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .padding(Theme.Space.m)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .background(selected ? Theme.goodFill : Theme.surface,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func reviewRow(_ label: String, _ value: String, stage target: Stage) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(Theme.Font.detail)
                .foregroundStyle(.secondary)
                .frame(width: 80, alignment: .leading)
            Text(value.isEmpty ? "—" : value)
                .font(Theme.Font.body)
            Spacer()
            Button("Edit") {
                movingForward = false
                withAnimation(.spring(duration: 0.45, bounce: 0.2)) { stage = target }
            }
            .font(Theme.Font.caption)
        }
    }

    // MARK: Save

    private func createAccount() {
        guard errors(for: .review).isEmpty else {
            withAnimation { showErrors = true }
            return
        }
        isCreating = true
        Task {
            // Let the spinner draw before the (deliberately slow) password hashing runs.
            try? await Task.sleep(for: .milliseconds(80))
            do {
                try CredentialStore.save(account: email, password: password)
            } catch {
                saveError = error.localizedDescription
                isCreating = false
                return
            }
            let organization = Organization(
                name: companyName.trimmed,
                businessType: businessType,
                ownerName: ownerName.trimmed,
                email: CredentialStore.normalize(email),
                phone: phone.filter(\.isNumber),
                city: city
            )
            organization.state = state
            context.insert(organization)
            try? context.save()
            isCreating = false
            session.signIn()
        }
    }
}

/// Progress as a road: a truck drives from stage to stage.
struct RoadProgressView: View {
    let stages: [String]
    let current: Int

    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            GeometryReader { geo in
                let count = max(stages.count - 1, 1)
                let step = geo.size.width / CGFloat(count)
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.neutralFill).frame(height: 6)
                    Capsule().fill(Theme.good).frame(width: step * CGFloat(current), height: 6)
                    ForEach(stages.indices, id: \.self) { index in
                        Circle()
                            .fill(index <= current ? Theme.good : Theme.neutralFill)
                            .frame(width: 10, height: 10)
                            .offset(x: step * CGFloat(index) - 5)
                    }
                    Image(systemName: "truck.box.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(Theme.caution)
                        .offset(x: step * CGFloat(current) - 14, y: -16)
                        .animation(.spring(duration: 0.6, bounce: 0.3), value: current)
                }
                .frame(height: 30, alignment: .bottom)
            }
            .frame(height: 30)

            HStack {
                ForEach(stages.indices, id: \.self) { index in
                    Text(stages[index])
                        .font(.caption2.weight(index == current ? .bold : .regular))
                        .foregroundStyle(index <= current ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current + 1) of \(stages.count), \(stages[safe: current] ?? "")")
    }
}

private struct StrengthMeter: View {
    let score: Int

    var body: some View {
        let (label, color): (String, Color) = switch score {
        case 0, 1: ("Weak", Theme.caution)
        case 2: ("Good", Theme.good)
        default: ("Strong", Theme.good)
        }
        HStack(spacing: Theme.Space.s) {
            ForEach(0..<3) { index in
                Capsule()
                    .fill(index < score ? color : Theme.neutralFill)
                    .frame(height: 6)
            }
            Text(label)
                .font(Theme.Font.caption)
                .foregroundStyle(color)
                .frame(width: 52, alignment: .trailing)
        }
        .animation(.snappy, value: score)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Login

struct LoginView: View {
    let organization: Organization

    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session
    @Environment(ServicePingCenter.self) private var pingCenter

    @State private var email: String
    @State private var password = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var errorMessage: String?
    @State private var failedAttempts = 0
    @State private var lockedUntil: Date?
    @State private var showEraseConfirmation = false
    @State private var needsNewPassword = !CredentialStore.hasCredential
    @FocusState private var passwordFocused: Bool

    init(organization: Organization) {
        self.organization = organization
        _email = State(initialValue: organization.email)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Space.xl) {
                brandHeader

                FeatureSlidesView(height: 270)

                VStack(spacing: Theme.Space.m) {
                    if needsNewPassword {
                        newPasswordForm
                    } else {
                        signInForm
                    }
                }
                .cardStyle()

                guestSection
            }
            .padding(Theme.Space.xl)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background)
        .confirmationDialog(
            "Erase \(organization.name) from this device?",
            isPresented: $showEraseConfirmation,
            titleVisibility: .visible
        ) {
            Button("Erase All Data & Start Over", role: .destructive) {
                AccountManager.eraseEverything(context)
                pingCenter.reset()
                session.signOut()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Passwords are stored only on this device and can't be recovered. Erasing deletes every vehicle, crew member, trip, document and report on this device.")
        }
    }

    // MARK: Pieces

    private var brandHeader: some View {
        VStack(spacing: Theme.Space.s) {
            Text(organization.initials)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 68, height: 68)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.Radius.card + 4, style: .continuous))
                .accessibilityHidden(true)

            Text(organization.name)
                .font(Theme.Font.title)
                .multilineTextAlignment(.center)

            Label(organization.businessType.title, systemImage: organization.businessType.symbol)
                .font(Theme.Font.detail)
                .foregroundStyle(.secondary)
        }
        .padding(.top, Theme.Space.l)
    }

    private var signInForm: some View {
        VStack(spacing: Theme.Space.m) {
            TextField("Email", text: $email)
                .keyboardType(.emailAddress)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .onSubmit { passwordFocused = true }
                .modifier(AuthFieldStyle())

            SecureField("Password", text: $password)
                .textContentType(.password)
                .focused($passwordFocused)
                .submitLabel(.go)
                .onSubmit(signIn)
                .modifier(AuthFieldStyle())

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Font.detail)
                    .foregroundStyle(Theme.caution)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button(action: signIn) {
                Text("Sign In")
                    .font(Theme.Font.section)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(email.trimmed.isEmpty || password.isEmpty)

            HStack {
                Button("Forgot password?") { showEraseConfirmation = true }
                Spacer()
                Button("Not \(organization.name)?") { showEraseConfirmation = true }
                    .lineLimit(1)
            }
            .font(Theme.Font.detail)
        }
    }

    /// Shown when the company data exists but this device has no stored password
    /// (e.g. after restoring a backup onto a new phone, since the credential is device-only).
    private var newPasswordForm: some View {
        VStack(spacing: Theme.Space.m) {
            Text("Set a password for this device to continue.")
                .font(Theme.Font.detail)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            SecureField("New password", text: $newPassword)
                .textContentType(.newPassword)
                .modifier(AuthFieldStyle())
            SecureField("Confirm password", text: $confirmPassword)
                .textContentType(.newPassword)
                .modifier(AuthFieldStyle())

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Font.detail)
                    .foregroundStyle(Theme.caution)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button(action: setNewPassword) {
                Text("Save Password")
                    .font(Theme.Font.section)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    private var guestSection: some View {
        VStack(spacing: Theme.Space.s) {
            HStack {
                Rectangle().fill(Color.secondary.opacity(0.3)).frame(height: 1)
                Text("or").font(Theme.Font.caption).foregroundStyle(.secondary)
                Rectangle().fill(Color.secondary.opacity(0.3)).frame(height: 1)
            }
            Button {
                session.enterGuest()
            } label: {
                Label("Continue as Guest", systemImage: "eye")
                    .font(Theme.Font.section)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            Text("Guests see a separate, read-only demo fleet. Your company's data stays locked.")
                .font(Theme.Font.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: Actions

    private func signIn() {
        if let lockedUntil, lockedUntil > .now {
            let seconds = Int(lockedUntil.timeIntervalSinceNow.rounded(.up))
            errorMessage = "Too many attempts. Try again in \(seconds) seconds."
            return
        }
        if CredentialStore.verify(account: email, password: password) {
            failedAttempts = 0
            errorMessage = nil
            password = ""
            session.signIn()
        } else {
            failedAttempts += 1
            password = ""
            if failedAttempts >= 5 {
                failedAttempts = 0
                lockedUntil = Date.now.addingTimeInterval(30)
                errorMessage = "Too many failed attempts. Try again in 30 seconds."
            } else {
                errorMessage = "Incorrect email or password."
            }
        }
    }

    private func setNewPassword() {
        let problems = AccountValidation.passwordProblems(newPassword)
        if let first = problems.first {
            errorMessage = first
            return
        }
        guard newPassword == confirmPassword else {
            errorMessage = "Passwords don't match."
            return
        }
        do {
            try CredentialStore.save(account: organization.email, password: newPassword)
            errorMessage = nil
            needsNewPassword = false
            session.signIn()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct AuthFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.m)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.15))
            )
    }
}

// MARK: - Account management

enum AccountManager {
    /// Deletes the company, every record and the stored password from this device.
    static func eraseEverything(_ context: ModelContext) {
        SampleData.deleteFleetData(context)
        if let organizations = try? context.fetch(FetchDescriptor<Organization>()) {
            organizations.forEach { context.delete($0) }
        }
        try? context.save()
        CredentialStore.delete()
        DocumentPreviewFiles.purge()
    }
}

#Preview("Sign up") {
    SignUpFlowView()
        .modelContainer(SampleData.emptyPreviewContainer)
        .environment(AppSession())
}
