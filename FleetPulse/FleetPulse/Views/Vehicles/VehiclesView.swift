import SwiftUI
import SwiftData
import Charts

// MARK: - Fleet list

struct VehiclesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Vehicle.registrationNumber) private var vehicles: [Vehicle]

    @State private var filter: VehicleFilter = .all
    @State private var searchText = ""
    @State private var showAdd = false
    @State private var showQuickScan = false
    @State private var deleteBlocked = false
    @Environment(AppSession.self) private var session

    private enum VehicleFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case ready = "Ready for Trip"
        case onTrip = "On Trip"
        case maintenance = "Under Maintenance"
        case inactive = "Inactive"

        var id: String { rawValue }

        var status: VehicleStatus? {
            switch self {
            case .all: nil
            case .ready: .readyForTrip
            case .onTrip: .onTrip
            case .maintenance: .underMaintenance
            case .inactive: .inactive
            }
        }
    }

    private var filteredVehicles: [Vehicle] {
        vehicles.filter { vehicle in
            let matchesStatus = filter.status.map { vehicle.status == $0 } ?? true
            let query = searchText.trimmed
            let matchesSearch = query.isEmpty
                || vehicle.registrationNumber.localizedCaseInsensitiveContains(query)
                || vehicle.makeModel.localizedCaseInsensitiveContains(query)
            return matchesStatus && matchesSearch
        }
    }

    private func count(for option: VehicleFilter) -> Int {
        guard let status = option.status else { return vehicles.count }
        return vehicles.filter { $0.status == status }.count
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                filterChips
                SymbolLegendHint()
                    .padding(.horizontal, Theme.Space.l)
                    .padding(.bottom, Theme.Space.s)

                if filteredVehicles.isEmpty {
                    ContentUnavailableView {
                        Label(vehicles.isEmpty ? "No Vehicles" : "No Matches", systemImage: "truck.box")
                    } description: {
                        Text(vehicles.isEmpty ? "Add your first vehicle to start planning trips." : "Try a different filter or search.")
                    } actions: {
                        if vehicles.isEmpty {
                            Button("Add Vehicle") { showAdd = true }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    List {
                        ForEach(filteredVehicles) { vehicle in
                            NavigationLink(value: vehicle) {
                                VehicleRow(vehicle: vehicle)
                            }
                        }
                        .onDelete(perform: delete)
                        .deleteDisabled(session.isGuest)
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Fleet")
            .searchable(text: $searchText, prompt: "Registration or model")
            .navigationDestination(for: Vehicle.self) { vehicle in
                VehicleDetailView(vehicle: vehicle)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    RoleSwitcherButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    SymbolLegendButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Quick Scan", systemImage: "text.viewfinder") { showQuickScan = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add Vehicle", systemImage: "plus") { showAdd = true }
                }
            }
            .sheet(isPresented: $showAdd) {
                VehicleFormView()
            }
            .sheet(isPresented: $showQuickScan) {
                QuickScanView()
            }
            .alert("Can't Delete Vehicle", isPresented: $deleteBlocked) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("This vehicle has a booked or ongoing trip. Complete or cancel the trip first.")
            }
        }
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(VehicleFilter.allCases) { option in
                    Button {
                        filter = option
                    } label: {
                        Text("\(option.rawValue) (\(count(for: option)))")
                            .font(Theme.Font.badge)
                            .padding(.horizontal, Theme.Space.m)
                            .padding(.vertical, Theme.Space.s)
                            .background(filter == option ? Theme.accent : Theme.surface, in: Capsule())
                            .foregroundStyle(filter == option ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private func delete(at offsets: IndexSet) {
        let items = filteredVehicles
        for index in offsets {
            let vehicle = items[index]
            if vehicle.hasOpenTrip {
                deleteBlocked = true
            } else {
                context.delete(vehicle)
            }
        }
    }
}

private struct VehicleRow: View {
    let vehicle: Vehicle

    /// Only worth showing in the list when it's close: due/overdue, or under 1,000 km to go.
    private static let warningKm: Double = 1_000

    var body: some View {
        let next = vehicle.nextService()
        let serviceWarning = next.flatMap { item -> NextService? in
            if item.evaluation.status >= .due { return item }
            if let km = item.evaluation.remainingKm, km < Self.warningKm { return item }
            return nil
        }
        let papersExpired = vehicle.complianceIssues.contains { $0.date.expiryState == .expired }
        let papersExpiring = !papersExpired && !vehicle.complianceIssues.isEmpty
        let docsMissing = !vehicle.missingRequiredDocuments.isEmpty

        HStack(spacing: Theme.Space.m) {
            VehicleIcon(type: vehicle.vehicleType, fuel: vehicle.fuelType, size: 40)

            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(vehicle.registrationNumber)
                    .font(Theme.Font.section)
                Text(vehicle.makeModel)
                    .font(Theme.Font.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let serviceWarning {
                    Label(warningText(serviceWarning), systemImage: "wrench.and.screwdriver")
                        .font(Theme.Font.caption.weight(.medium))
                        .foregroundStyle(serviceWarning.evaluation.status >= .due ? Theme.alert : Theme.caution)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: Theme.Space.s)

            // Icons only; VoiceOver reads the full meaning.
            HStack(spacing: Theme.Space.s) {
                if vehicle.hasActiveSafetyHold {
                    statusIcon("exclamationmark.octagon.fill", Theme.alert, "Safety hold, do not dispatch")
                }
                if papersExpired {
                    statusIcon("doc.badge.clock.fill", Theme.alert, "Papers expired")
                } else if papersExpiring || docsMissing {
                    statusIcon("doc.badge.clock", Theme.caution, docsMissing ? "Documents missing" : "Papers expiring soon")
                }
                statusIcon(vehicle.status.symbol, vehicle.status.color, vehicle.status.title)
            }
            .font(.body)
        }
        .padding(.vertical, Theme.Space.xxs)
    }

    private func statusIcon(_ symbol: String, _ color: Color, _ label: String) -> some View {
        Image(systemName: symbol)
            .foregroundStyle(color)
            .accessibilityLabel(label)
    }

    private func warningText(_ item: NextService) -> String {
        if item.evaluation.status >= .due { return "\(item.schedule.displayName) \(item.evaluation.status.title.lowercased())" }
        if let km = item.evaluation.remainingKm { return "\(item.schedule.displayName) in \(ServicePing.km(km))" }
        return item.schedule.displayName
    }
}

// MARK: - Add / edit vehicle

struct VehicleFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session
    @Query private var allVehicles: [Vehicle]
    @Query private var organizations: [Organization]

    let vehicle: Vehicle?

    @State private var registration: String
    @State private var choice: VehicleModelChoice?
    @State private var specs: VehicleSpecs?
    @State private var vehicleType: VehicleType
    @State private var payload: Double?
    @State private var seats: Int?
    @State private var fuelType: FuelType
    @State private var odometer: Double?
    @State private var insuranceExpiry: Date
    @State private var fitnessExpiry: Date
    @State private var status: VehicleStatus
    @State private var drafts: [DocumentKind: DocumentDraft]
    @State private var attachRequest: AttachmentRequest?
    @State private var previewFile: PickedFile?
    @State private var showErrors = false
    @State private var showCatalog = false
    @State private var lastServiceDate = Date.now
    @State private var lastServiceOdometer: Double?
    @State private var saveError: String?
    @State private var scanNote: (method: ScanMethod, count: Int)?

    init(vehicle: Vehicle? = nil) {
        self.vehicle = vehicle
        let nextYear = Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? .now
        _registration = State(initialValue: vehicle?.registrationNumber ?? "")
        _vehicleType = State(initialValue: vehicle?.vehicleType ?? .lcv)
        _payload = State(initialValue: vehicle.flatMap { $0.payloadCapacityTons > 0 ? $0.payloadCapacityTons : nil })
        _seats = State(initialValue: vehicle?.seatingCapacity)
        _fuelType = State(initialValue: vehicle?.fuelType ?? .diesel)
        _odometer = State(initialValue: vehicle?.odometerKm)
        _insuranceExpiry = State(initialValue: vehicle?.insuranceExpiry ?? nextYear)
        _fitnessExpiry = State(initialValue: vehicle?.fitnessExpiry ?? nextYear)
        _status = State(initialValue: vehicle?.status ?? .readyForTrip)
        _specs = State(initialValue: vehicle?.specs)

        if let vehicle {
            // Older records only have `makeModel`; split it so the picker shows something sensible.
            let words = vehicle.makeModel.split(separator: " ")
            var existing = VehicleModelChoice(
                brand: vehicle.brand.isEmpty ? (words.first.map(String.init) ?? "") : vehicle.brand,
                model: vehicle.modelName.isEmpty ? words.dropFirst().joined(separator: " ") : vehicle.modelName,
                vehicleType: vehicle.vehicleType, fuel: vehicle.fuelType, specs: vehicle.specs
            )
            existing.catalogID = vehicle.catalogID
            _choice = State(initialValue: vehicle.makeModel.isEmpty ? nil : existing)
        } else {
            _choice = State(initialValue: nil)
        }

        var existingDrafts: [DocumentKind: DocumentDraft] = [:]
        if let vehicle {
            for kind in DocumentKind.vehicleFormKinds {
                if let document = vehicle.document(of: kind) {
                    existingDrafts[kind] = DocumentDraft(document: document)
                }
            }
        }
        _drafts = State(initialValue: existingDrafts)
    }

    private var isEditing: Bool { vehicle != nil }
    private var isLockedOnTrip: Bool { vehicle?.status == .onTrip }

    private var typeOptions: [VehicleType] {
        var extra = vehicle.map { [$0.vehicleType] } ?? []
        if let type = choice?.vehicleType { extra.append(type) }
        return VehicleType.options(for: organizations.first?.businessType, including: extra)
    }

    private var requiredKinds: [DocumentKind] {
        DocumentKind.requiredVehicleKinds(fuel: fuelType)
    }

    private var errors: [String] {
        var list: [String] = []
        let reg = Patterns.normalizeRegistration(registration)
        if reg.isEmpty {
            list.append("Enter the registration number.")
        } else if allVehicles.contains(where: {
            Patterns.normalizeRegistration($0.registrationNumber) == reg && $0.id != vehicle?.id
        }) {
            list.append("A vehicle with this registration already exists.")
        }
        if (choice?.displayName ?? "").trimmed.isEmpty { list.append("Choose the brand and model.") }
        if vehicleType.carriesPassengers {
            if (seats ?? 0) <= 0 { list.append("Seating capacity must be at least 1.") }
        } else if (payload ?? 0) <= 0 {
            list.append("Payload capacity must be greater than 0 tons.")
        }
        if odometer == nil || (odometer ?? 0) < 0 { list.append("Enter a valid odometer reading.") }
        if let vehicle, let odometer, odometer < vehicle.odometerKm {
            list.append("Odometer can't go below the current \(ServicePing.km(vehicle.odometerKm)).")
        }
        if !isEditing, let last = lastServiceOdometer, let odometer, last > odometer {
            list.append("Last service odometer can't be higher than the current odometer.")
        }
        // New vehicles must come with their core papers; older records can be completed later from the vault.
        if !isEditing {
            for kind in requiredKinds where drafts[kind] == nil {
                list.append("Attach the \(kind.title).")
            }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ScanButton(title: "Scan RC or Insurance",
                               subtitle: "Fills the registration number and finds the model. The scan is attached as the document.") { capture in
                        await applyScan(capture)
                    }
                    if let scanNote {
                        ScanResultNote(method: scanNote.method, filledCount: scanNote.count)
                    }
                }

                Section {
                    Button { showCatalog = true } label: {
                        HStack(spacing: Theme.Space.m) {
                            VehicleIcon(type: vehicleType, fuel: fuelType, size: 44)
                            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                                Text(choice?.displayName ?? "Choose brand & model")
                                    .font(Theme.Font.rowTitle)
                                    .foregroundStyle(choice == nil ? Theme.accent : Color.primary)
                                Text(choice == nil
                                     ? "Specs and the maker's service routine fill in automatically."
                                     : "\(vehicleType.rawValue) · \(fuelType.rawValue)")
                                    .font(Theme.Font.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)

                    TextField("Registration number", text: $registration)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Picker("Vehicle type", selection: $vehicleType) {
                        ForEach(typeOptions) { type in
                            Label(type.rawValue, systemImage: type.symbol).tag(type)
                        }
                    }
                } header: {
                    Text("Vehicle")
                }

                Section("Specifications") {
                    if vehicleType.carriesPassengers {
                        TextField("Seating capacity (excluding driver)", value: $seats, format: .number)
                            .keyboardType(.numberPad)
                    } else {
                        TextField("Payload capacity (tons)", value: $payload, format: .number)
                            .keyboardType(.decimalPad)
                    }
                    Picker("Fuel type", selection: $fuelType) {
                        ForEach(FuelType.allCases) { fuel in
                            Text(fuel.rawValue).tag(fuel)
                        }
                    }
                    TextField("Odometer (km)", value: $odometer, format: .number)
                        .keyboardType(.decimalPad)
                    if let specs {
                        SpecsSection(specs: specs)
                    }
                }

                if !isEditing {
                    Section {
                        DatePicker("Last full service", selection: $lastServiceDate, in: ...Date.now, displayedComponents: .date)
                        TextField("Odometer at that service (km)", value: $lastServiceOdometer, format: .number)
                            .keyboardType(.decimalPad)
                    } header: {
                        Text("Service Routine")
                    } footer: {
                        if let km = specs?.serviceIntervalKm {
                            Text("Engine oil and oil filter follow the maker's routine (every \(km.formatted()) km\(specs?.serviceIntervalMonths.map { " or \($0) months" } ?? "")). Other components start from suggested intervals you can confirm later.")
                        } else {
                            Text("Starts a schedule for each component with suggested intervals. Confirm them against the service manual afterwards.")
                        }
                    }
                }

                ForEach(DocumentKind.vehicleFormKinds) { kind in
                    documentSection(kind)
                }

                Section {
                    if isLockedOnTrip {
                        LabeledContent("Status", value: VehicleStatus.onTrip.title)
                    } else {
                        Picker("Status", selection: $status) {
                            ForEach(VehicleStatus.allCases.filter { $0 != .onTrip }) { option in
                                Text(option.title).tag(option)
                            }
                        }
                    }
                } header: {
                    Text("Status")
                } footer: {
                    if isLockedOnTrip {
                        Text("Status changes automatically while the vehicle is on a trip.")
                    }
                }

                if showErrors {
                    ValidationSection(errors: errors)
                }
                if let saveError {
                    Section { Text(saveError).foregroundStyle(Theme.caution).font(Theme.Font.detail) }
                }
            }
            .navigationTitle(isEditing ? "Edit Vehicle" : "Add Vehicle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { session.guarded(save) }
                }
            }
            .onAppear {
                if !typeOptions.contains(vehicleType), let first = typeOptions.first {
                    vehicleType = first
                }
            }
            .sheet(isPresented: $showCatalog) {
                CatalogPickerView(allowedTypes: VehicleType.options(for: organizations.first?.businessType)) { picked in
                    apply(picked)
                }
            }
            .attachmentPickers(request: $attachRequest) { slot, file in
                guard case .document(let kind) = slot else { return }
                if drafts[kind] != nil {
                    drafts[kind]?.file = file
                    drafts[kind]?.isNewFile = true
                } else {
                    drafts[kind] = DocumentDraft(kind: kind, file: file, expiryDate: kind.tracksExpiry ? Self.defaultExpiry : nil)
                }
            }
            .documentPreview($previewFile)
            .guestPrompt()
        }
    }

    // MARK: Catalog & scanning

    private func apply(_ picked: VehicleModelChoice) {
        choice = picked
        specs = picked.specs
        if let type = picked.vehicleType { vehicleType = type }
        if let fuel = picked.fuel { fuelType = fuel }
        if let payloadKg = picked.specs?.payloadKg { payload = payloadKg / 1000 }
        if let seatCount = picked.specs?.seats { seats = seatCount }
    }

    private func applyScan(_ capture: ScanCapture) async {
        let (scan, method) = await ScanInterpreter.document(from: capture.text)
        var filled = 0
        if let reg = scan.registration, registration.trimmed.isEmpty {
            registration = reg
            filled += 1
        }
        if choice == nil, let model = VehicleCatalog.match(in: (scan.makeModel ?? "") + " " + capture.text) {
            apply(VehicleModelChoice(catalog: model))
            filled += 1
        }
        let kind = scan.kind ?? .registrationCertificate
        if DocumentKind.vehicleFormKinds.contains(kind) {
            var draft = DocumentDraft(kind: kind, file: capture.file, expiryDate: kind.tracksExpiry ? (scan.expiry ?? Self.defaultExpiry) : nil)
            draft.documentNumber = scan.number ?? ""
            drafts[kind] = draft
            filled += 1
            if kind == .insurance, let expiry = scan.expiry { insuranceExpiry = expiry; filled += 1 }
            if kind == .fitness, let expiry = scan.expiry { fitnessExpiry = expiry; filled += 1 }
        }
        scanNote = (method, filled)
    }

    // MARK: Documents

    private static var defaultExpiry: Date {
        Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? .now
    }

    @ViewBuilder
    private func documentSection(_ kind: DocumentKind) -> some View {
        let isRequired = requiredKinds.contains(kind)

        Section {
            DocumentAttachRow(
                kind: kind,
                file: drafts[kind]?.file,
                isRequired: isRequired,
                onPick: { attachRequest = AttachmentRequest(slot: .document(kind), source: $0) },
                onView: { previewFile = drafts[kind]?.file },
                onRemove: { drafts[kind] = nil }
            )

            switch kind {
            case .insurance:
                DatePicker("Insurance expiry", selection: $insuranceExpiry, displayedComponents: .date)
            case .fitness:
                DatePicker("Fitness expiry", selection: $fitnessExpiry, displayedComponents: .date)
            default:
                if drafts[kind] != nil && kind.tracksExpiry {
                    DatePicker("Valid till", selection: expiryBinding(kind), displayedComponents: .date)
                }
            }

            if drafts[kind] != nil {
                TextField(kind.numberPlaceholder, text: numberBinding(kind))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
            }
        } header: {
            if kind == .registrationCertificate {
                Text("Documents")
            }
        } footer: {
            if kind == .pollution && fuelType == .electric {
                Text("Electric vehicles don't need a PUC certificate.")
            } else if kind == .roadTax {
                Text("Photos are compressed to save space. PDFs up to 10 MB.")
            }
        }
    }

    private func numberBinding(_ kind: DocumentKind) -> Binding<String> {
        Binding(
            get: { drafts[kind]?.documentNumber ?? "" },
            set: { drafts[kind]?.documentNumber = $0 }
        )
    }

    private func expiryBinding(_ kind: DocumentKind) -> Binding<Date> {
        Binding(
            get: { drafts[kind]?.expiryDate ?? Self.defaultExpiry },
            set: { drafts[kind]?.expiryDate = $0 }
        )
    }

    // MARK: Save

    private func save() {
        guard errors.isEmpty, let odometer, let choice else {
            showErrors = true
            return
        }

        let reg = registration.trimmed.uppercased()
        let isPassenger = vehicleType.carriesPassengers
        let payloadValue = isPassenger ? 0 : (payload ?? 0)
        let seatValue = isPassenger ? seats : nil

        let target: Vehicle
        if let vehicle {
            vehicle.registrationNumber = reg
            vehicle.makeModel = choice.displayName
            vehicle.vehicleType = vehicleType
            vehicle.payloadCapacityTons = payloadValue
            vehicle.seatingCapacity = seatValue
            vehicle.fuelType = fuelType
            if odometer > vehicle.odometerKm {
                do {
                    try OdometerManager.record(odometer, source: .manual, enteredBy: ownerName,
                                               evidence: .ownerVerified, vehicle: vehicle, context: context)
                } catch {
                    saveError = error.localizedDescription
                    return
                }
            }
            vehicle.insuranceExpiry = insuranceExpiry
            vehicle.fitnessExpiry = fitnessExpiry
            if !isLockedOnTrip { vehicle.status = status }
            target = vehicle
        } else {
            let newVehicle = Vehicle(
                registrationNumber: reg,
                vehicleType: vehicleType,
                makeModel: choice.displayName,
                payloadCapacityTons: payloadValue,
                fuelType: fuelType,
                odometerKm: odometer,
                insuranceExpiry: insuranceExpiry,
                fitnessExpiry: fitnessExpiry,
                status: status,
                seatingCapacity: seatValue
            )
            context.insert(newVehicle)
            target = newVehicle

            // Dated starting reading and component schedules, so ServicePing and the VVS work from day one.
            let reading = OdometerReading(reading: odometer, source: .initial, enteredBy: ownerName, evidence: .ownerVerified)
            context.insert(reading)
            reading.vehicle = newVehicle
            MaintenanceManager.createSuggestedSchedules(
                for: newVehicle, lastServiceDate: lastServiceDate,
                lastServiceOdometer: lastServiceOdometer ?? odometer, context: context
            )
            MaintenanceManager.applyMakerRoutine(specs, to: newVehicle)
        }

        target.brand = choice.brand
        target.modelName = choice.model
        target.catalogID = choice.catalogID
        target.specs = specs

        // Insurance and fitness documents carry the same dates as the vehicle's compliance fields.
        var finalDrafts = drafts
        finalDrafts[.insurance]?.expiryDate = insuranceExpiry
        finalDrafts[.fitness]?.expiryDate = fitnessExpiry
        DocumentSync.apply(
            finalDrafts,
            kinds: DocumentKind.vehicleFormKinds,
            existing: target.documents,
            context: context
        ) { $0.vehicle = target }

        VitalScoreManager.snapshot(target, trigger: isEditing ? "Vehicle edited" : "Vehicle added", context: context)
        dismiss()
    }

    private var ownerName: String {
        organizations.first?.ownerName ?? "Fleet Manager"
    }
}

// MARK: - Add a document from the vault

struct VehicleDocumentEditor: View {
    let vehicle: Vehicle

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session
    @State private var scanNote: (method: ScanMethod, count: Int)?

    @State private var kind: DocumentKind
    @State private var file: PickedFile?
    @State private var number = ""
    @State private var expiry: Date
    @State private var attachRequest: AttachmentRequest?
    @State private var previewFile: PickedFile?
    @State private var showErrors = false

    init(vehicle: Vehicle, prefill: (scan: DocumentScan, file: PickedFile, method: ScanMethod)? = nil) {
        self.vehicle = vehicle
        let initialKind = prefill?.scan.kind.flatMap { DocumentKind.vehicleKinds.contains($0) ? $0 : nil }
            ?? vehicle.missingRequiredDocuments.first ?? .other
        _kind = State(initialValue: initialKind)
        _expiry = State(initialValue: prefill?.scan.expiry ?? Self.suggestedExpiry(for: initialKind, vehicle: vehicle))
        _file = State(initialValue: prefill?.file)
        _number = State(initialValue: prefill?.scan.number ?? "")
        if let prefill {
            let count = [prefill.scan.kind != nil, prefill.scan.number != nil, prefill.scan.expiry != nil].filter { $0 }.count
            _scanNote = State(initialValue: (prefill.method, count))
        }
    }

    private static func suggestedExpiry(for kind: DocumentKind, vehicle: Vehicle) -> Date {
        switch kind {
        case .insurance: vehicle.insuranceExpiry
        case .fitness: vehicle.fitnessExpiry
        default: vehicle.document(of: kind)?.expiryDate
            ?? Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? .now
        }
    }

    private var replaces: FleetDocument? {
        kind == .other ? nil : vehicle.document(of: kind)
    }

    private var errors: [String] {
        var list: [String] = []
        if file == nil { list.append("Attach a photo or PDF.") }
        if kind == .other && number.trimmed.isEmpty { list.append("Give this document a title.") }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ScanButton(title: "Scan the Document",
                               subtitle: "Reads the type, number and validity date, and attaches the scan.") { capture in
                        let (scan, method) = await ScanInterpreter.document(from: capture.text)
                        var count = 0
                        if let scanned = scan.kind, DocumentKind.vehicleKinds.contains(scanned) { kind = scanned; count += 1 }
                        if let value = scan.number { number = value; count += 1 }
                        if let value = scan.expiry { expiry = value; count += 1 }
                        file = capture.file
                        scanNote = (method, count)
                    }
                    if let scanNote {
                        ScanResultNote(method: scanNote.method, filledCount: scanNote.count)
                    }
                }

                Section {
                    Picker("Document", selection: $kind) {
                        ForEach(DocumentKind.vehicleKinds) { option in
                            Label(option.title, systemImage: option.symbol).tag(option)
                        }
                    }
                } footer: {
                    if replaces != nil {
                        Text("This replaces the current \(kind.shortTitle) in the vault.")
                    }
                }

                Section {
                    DocumentAttachRow(
                        kind: kind,
                        file: file,
                        isRequired: true,
                        onPick: { attachRequest = AttachmentRequest(slot: .document(kind), source: $0) },
                        onView: { previewFile = file },
                        onRemove: { file = nil }
                    )
                }

                Section("Details") {
                    TextField(kind.numberPlaceholder, text: $number)
                    if kind.tracksExpiry {
                        DatePicker("Valid till", selection: $expiry, displayedComponents: .date)
                    }
                }

                if showErrors {
                    ValidationSection(errors: errors)
                }
            }
            .navigationTitle("Add Document")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { session.guarded(save) }
                }
            }
            .onChange(of: kind) { _, newKind in
                if scanNote == nil { expiry = Self.suggestedExpiry(for: newKind, vehicle: vehicle) }
            }
            .attachmentPickers(request: $attachRequest) { _, picked in
                file = picked
            }
            .documentPreview($previewFile)
            .guestPrompt()
        }
    }

    private func save() {
        guard errors.isEmpty, let file else {
            showErrors = true
            return
        }
        let trimmedNumber = number.trimmed
        let expiryDate: Date? = kind.tracksExpiry ? expiry : nil

        if let existing = replaces {
            existing.fileData = file.data
            existing.fileType = file.type
            existing.documentNumber = trimmedNumber.isEmpty ? existing.documentNumber : trimmedNumber
            existing.expiryDate = expiryDate
            existing.addedAt = .now
        } else {
            let document = FleetDocument(
                kind: kind,
                documentNumber: trimmedNumber.isEmpty ? nil : trimmedNumber,
                expiryDate: expiryDate,
                fileType: file.type,
                fileData: file.data
            )
            context.insert(document)
            document.vehicle = vehicle
        }

        if kind == .insurance { vehicle.insuranceExpiry = expiry }
        if kind == .fitness { vehicle.fitnessExpiry = expiry }
        dismiss()
    }
}

// MARK: - Vehicle detail

struct VehicleDetailView: View {
    let vehicle: Vehicle
    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session

    @Query private var organizations: [Organization]

    @State private var showEdit = false
    @State private var showLogMaintenance = false
    @State private var showAddDocument = false
    @State private var showLog = false
    @State private var previewFile: PickedFile?

    private var ownerName: String { organizations.first?.ownerName ?? "Fleet Manager" }

    var body: some View {
        let score = vehicle.vitalScore

        List {
            SafetyHoldSection(vehicle: vehicle)
            headerSection
            documentVaultSection
            serviceHistorySection
            HealthActionsSection(vehicle: vehicle, enteredBy: ownerName)
            ServiceSnapshotSection(vehicle: vehicle, coverage: score.coverage, missing: score.missing)
            FaultsSection(vehicle: vehicle, enteredBy: ownerName)
            detailsSection
            complianceSection
            financialSection
            HealthRecordsSection(vehicle: vehicle)
            VitalScoreSection(vehicle: vehicle, result: score)
            // Compact and tap-to-expand, at the end of the page.
            ServiceScheduleSection(vehicle: vehicle)
        }
        .navigationTitle(vehicle.registrationNumber)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Edit Details", systemImage: "pencil") { showEdit = true }
                    Button("Record Service", systemImage: "wrench.and.screwdriver") { showLogMaintenance = true }
                    ViewLogButton { showLog = true }
                    Divider()
                    Button("Mark Ready for Trip", systemImage: "checkmark.circle") {
                        session.guarded { vehicle.status = .readyForTrip }
                    }
                    .disabled(vehicle.status == .readyForTrip)
                    Button("Send to Maintenance", systemImage: "wrench.and.screwdriver") {
                        session.guarded { vehicle.status = .underMaintenance }
                    }
                    .disabled(vehicle.status == .underMaintenance)
                    Button("Mark Inactive", systemImage: "pause.circle") {
                        session.guarded { vehicle.status = .inactive }
                    }
                    .disabled(vehicle.status == .inactive)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("Vehicle actions")
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            VehicleFormView(vehicle: vehicle)
        }
        .sheet(isPresented: $showLogMaintenance) {
            MaintenanceLogFormView(vehicle: vehicle)
        }
        .sheet(isPresented: $showAddDocument) {
            VehicleDocumentEditor(vehicle: vehicle)
        }
        .sheet(isPresented: $showLog) {
            ActivityLogView(scope: .vehicle(vehicle))
        }
        .documentPreview($previewFile)
        .guestPrompt()
    }

    // MARK: Sections

    private var headerSection: some View {
        Section {
            HStack(spacing: Theme.Space.m) {
                VehicleIcon(type: vehicle.vehicleType, fuel: vehicle.fuelType, size: 56)
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text(vehicle.makeModel).font(Theme.Font.section)
                    Text("\(vehicle.vehicleType.rawValue) · \(vehicle.fuelType.rawValue) · \(vehicle.capacityDescription)")
                        .font(Theme.Font.caption)
                        .foregroundStyle(.secondary)
                    StatusBadge(text: vehicle.status.title, color: vehicle.status.color, symbol: vehicle.status.symbol)
                }
                Spacer()
            }
            .padding(.vertical, Theme.Space.xs)
        }
    }

    private var serviceHistorySection: some View {
        Section {
            Button {
                showLogMaintenance = true
            } label: {
                Label("Record Service or Repair", systemImage: "plus.circle.fill")
            }

            if vehicle.maintenanceLogs.isEmpty {
                Text("No maintenance recorded yet")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(vehicle.sortedMaintenance.prefix(3)) { log in
                    MaintenanceRow(log: log) { evidence in
                        session.guarded {
                            MaintenanceManager.verify(log, as: evidence, vehicle: vehicle, context: context)
                        }
                    }
                }
            }

            NavigationLink {
                VehicleServiceHistoryView(vehicle: vehicle)
            } label: {
                Label("Full Service History & Report", systemImage: "clock.arrow.circlepath")
                    .font(Theme.Font.rowTitle)
            }
        } header: {
            InfoHeader(title: "Service History", info: "Service records are kept for the audit trail and can't be deleted. Open the full history for every record, its parts and the vehicle's service report.")
        }
    }

    private var detailsSection: some View {
        Section("Specifications") {
            LabeledContent("Type", value: vehicle.vehicleType.rawValue)
            LabeledContent(vehicle.vehicleType.carriesPassengers ? "Seating" : "Payload", value: vehicle.capacityDescription)
            LabeledContent("Fuel", value: vehicle.fuelType.rawValue)
            LabeledContent("Odometer", value: "\(vehicle.odometerKm.formatted(.number.precision(.fractionLength(0)))) km")
            if let specs = vehicle.specs {
                SpecsSection(specs: specs)
            }
        }
    }

    private var complianceSection: some View {
        Section("Compliance") {
            ForEach(vehicle.complianceItems) { item in
                ExpiryRow(title: item.title, date: item.date)
            }
        }
    }

    private var sortedDocuments: [FleetDocument] {
        let order = DocumentKind.allCases
        return vehicle.documents.sorted {
            let lhs = order.firstIndex(of: $0.kind) ?? 0
            let rhs = order.firstIndex(of: $1.kind) ?? 0
            return lhs != rhs ? lhs < rhs : $0.addedAt > $1.addedAt
        }
    }

    private var documentVaultSection: some View {
        Section {
            ForEach(vehicle.missingRequiredDocuments) { kind in
                Label("\(kind.title) missing", systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.Font.detail)
                    .foregroundStyle(Theme.caution)
            }

            ForEach(sortedDocuments) { document in
                Button {
                    previewFile = document.file
                } label: {
                    VaultDocumentRow(document: document)
                }
                .buttonStyle(.plain)
            }
            .onDelete { offsets in
                let items = sortedDocuments
                session.guarded { offsets.forEach { context.delete(items[$0]) } }
            }

            Button {
                showAddDocument = true
            } label: {
                Label("Add or Scan Document", systemImage: "plus.circle.fill")
            }
        } header: {
            InfoHeader(title: "Document Vault", info: "Tap a document to view, share or save it. Swipe left to delete. Scanning fills in the type, number and validity date.")
        }
    }

    private var financialSection: some View {
        Section {
            LabeledContent("Earnings", value: vehicle.totalEarnings.inr)
            LabeledContent("Maintenance Spend", value: vehicle.totalMaintenanceCost.inr)
            LabeledContent("Trip Expenses", value: vehicle.totalTripExpenses.inr)
            LabeledContent(vehicle.netProfit >= 0 ? "Net Profit" : "Net Loss") {
                Text(vehicle.netProfit.inr)
                    .fontWeight(.semibold)
                    .foregroundStyle(vehicle.netProfit >= 0 ? Theme.good : Theme.caution)
            }

            Chart {
                BarMark(x: .value("Category", "Earnings"), y: .value("Amount", vehicle.totalEarnings))
                    .foregroundStyle(Theme.good)
                BarMark(x: .value("Category", "Maintenance"), y: .value("Amount", vehicle.totalMaintenanceCost))
                    .foregroundStyle(Theme.caution)
                BarMark(x: .value("Category", "Trip Spend"), y: .value("Amount", vehicle.totalTripExpenses))
                    .foregroundStyle(Theme.caution.opacity(0.55))
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(amount.compact)
                        }
                    }
                }
            }
            .frame(height: 140)
            .padding(.vertical, Theme.Space.xs)

            NavigationLink {
                List(ReportKind.allCases) { kind in
                    NavigationLink {
                        FinancialReportView(kind: kind, vehicle: vehicle)
                    } label: {
                        Label(kind.shortTitle, systemImage: "doc.text.magnifyingglass")
                    }
                }
                .navigationTitle("\(vehicle.registrationNumber) Reports")
            } label: {
                Label("Reports for this vehicle", systemImage: "doc.text.magnifyingglass")
            }
        } header: {
            InfoHeader(title: "Financial Summary", info: "Earnings come from completed trips. Trip expenses count once approved. Reports export to Excel or PDF.")
        }
    }
}

struct MaintenanceRow: View {
    let log: MaintenanceLog
    var onVerify: ((EvidenceLevel) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !log.componentNames.isEmpty {
                Text(log.componentNames.joined(separator: " · "))
                    .font(Theme.Font.badge)
                    .foregroundStyle(Theme.accent)
            }
            HStack {
                Label(log.serviceType.rawValue, systemImage: log.serviceType.symbol)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(log.cost.inr)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            Text(log.descriptionText)
                .font(.footnote)
            Text("\(log.date.shortDate) · \(log.odometerAtService.formatted(.number.precision(.fractionLength(0)))) km · \(log.vendorName)")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !log.partsReplaced.isEmpty {
                Text("Parts: \(log.partsReplaced)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                StatusBadge(
                    text: log.verification.isVerified ? log.verification.title : "Pending verification",
                    color: log.verification.isVerified ? Theme.good : Theme.caution
                )
                if log.hasSpecifications {
                    Image(systemName: "list.bullet.clipboard")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Service specifications recorded")
                }
                if log.invoiceData != nil {
                    Image(systemName: "paperclip")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Invoice attached")
                }
                Spacer()
                if !log.verification.isVerified, let onVerify {
                    Menu("Verify") {
                        Button("As Owner") { onVerify(.ownerVerified) }
                        Button("As Mechanic") { onVerify(.mechanicVerified) }
                    }
                    .font(.caption.weight(.semibold))
                }
            }
            if let due = log.nextServiceDueDate {
                HStack(spacing: 6) {
                    Text("Next due \(due.shortDate)")
                        .font(.caption)
                        .foregroundStyle(due.expiryState.color)
                    ExpiryBadge(title: "Service", date: due)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Record service / maintenance

struct MaintenanceLogFormView: View {
    let vehicle: Vehicle

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session
    @Query private var organizations: [Organization]

    @State private var date = Date.now
    @State private var serviceType: ServiceType = .scheduledService
    @State private var descriptionText = ""
    @State private var parts = ""
    @State private var odometer: Double?
    @State private var cost: Double?
    @State private var vendor = ""
    @State private var selectedScheduleIDs: Set<UUID>
    @State private var verification: EvidenceLevel = .ownerVerified
    @State private var invoice: PickedFile?
    @State private var attachRequest: AttachmentRequest?
    @State private var previewFile: PickedFile?
    @State private var keepOutOfService: Bool
    @State private var showErrors = false
    @State private var saveError: String?

    // Service specifications
    @State private var jobCardNumber = ""
    @State private var technician = ""
    @State private var labourCost: Double?
    @State private var partsCost: Double?
    @State private var oilGrade = ""
    @State private var oilQuantity: Double?
    @State private var nextDueKm: Double?
    @State private var lineItems: [ServiceLineItem] = []
    @State private var capturedBy = "Manual"
    @State private var scanNote: (method: ScanMethod, count: Int)?

    init(vehicle: Vehicle, preselectedScheduleID: UUID? = nil,
         prefill: (scan: ServiceScan, file: PickedFile, method: ScanMethod)? = nil) {
        self.vehicle = vehicle
        _odometer = State(initialValue: vehicle.odometerKm)
        _keepOutOfService = State(initialValue: vehicle.status == .underMaintenance)
        _selectedScheduleIDs = State(initialValue: preselectedScheduleID.map { Set([$0]) } ?? Set<UUID>())
        if let prefill {
            _pendingPrefill = State(initialValue: prefill)
        }
    }

    @State private var pendingPrefill: (scan: ServiceScan, file: PickedFile, method: ScanMethod)?

    private var schedules: [MaintenanceSchedule] {
        vehicle.activeSchedules.sorted { $0.displayName < $1.displayName }
    }

    private var lineItemTotal: Double {
        lineItems.reduce(0) { $0 + $1.amount }
    }

    private var errors: [String] {
        var list: [String] = []
        if descriptionText.trimmed.isEmpty { list.append("Describe the work done.") }
        if vendor.trimmed.isEmpty { list.append("Enter the vendor or workshop name.") }
        if odometer == nil || (odometer ?? 0) < 0 { list.append("Enter a valid odometer reading.") }
        if (cost ?? -1) < 0 { list.append("Enter the cost (0 if covered by warranty).") }
        if serviceType == .scheduledService && !schedules.isEmpty && selectedScheduleIDs.isEmpty {
            list.append("Select the components that were serviced.")
        }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ScanButton(title: "Scan Invoice or Job Card",
                               subtitle: "Fills the date, workshop, cost, parts and next-due reading, and attaches the invoice.") { capture in
                        let (scan, method) = await ScanInterpreter.service(from: capture.text)
                        apply(scan, file: capture.file, method: method)
                    }
                    if let scanNote {
                        ScanResultNote(method: scanNote.method, filledCount: scanNote.count)
                    }
                }

                Section("Service") {
                    DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                    Picker("Type", selection: $serviceType) {
                        ForEach(ServiceType.allCases) { type in
                            Label(type.rawValue, systemImage: type.symbol).tag(type)
                        }
                    }
                    TextField("Work performed", text: $descriptionText, axis: .vertical)
                        .lineLimit(2...5)
                    TextField("Service provider / workshop", text: $vendor)
                        .textInputAutocapitalization(.words)
                }

                if !schedules.isEmpty {
                    Section {
                        ForEach(schedules) { schedule in
                            Toggle(isOn: Binding(
                                get: { selectedScheduleIDs.contains(schedule.id) },
                                set: { isOn in
                                    if isOn { selectedScheduleIDs.insert(schedule.id) } else { selectedScheduleIDs.remove(schedule.id) }
                                }
                            )) {
                                HStack {
                                    Label(schedule.displayName, systemImage: schedule.component.symbol)
                                    Spacer()
                                    let status = MaintenanceManager.evaluation(for: schedule, vehicle: vehicle).status
                                    if status >= .approaching {
                                        StatusBadge(text: status.title, color: status.color)
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("Components Serviced")
                    } footer: {
                        Text("Each selected component's next service is recalculated from this date and odometer.")
                    }
                }

                Section("Cost & Odometer") {
                    TextField("Total cost (₹)", value: $cost, format: .number)
                        .keyboardType(.decimalPad)
                    TextField("Odometer at service (km)", value: $odometer, format: .number)
                        .keyboardType(.decimalPad)
                }

                specificationsSection

                Section {
                    DocumentAttachRow(
                        kind: .other, file: invoice, isRequired: false, title: "Invoice or job card",
                        onPick: { attachRequest = AttachmentRequest(slot: .document(.other), source: $0) },
                        onView: { previewFile = invoice },
                        onRemove: { invoice = nil }
                    )
                    Picker("Verification", selection: $verification) {
                        Text("Owner Verified").tag(EvidenceLevel.ownerVerified)
                        Text("Mechanic Verified").tag(EvidenceLevel.mechanicVerified)
                        Text("Not yet verified").tag(EvidenceLevel.driverEntered)
                    }
                } header: {
                    Text("Evidence")
                } footer: {
                    Text("Schedules and service reminders update only once the service is verified.")
                }

                if vehicle.status != .onTrip {
                    Section {
                        Toggle("Keep vehicle out of service", isOn: $keepOutOfService)
                    } footer: {
                        Text("Turn on while work is in progress. Turn off to return the vehicle to Ready for Trip.")
                    }
                }

                if showErrors {
                    ValidationSection(errors: errors)
                }
                if let saveError {
                    Section { Text(saveError).foregroundStyle(Theme.caution).font(Theme.Font.detail) }
                }
            }
            .navigationTitle("Record Service")
            .navigationBarTitleDisplayMode(.inline)
            .attachmentPickers(request: $attachRequest) { _, file in invoice = file }
            .documentPreview($previewFile)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { session.guarded(save) }
                }
            }
            .onAppear {
                if let prefill = pendingPrefill {
                    apply(prefill.scan, file: prefill.file, method: prefill.method)
                    pendingPrefill = nil
                }
            }
            .guestPrompt()
        }
    }

    // MARK: Specification section

    private var specificationsSection: some View {
        Section {
            TextField("Job card / invoice no.", text: $jobCardNumber)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            TextField("Technician / advisor", text: $technician)
                .textInputAutocapitalization(.words)
            HStack {
                TextField("Engine oil grade, e.g. 15W-40", text: $oilGrade)
                    .textInputAutocapitalization(.characters)
                TextField("Litres", value: $oilQuantity, format: .number)
                    .keyboardType(.decimalPad)
                    .frame(maxWidth: 72)
                    .multilineTextAlignment(.trailing)
            }
            TextField("Labour cost (₹)", value: $labourCost, format: .number)
                .keyboardType(.decimalPad)
            TextField("Parts cost (₹)", value: $partsCost, format: .number)
                .keyboardType(.decimalPad)
            TextField("Next service due at (km)", value: $nextDueKm, format: .number)
                .keyboardType(.decimalPad)

            ForEach($lineItems) { $item in
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    HStack {
                        Picker("", selection: $item.kind) {
                            ForEach(ServiceLineItem.Kind.allCases) { kind in
                                Label(kind.title, systemImage: kind.symbol).tag(kind)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        TextField("Item", text: $item.name)
                    }
                    HStack {
                        TextField("Part no.", text: $item.partNumber)
                            .font(Theme.Font.detail)
                        TextField("Qty", value: $item.quantity, format: .number)
                            .keyboardType(.decimalPad)
                            .frame(maxWidth: 48)
                        TextField("₹", value: $item.amount, format: .number)
                            .keyboardType(.decimalPad)
                            .frame(maxWidth: 90)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .onDelete { lineItems.remove(atOffsets: $0) }

            Button {
                lineItems.append(ServiceLineItem())
            } label: {
                Label("Add Part, Fluid or Labour Line", systemImage: "plus")
            }

            if !lineItems.isEmpty {
                LabeledContent("Line items total", value: lineItemTotal.inr)
                    .font(Theme.Font.detail)
            }
        } header: {
            Text("Service Specifications")
        } footer: {
            Text("Optional. Scanning an invoice fills these in; they appear in the vehicle's service history and reports. Parts replaced: list them as lines above or note them here.")
        }
    }

    // MARK: Scan

    /// Keywords on an invoice that mean a scheduled component was serviced.
    private static let componentKeywords: [ServiceComponent: [String]] = [
        .engineOil: ["engine oil", "oil change", "15w", "10w", "5w", "20w"],
        .oilFilter: ["oil filter"],
        .airFilter: ["air filter", "air cleaner"],
        .fuelFilter: ["fuel filter", "diesel filter"],
        .coolant: ["coolant"],
        .gearboxOil: ["gear oil", "gearbox oil", "transmission oil"],
        .differentialOil: ["differential", "diff oil"],
        .brakeInspection: ["brake"],
        .tyreInspection: ["tyre", "tire", "wheel alignment", "rotation"]
    ]

    private func apply(_ scan: ServiceScan, file: PickedFile, method: ScanMethod) {
        var count = 0
        if let value = scan.date { date = min(value, .now); count += 1 }
        if let value = scan.vendor, vendor.trimmed.isEmpty { vendor = value; count += 1 }
        if let value = scan.work, descriptionText.trimmed.isEmpty { descriptionText = value; count += 1 }
        if let value = scan.odometer { odometer = value; count += 1 }
        if let value = scan.totalCost { cost = value; count += 1 }
        if let value = scan.jobCardNumber { jobCardNumber = value; count += 1 }
        if let value = scan.technician { technician = value; count += 1 }
        if let value = scan.labourCost { labourCost = value; count += 1 }
        if let value = scan.partsCost { partsCost = value; count += 1 }
        if let value = scan.oilGrade { oilGrade = value; count += 1 }
        if let value = scan.nextServiceDueKm { nextDueKm = value; count += 1 }
        if !scan.lineItems.isEmpty { lineItems = scan.lineItems; count += scan.lineItems.count }
        if descriptionText.trimmed.isEmpty, !scan.lineItems.isEmpty {
            descriptionText = scan.lineItems.prefix(4).map(\.name).joined(separator: ", ")
        }

        // Tick the components the invoice mentions.
        let text = (scan.lineItems.map(\.name) + [scan.work ?? "", scan.oilGrade ?? ""]).joined(separator: " ").lowercased()
        for schedule in schedules {
            if let words = Self.componentKeywords[schedule.component], words.contains(where: { text.contains($0) }) {
                selectedScheduleIDs.insert(schedule.id)
            }
        }
        if !selectedScheduleIDs.isEmpty { serviceType = .scheduledService }

        invoice = file
        capturedBy = method.rawValue
        scanNote = (method, count)
    }

    // MARK: Save

    private func save() {
        guard errors.isEmpty, let odometer else {
            showErrors = true
            return
        }
        do {
            let log = try MaintenanceManager.recordService(
                vehicle: vehicle, date: date, odometer: odometer,
                schedules: schedules.filter { selectedScheduleIDs.contains($0.id) },
                serviceType: serviceType, work: descriptionText.trimmed, parts: parts.trimmed,
                provider: vendor.trimmed, cost: cost ?? 0, invoice: invoice, verification: verification,
                enteredBy: organizations.first?.ownerName ?? "Fleet Manager", context: context
            )
            log.jobCardNumber = jobCardNumber.trimmed
            log.technician = technician.trimmed
            log.labourCost = labourCost ?? 0
            log.partsCost = partsCost ?? 0
            log.oilGrade = oilGrade.trimmed
            log.oilQuantityLitres = oilQuantity
            log.nextServiceDueKm = nextDueKm
            log.lineItems = lineItems.filter { !$0.name.trimmed.isEmpty }
            log.partsReplaced = log.lineItems.filter { $0.kind == .part }.map(\.name).joined(separator: ", ")
            log.capturedBy = capturedBy
        } catch {
            saveError = error.localizedDescription
            return
        }

        if vehicle.status != .onTrip {
            if keepOutOfService {
                vehicle.status = .underMaintenance
            } else if vehicle.status == .underMaintenance {
                vehicle.status = .readyForTrip
            }
        }
        dismiss()
    }
}

#Preview {
    VehiclesView()
        .modelContainer(SampleData.previewContainer)
        .environment(AppSession())
        .environment(ServicePingCenter())
        .environment(CloudSync())
}
