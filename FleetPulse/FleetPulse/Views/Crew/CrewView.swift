import SwiftUI
import SwiftData

// MARK: - Directory

struct CrewView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session
    @Query(sort: \CrewMember.name) private var crew: [CrewMember]

    @State private var filter: CrewFilter = .all
    @State private var searchText = ""
    @State private var showAdd = false
    @State private var logMember: CrewMember?
    @State private var editingMember: CrewMember?
    @State private var deleteBlocked = false

    private enum CrewFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case drivers = "Drivers"
        case helpers = "Helpers"

        var id: String { rawValue }

        var role: CrewRole? {
            switch self {
            case .all: nil
            case .drivers: .driver
            case .helpers: .helper
            }
        }
    }

    private var filteredCrew: [CrewMember] {
        crew.filter { member in
            let matchesRole = filter.role.map { member.role == $0 } ?? true
            let query = searchText.trimmed
            let matchesSearch = query.isEmpty
                || member.name.localizedCaseInsensitiveContains(query)
                || member.phone.contains(query)
            return matchesRole && matchesSearch
        }
    }

    private func count(for option: CrewFilter) -> Int {
        guard let role = option.role else { return crew.count }
        return crew.filter { $0.role == role }.count
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Role", selection: $filter) {
                    ForEach(CrewFilter.allCases) { option in
                        Text("\(option.rawValue) (\(count(for: option)))").tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .padding([.horizontal, .top])
                .padding(.bottom, 8)
                SymbolLegendHint()
                    .padding(.horizontal, Theme.Space.l)
                    .padding(.bottom, Theme.Space.s)

                if filteredCrew.isEmpty {
                    ContentUnavailableView {
                        Label(crew.isEmpty ? "No Crew Yet" : "No Matches", systemImage: "person.3")
                    } description: {
                        Text(crew.isEmpty ? "Add drivers and helpers to start assigning trips." : "Try a different filter or search.")
                    } actions: {
                        if crew.isEmpty {
                            Button("Add Crew Member") { showAdd = true }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    List {
                        ForEach(filteredCrew) { member in
                            NavigationLink {
                                CrewDetailView(member: member)
                            } label: {
                                CrewRow(member: member)
                            }
                            .contextMenu {
                                Button("Edit Profile", systemImage: "pencil") { editingMember = member }
                                ViewLogButton { logMember = member }
                            }
                        }
                        .onDelete(perform: delete)
                        .deleteDisabled(session.isGuest)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Drivers & Crew")
            .searchable(text: $searchText, prompt: "Name or phone")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    RoleSwitcherButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    SymbolLegendButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add Crew", systemImage: "plus") { showAdd = true }
                }
            }
            .sheet(isPresented: $showAdd) {
                CrewFormView()
            }
            .sheet(item: $editingMember) { member in
                CrewFormView(member: member)
            }
            .sheet(item: $logMember) { member in
                ActivityLogView(scope: .crew(member))
            }
            .alert("Can't Delete Crew Member", isPresented: $deleteBlocked) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("This person is assigned to a booked or ongoing trip.")
            }
        }
    }

    private func delete(at offsets: IndexSet) {
        let items = filteredCrew
        for index in offsets {
            let member = items[index]
            if member.openTrips.isEmpty {
                context.delete(member)
            } else {
                deleteBlocked = true
            }
        }
    }
}

private struct CrewRow: View {
    let member: CrewMember

    var body: some View {
        let docsIncomplete = member.document(of: .aadhaar) == nil || (member.role == .driver && member.document(of: .drivingLicense) == nil)
        let licence = licenceProblem

        HStack(spacing: Theme.Space.m) {
            CrewAvatar(initials: member.initials, photoData: member.photoData, size: 40)

            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(member.name)
                    .font(Theme.Font.section)
                Label(member.role.title, systemImage: member.role.symbol)
                    .font(Theme.Font.caption)
                    .foregroundStyle(.secondary)
                if let licence {
                    Text(licence.text)
                        .font(Theme.Font.caption.weight(.medium))
                        .foregroundStyle(licence.color)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: Theme.Space.s)

            HStack(spacing: Theme.Space.s) {
                if docsIncomplete {
                    Image(systemName: "doc.badge.ellipsis")
                        .foregroundStyle(Theme.caution)
                        .accessibilityLabel("Documents incomplete")
                }
                Image(systemName: member.isAvailable ? "checkmark.circle.fill" : "clock.fill")
                    .foregroundStyle(member.isAvailable ? Theme.good : Theme.caution)
                    .accessibilityLabel(member.isAvailable ? "Available" : "Assigned to a trip")
            }
            .font(.body)
        }
        .padding(.vertical, Theme.Space.xxs)
        .contentShape(Rectangle())
    }

    /// Only shown when there's something to act on: missing, expired, or expiring within 30 days.
    private var licenceProblem: (text: String, color: Color)? {
        guard member.role == .driver else { return nil }
        guard let expiry = member.licenseExpiry else { return ("Licence missing", Theme.alert) }
        switch expiry.expiryState {
        case .expired: return ("Licence expired \(expiry.shortDate)", Theme.alert)
        case .expiringSoon: return ("Licence expires \(expiry.shortDate)", Theme.caution)
        case .valid: return nil
        }
    }
}

// MARK: - Add / edit crew

struct CrewFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session

    let member: CrewMember?

    @State private var name: String
    @State private var role: CrewRole
    @State private var age: Int?
    @State private var phone: String
    @State private var experience: Int?
    @State private var licenseNumber: String
    @State private var licenseClass: LicenseClass
    @State private var licenseExpiry: Date
    @State private var dailyRate: Double?
    @State private var isAvailable: Bool
    @State private var photo: PickedFile?
    @State private var drafts: [DocumentKind: DocumentDraft]
    @State private var aadhaarLast4: String
    @State private var aadhaarConsent: Bool
    @State private var attachRequest: AttachmentRequest?
    @State private var previewFile: PickedFile?
    @State private var showErrors = false

    init(member: CrewMember? = nil, defaultRole: CrewRole = .driver) {
        self.member = member
        let nextYear = Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? .now
        _name = State(initialValue: member?.name ?? "")
        _role = State(initialValue: member?.role ?? defaultRole)
        _age = State(initialValue: member?.age)
        _phone = State(initialValue: member?.phone ?? "")
        _experience = State(initialValue: member?.experienceYears)
        _licenseNumber = State(initialValue: member?.licenseNumber ?? "")
        _licenseClass = State(initialValue: member?.licenseClass ?? .hmv)
        _licenseExpiry = State(initialValue: member?.licenseExpiry ?? nextYear)
        _dailyRate = State(initialValue: member?.dailyAllowanceRate)
        _isAvailable = State(initialValue: member?.isAvailable ?? true)
        _photo = State(initialValue: member?.photoData.map { PickedFile(data: $0, type: .image) })
        _aadhaarLast4 = State(initialValue: member?.aadhaarLast4 ?? "")
        _aadhaarConsent = State(initialValue: member?.aadhaarConsentDate != nil)

        var existing: [DocumentKind: DocumentDraft] = [:]
        if let member {
            for kind in DocumentKind.crewFormKinds {
                if let document = member.document(of: kind) {
                    existing[kind] = DocumentDraft(document: document)
                }
            }
        }
        _drafts = State(initialValue: existing)
    }

    private var isEditing: Bool { member != nil }
    private var hasOpenTrips: Bool { !(member?.openTrips.isEmpty ?? true) }

    private var errors: [String] {
        var list: [String] = []
        if name.trimmed.isEmpty { list.append("Enter the full name.") }

        if let age {
            if !(18...70).contains(age) { list.append("Age must be between 18 and 70.") }
        } else {
            list.append("Enter the age.")
        }

        let digits = phone.filter(\.isNumber)
        if digits.count != 10 { list.append("Phone number must have 10 digits.") }

        if let experience {
            if experience < 0 { list.append("Experience cannot be negative.") }
            if let age, experience > max(age - 16, 0) {
                list.append("Experience looks too high for this age.")
            }
        } else {
            list.append("Enter years of experience.")
        }

        if (dailyRate ?? 0) <= 0 { list.append("Enter a daily allowance greater than 0.") }

        if role == .driver {
            if licenseNumber.trimmed.isEmpty { list.append("Licence number is required for drivers.") }
            let today = Calendar.current.startOfDay(for: .now)
            if !isEditing && licenseExpiry < today {
                list.append("Licence expiry must be today or later.")
            }
        } else if drafts[.drivingLicense] != nil && licenseNumber.trimmed.isEmpty {
            list.append("Enter the licence number for the attached licence.")
        }

        if drafts[.aadhaar] != nil {
            if !aadhaarConsent {
                list.append("Confirm consent before storing an Aadhaar copy.")
            }
            let last4 = aadhaarLast4.trimmed
            if !last4.isEmpty && (last4.count != 4 || !last4.allSatisfy(\.isNumber)) {
                list.append("Enter exactly 4 Aadhaar digits, or leave it blank.")
            }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                photoSection

                Section("Personal") {
                    TextField("Full name", text: $name)
                        .textInputAutocapitalization(.words)
                    Picker("Role", selection: $role) {
                        ForEach(CrewRole.allCases) { option in
                            Label(option.title, systemImage: option.symbol).tag(option)
                        }
                    }
                    .disabled(hasOpenTrips)
                    TextField("Age", value: $age, format: .number)
                        .keyboardType(.numberPad)
                    TextField("Phone", text: $phone)
                        .keyboardType(.phonePad)
                    TextField("Experience (years)", value: $experience, format: .number)
                        .keyboardType(.numberPad)
                }

                Section {
                    TextField(
                        role == .driver ? "Licence number (required)" : "Licence number (optional)",
                        text: $licenseNumber
                    )
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()

                    Picker("Licence class", selection: $licenseClass) {
                        ForEach(LicenseClass.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    DatePicker(
                        role == .driver ? "Expiry (required)" : "Expiry",
                        selection: $licenseExpiry,
                        displayedComponents: .date
                    )

                    attachRow(.drivingLicense)
                } header: {
                    Text("Licence")
                } footer: {
                    if role == .helper {
                        Text("Helpers don't need a licence. Leave the number blank to skip it.")
                    } else {
                        Text("Upload a clear photo or PDF of both sides of the licence.")
                    }
                }

                aadhaarSection

                Section("Pay & Availability") {
                    TextField("Daily allowance (₹)", value: $dailyRate, format: .number)
                        .keyboardType(.decimalPad)
                    if isEditing {
                        Toggle("Available for trips", isOn: $isAvailable)
                            .disabled(hasOpenTrips)
                    }
                }

                if showErrors {
                    ValidationSection(errors: errors)
                }
            }
            .navigationTitle(isEditing ? "Edit Crew Member" : "Add \(role.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { session.guarded(save) }
                }
            }
            .guestPrompt()
            .attachmentPickers(request: $attachRequest) { slot, file in
                switch slot {
                case .profilePhoto:
                    photo = file
                case .document(let kind):
                    if drafts[kind] != nil {
                        drafts[kind]?.file = file
                        drafts[kind]?.isNewFile = true
                    } else {
                        drafts[kind] = DocumentDraft(kind: kind, file: file)
                    }
                }
            }
            .documentPreview($previewFile)
        }
    }

    // MARK: Sections

    private var photoSection: some View {
        Section {
            HStack(spacing: 16) {
                CrewAvatar(
                    initials: name.isEmpty ? "?" : name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined(),
                    photoData: photo?.data,
                    size: 64
                )
                VStack(alignment: .leading, spacing: 6) {
                    Text("Photo")
                        .font(.subheadline.weight(.medium))
                    Menu {
                        Button("Choose Photo", systemImage: "photo.on.rectangle") {
                            attachRequest = AttachmentRequest(slot: .profilePhoto, source: .photos)
                        }
                        Button("Choose File", systemImage: "folder") {
                            attachRequest = AttachmentRequest(slot: .profilePhoto, source: .files)
                        }
                        if photo != nil {
                            Button("Remove Photo", systemImage: "trash", role: .destructive) { photo = nil }
                        }
                    } label: {
                        Text(photo == nil ? "Add Photo" : "Change Photo")
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var aadhaarSection: some View {
        Section {
            attachRow(.aadhaar)
            if drafts[.aadhaar] != nil {
                TextField("Last 4 digits (optional)", text: $aadhaarLast4)
                    .keyboardType(.numberPad)
                    .onChange(of: aadhaarLast4) { _, newValue in
                        let digits = String(newValue.filter(\.isNumber).prefix(4))
                        if digits != newValue { aadhaarLast4 = digits }
                    }
                Toggle("\(name.trimmed.isEmpty ? "Crew member" : name.trimmed) consents to storing this copy", isOn: $aadhaarConsent)
                    .font(.subheadline)
            }
        } header: {
            Text("Aadhaar")
        } footer: {
            Text("Upload a masked Aadhaar (only the last 4 digits visible), available from UIDAI's myAadhaar portal. Only the last 4 digits are saved as text; the full number is never stored.")
        }
    }

    private func attachRow(_ kind: DocumentKind) -> some View {
        DocumentAttachRow(
            kind: kind,
            file: drafts[kind]?.file,
            isRequired: false,
            onPick: { attachRequest = AttachmentRequest(slot: .document(kind), source: $0) },
            onView: { previewFile = drafts[kind]?.file },
            onRemove: { drafts[kind] = nil }
        )
    }

    // MARK: Save

    private func save() {
        guard errors.isEmpty, let age, let experience, let dailyRate else {
            showErrors = true
            return
        }

        let trimmedLicense = licenseNumber.trimmed
        let hasLicense = role == .driver || !trimmedLicense.isEmpty
        let storedNumber: String? = hasLicense ? trimmedLicense : nil
        let storedClass: LicenseClass? = hasLicense ? licenseClass : nil
        let storedExpiry: Date? = hasLicense ? licenseExpiry : nil

        let hasAadhaar = drafts[.aadhaar] != nil
        let last4 = aadhaarLast4.trimmed
        let storedLast4: String? = hasAadhaar && !last4.isEmpty ? last4 : nil

        let target: CrewMember
        if let member {
            member.name = name.trimmed
            member.role = role
            member.age = age
            member.phone = phone.filter(\.isNumber)
            member.experienceYears = experience
            member.licenseNumber = storedNumber
            member.licenseClass = storedClass
            member.licenseExpiry = storedExpiry
            member.dailyAllowanceRate = dailyRate
            if !hasOpenTrips { member.isAvailable = isAvailable }
            target = member
        } else {
            let newMember = CrewMember(
                name: name.trimmed,
                role: role,
                age: age,
                phone: phone.filter(\.isNumber),
                experienceYears: experience,
                licenseNumber: storedNumber,
                licenseClass: storedClass,
                licenseExpiry: storedExpiry,
                dailyAllowanceRate: dailyRate,
                isAvailable: true
            )
            context.insert(newMember)
            target = newMember
        }

        if photo?.data != target.photoData {
            target.photoData = photo?.data
        }
        target.aadhaarLast4 = storedLast4
        target.aadhaarConsentDate = hasAadhaar ? (target.aadhaarConsentDate ?? .now) : nil

        // The licence document mirrors the licence fields above, and Aadhaar keeps only a masked reference.
        var finalDrafts = drafts
        finalDrafts[.drivingLicense]?.documentNumber = trimmedLicense
        finalDrafts[.drivingLicense]?.expiryDate = storedExpiry
        finalDrafts[.aadhaar]?.documentNumber = storedLast4.map { "XXXX XXXX \($0)" } ?? ""
        DocumentSync.apply(
            finalDrafts,
            kinds: DocumentKind.crewFormKinds,
            existing: target.documents,
            context: context
        ) { $0.crewMember = target }

        dismiss()
    }
}

#Preview {
    CrewView()
        .modelContainer(SampleData.previewContainer)
        .environment(AppSession())
        .environment(ServicePingCenter())
        .environment(CloudSync())
}
