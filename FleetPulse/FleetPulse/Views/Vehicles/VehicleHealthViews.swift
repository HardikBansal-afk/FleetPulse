import SwiftUI
import SwiftData

// MARK: - Safety hold banner

struct SafetyHoldSection: View {
    let vehicle: Vehicle
    @State private var clearing: SafetyHold?

    var body: some View {
        if vehicle.hasActiveSafetyHold {
            Section {
                ForEach(vehicle.activeSafetyHolds) { hold in
                    HStack(spacing: Theme.Space.m) {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(Theme.alert)
                        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                            Text("Safety hold · don't dispatch")
                                .font(Theme.Font.rowTitle)
                                .foregroundStyle(Theme.alert)
                            Text(hold.reason)
                                .font(Theme.Font.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: Theme.Space.s)
                        InfoButton("Placed \(hold.createdAt.formatted(date: .abbreviated, time: .shortened)).\n\n\(hold.reason)\n\nNew trips are blocked until an inspection clears it, whatever the condition score says.",
                                   title: "Safety hold")
                        Button("Clear") { clearing = hold }
                            .font(Theme.Font.badge)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .listRowBackground(Theme.alertFill.opacity(0.5))
                }
            }
            .sheet(item: $clearing) { hold in
                SafetyClearanceView(hold: hold, vehicle: vehicle)
            }
        }
    }
}

struct SafetyClearanceView: View {
    let hold: SafetyHold
    let vehicle: Vehicle

    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Query private var organizations: [Organization]

    @State private var inspector = ""
    @State private var inspectionDate = Date.now
    @State private var notes = ""
    @State private var authorizedBy = ""
    @State private var confirmed = false
    @State private var errorMessage: String?

    var body: some View {
        let blocker = SafetyManager.clearanceBlocker(hold, vehicle: vehicle)

        NavigationStack {
            Form {
                Section("Hold") {
                    Text(hold.reason).font(.subheadline)
                    if let blocker {
                        Label(blocker, systemImage: "lock.fill")
                            .font(Theme.Font.detail)
                            .foregroundStyle(Theme.alert)
                    }
                }
                Section("Clearance inspection") {
                    TextField("Inspected by (mechanic / inspector)", text: $inspector)
                        .textInputAutocapitalization(.words)
                    DatePicker("Inspection date", selection: $inspectionDate, in: ...Date.now, displayedComponents: .date)
                    TextField("Findings and work confirmed", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }
                Section {
                    TextField("Authorised by", text: $authorizedBy)
                        .textInputAutocapitalization(.words)
                    Toggle("I confirm the vehicle was inspected and is safe to dispatch", isOn: $confirmed)
                        .font(.subheadline)
                } header: {
                    Text("Authorisation")
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.caution).font(Theme.Font.detail) }
                }
            }
            .navigationTitle("Clear Safety Hold")
            .navigationBarTitleDisplayMode(.inline)
            .guestPrompt()
            .onAppear { if authorizedBy.isEmpty { authorizedBy = organizations.first?.ownerName ?? "" } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Clear Hold") { session.guarded {
                        do {
                            try SafetyManager.clear(hold, inspector: inspector, inspectionDate: inspectionDate, notes: notes,
                                                    authorizedBy: authorizedBy, vehicle: vehicle, context: context)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    } }
                    .disabled(blocker != nil || !confirmed)
                }
            }
        }
    }
}

// MARK: - Vital score

struct VitalScoreSection: View {
    let vehicle: Vehicle
    let result: VitalScoreResult
    @State private var isExpanded = false

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $isExpanded) {
                ForEach(result.categories, id: \.category) { category in
                    PenaltyRow(category: category)
                }
                Label(result.recommendedAction, systemImage: "wrench.and.screwdriver")
                    .font(Theme.Font.detail.weight(.medium))
            } label: {
                HStack(spacing: Theme.Space.m) {
                    VitalScoreRing(result: result, size: 36)
                    VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                        Text("Condition Score")
                            .font(Theme.Font.rowTitle)
                        Text(result.status.title + (result.isProvisional && result.score != nil ? " · provisional" : ""))
                            .font(Theme.Font.caption)
                            .foregroundStyle(result.status.color)
                    }
                }
            }
        } header: {
            InfoHeader(title: "Condition", info: "A summary of recorded maintenance, fuel, inspection and fault data. It is not a mechanical diagnosis or a certified safety rating. Updated \(lastUpdated.formatted(date: .abbreviated, time: .shortened)).")
        }
    }

    private var lastUpdated: Date {
        vehicle.vitalScoreRecords.map(\.computedAt).max() ?? .now
    }
}

private struct PenaltyRow: View {
    let category: VitalCategoryResult

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(category.category.title)
                    .font(.subheadline)
                Spacer()
                if let penalty = category.penalty {
                    Text("−\(VitalScoreEngine.format(penalty)) / \(Int(category.category.maxPenalty))")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(penalty >= 0.5 ? Theme.caution : Color.secondary)
                } else {
                    Text("Not scored")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            ProgressView(value: min(category.penalty ?? 0, category.category.maxPenalty), total: category.category.maxPenalty)
                .tint(Theme.caution)
                .opacity(category.penalty == nil ? 0.3 : 1)
            Text(category.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Quick actions

struct HealthActionsSection: View {
    let vehicle: Vehicle
    let enteredBy: String

    @State private var showInspection = false
    @State private var showFault = false
    @State private var showFuel = false
    @State private var showOdometer = false

    var body: some View {
        Section {
            HStack(spacing: Theme.Space.s) {
                action("Inspect", "checklist") { showInspection = true }
                action("Fault", "exclamationmark.bubble") { showFault = true }
                action("Fuel", "fuelpump") { showFuel = true }
                action("Odometer", "gauge.with.dots.needle.67percent") { showOdometer = true }
            }
            .listRowInsets(EdgeInsets(top: Theme.Space.s, leading: Theme.Space.s, bottom: Theme.Space.s, trailing: Theme.Space.s))
        } header: {
            Text("Quick Actions")
        }
        .sheet(isPresented: $showInspection) {
            InspectionFormView(vehicle: vehicle, inspector: enteredBy, evidence: .ownerVerified)
        }
        .sheet(isPresented: $showFault) {
            FaultFormView(vehicle: vehicle, reporter: enteredBy, evidence: .ownerVerified)
        }
        .sheet(isPresented: $showFuel) {
            FuelFormView(vehicle: vehicle, enteredBy: enteredBy, isDriver: false, trip: nil)
        }
        .sheet(isPresented: $showOdometer) {
            OdometerFormView(vehicle: vehicle, enteredBy: enteredBy)
        }
    }

    private func action(_ title: String, _ symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: Theme.Space.xs) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                Text(title)
                    .font(Theme.Font.caption.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s)
            .background(Theme.goodFill.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title == "Inspect" ? "New inspection" : title == "Fault" ? "Report fault" : title == "Fuel" ? "Log fuel" : "Update odometer")
    }
}

// MARK: - Service schedule

struct ServiceScheduleSection: View {
    let vehicle: Vehicle

    @State private var editing: MaintenanceSchedule?
    @State private var showNew = false
    @State private var showSetup = false
    @State private var showRecord = false
    @State private var isExpanded = false

    var body: some View {
        let rows = vehicle.activeSchedules
            .map { (schedule: $0, evaluation: MaintenanceManager.evaluation(for: $0, vehicle: vehicle)) }
            .sorted { lhs, rhs in
                if lhs.evaluation.status != rhs.evaluation.status { return lhs.evaluation.status > rhs.evaluation.status }
                return (lhs.evaluation.remainingDays ?? Int.max) < (rhs.evaluation.remainingDays ?? Int.max)
            }
        let attention = rows.filter { $0.evaluation.status >= .approaching }.count

        Section {
            if rows.isEmpty {
                Button { showSetup = true } label: {
                    Label("Set Up Service Schedule", systemImage: "calendar.badge.plus")
                }
            } else {
                DisclosureGroup(isExpanded: $isExpanded) {
                    ForEach(rows, id: \.schedule.id) { row in
                        Button { editing = row.schedule } label: {
                            ScheduleRow(schedule: row.schedule, evaluation: row.evaluation)
                        }
                        .buttonStyle(.plain)
                    }
                    HStack {
                        Button { showRecord = true } label: {
                            Label("Record Service", systemImage: "plus.circle.fill")
                        }
                        Spacer()
                        Button { showNew = true } label: {
                            Label("Add Component", systemImage: "plus")
                        }
                    }
                    .font(Theme.Font.detail)
                    .buttonStyle(.borderless)
                } label: {
                    HStack(spacing: Theme.Space.m) {
                        Image(systemName: (rows.first?.evaluation.status ?? .normal).symbol)
                            .foregroundStyle(attention == 0 ? Theme.good : rows[0].evaluation.status.color)
                        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                            Text("\(rows.count) components")
                                .font(Theme.Font.rowTitle)
                            Text(attention == 0 ? "All on track" : "Next: \(rows[0].schedule.displayName) · \(rows[0].evaluation.status.title)")
                                .font(Theme.Font.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } header: {
            InfoHeader(title: "Upcoming Services", info: "Service is due at whichever limit (km or days) comes first. Intervals marked Suggested are starting points — tap a component to confirm it against the maker's service manual.")
        }
        .sheet(item: $editing) { schedule in
            ScheduleEditorView(vehicle: vehicle, schedule: schedule)
        }
        .sheet(isPresented: $showNew) {
            ScheduleEditorView(vehicle: vehicle, schedule: nil)
        }
        .sheet(isPresented: $showSetup) {
            ScheduleSetupView(vehicle: vehicle)
        }
        .sheet(isPresented: $showRecord) {
            MaintenanceLogFormView(vehicle: vehicle)
        }
    }
}

private struct ScheduleRow: View {
    let schedule: MaintenanceSchedule
    let evaluation: ScheduleEvaluation

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: schedule.component.symbol)
                .foregroundStyle(evaluation.status == .normal ? Theme.accent : evaluation.status.color)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(schedule.displayName)
                        .font(.subheadline.weight(.medium))
                    if schedule.intervalSource == .suggested {
                        Text("Suggested")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color(.tertiarySystemFill), in: Capsule())
                    }
                }
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            StatusBadge(text: evaluation.status.title, color: evaluation.status.color)
        }
        .contentShape(Rectangle())
    }

    private var summary: String {
        var parts: [String] = []
        if let remainingKm = evaluation.remainingKm {
            parts.append(remainingKm >= 0 ? "\(ServicePing.km(remainingKm)) left" : "\(ServicePing.km(-remainingKm)) over")
        } else if evaluation.distanceUnavailable {
            parts.append("km not checked")
        }
        if let days = evaluation.remainingDays {
            parts.append(days >= 0 ? "\(days)d left" : "\(-days)d late")
        }
        if let predicted = evaluation.predictedServiceDate, evaluation.status < .due {
            parts.append("est. \(predicted.shortDate)")
        }
        return parts.isEmpty ? "No interval set" : parts.joined(separator: " · ")
    }
}

struct ScheduleSetupView: View {
    let vehicle: Vehicle
    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var lastServiceDate = Date.now
    @State private var lastServiceOdometer: Double?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Last full service", selection: $lastServiceDate, in: ...Date.now, displayedComponents: .date)
                    TextField("Odometer at that service (km)", value: $lastServiceOdometer, format: .number)
                        .keyboardType(.decimalPad)
                } footer: {
                    Text("Creates a schedule for each component that applies to a \(vehicle.vehicleType.rawValue) (\(vehicle.fuelType.rawValue)), using suggested intervals you can then confirm or edit one by one.")
                }
            }
            .navigationTitle("Service Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .guestPrompt()
            .onAppear {
                if let log = vehicle.sortedMaintenance.first {
                    lastServiceDate = log.date
                    lastServiceOdometer = log.odometerAtService
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { session.guarded {
                        MaintenanceManager.createSuggestedSchedules(
                            for: vehicle, lastServiceDate: lastServiceDate,
                            lastServiceOdometer: lastServiceOdometer, context: context
                        )
                        MaintenanceManager.applyMakerRoutine(vehicle.specs, to: vehicle)
                        VitalScoreManager.snapshot(vehicle, trigger: "Service schedule created", context: context)
                        dismiss()
                    } }
                }
            }
        }
    }
}

struct ScheduleEditorView: View {
    let vehicle: Vehicle
    let schedule: MaintenanceSchedule?

    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var component: ServiceComponent
    @State private var customName: String
    @State private var intervalKm: Double?
    @State private var intervalDays: Int?
    @State private var source: IntervalSource
    @State private var lastServiceDate: Date
    @State private var lastServiceOdometer: Double?
    @State private var isActive: Bool
    @State private var showErrors = false

    init(vehicle: Vehicle, schedule: MaintenanceSchedule?) {
        self.vehicle = vehicle
        self.schedule = schedule
        _component = State(initialValue: schedule?.component ?? .custom)
        _customName = State(initialValue: schedule?.customName ?? "")
        _intervalKm = State(initialValue: schedule?.intervalKm)
        _intervalDays = State(initialValue: schedule?.intervalDays)
        _source = State(initialValue: schedule == nil ? .custom : (schedule?.intervalSource ?? .custom))
        _lastServiceDate = State(initialValue: schedule?.lastServiceDate ?? .now)
        _lastServiceOdometer = State(initialValue: schedule?.lastServiceOdometer ?? vehicle.odometerKm)
        _isActive = State(initialValue: schedule?.isActive ?? true)
    }

    private var errors: [String] {
        var list: [String] = []
        if component == .custom && customName.trimmed.isEmpty { list.append("Name the component.") }
        if (intervalKm ?? 0) <= 0 && (intervalDays ?? 0) <= 0 { list.append("Set a kilometre or time interval (or both).") }
        if let km = intervalKm, km < 0 { list.append("Kilometre interval can't be negative.") }
        if let days = intervalDays, days < 0 { list.append("Day interval can't be negative.") }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Component") {
                    if schedule == nil {
                        Picker("Component", selection: $component) {
                            ForEach(ServiceComponent.allCases) { Text($0.title).tag($0) }
                        }
                    } else {
                        LabeledContent("Component", value: component.title)
                    }
                    if component == .custom {
                        TextField("Component name", text: $customName)
                    }
                }
                Section {
                    TextField("Every … km", value: $intervalKm, format: .number)
                        .keyboardType(.numberPad)
                    TextField("Every … days", value: $intervalDays, format: .number)
                        .keyboardType(.numberPad)
                    LabeledContent {
                        Picker("Source", selection: $source) {
                            ForEach(IntervalSource.allCases) { Text($0.shortTitle).tag($0) }
                        }
                        .labelsHidden()
                    } label: {
                        HStack(spacing: Theme.Space.xs) {
                            Text("Source")
                            InfoButton("""
                            Where these intervals come from:

                            • Manufacturer — copied from the maker's service manual or schedule for this exact model. Most reliable.
                            • Suggested — FleetPulse's typical starting point for this kind of vehicle. Check it against the manual, then switch to Manufacturer.
                            • Custom — your own interval, e.g. shorter for dusty routes or heavy loads.

                            The source doesn't change when service is due; it records how much to trust the interval.
                            """, title: "Interval source")
                        }
                    }
                } header: {
                    InfoHeader(title: "Interval", info: "Service is due at whichever limit — km or days — comes first.")
                }
                Section("Last service") {
                    DatePicker("Date", selection: $lastServiceDate, in: ...Date.now, displayedComponents: .date)
                    TextField("Odometer (km)", value: $lastServiceOdometer, format: .number)
                        .keyboardType(.decimalPad)
                }
                if schedule != nil {
                    Section {
                        Toggle("Track this component", isOn: $isActive)
                    }
                }
                if showErrors { ValidationSection(errors: errors) }
            }
            .navigationTitle(schedule == nil ? "Add Component" : "Edit Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .guestPrompt()
            .onChange(of: component) { _, newValue in
                guard schedule == nil,
                      let suggested = SuggestedIntervals.interval(for: newValue, type: vehicle.vehicleType, fuel: vehicle.fuelType)
                else { return }
                intervalKm = suggested.km
                intervalDays = suggested.days
                source = .suggested
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { session.guarded(save) } }
            }
        }
    }

    private func save() {
        guard errors.isEmpty else { showErrors = true; return }
        let km = (intervalKm ?? 0) > 0 ? intervalKm : nil
        let days = (intervalDays ?? 0) > 0 ? intervalDays : nil
        let target: MaintenanceSchedule
        if let schedule {
            target = schedule
        } else {
            target = MaintenanceSchedule(component: component, intervalKm: km, intervalDays: days, intervalSource: source,
                                         lastServiceDate: lastServiceDate, lastServiceOdometer: lastServiceOdometer)
            context.insert(target)
            target.vehicle = vehicle
        }
        target.customName = component == .custom ? customName.trimmed : nil
        target.intervalKm = km
        target.intervalDays = days
        target.intervalSource = source
        target.lastServiceDate = lastServiceDate
        target.lastServiceOdometer = lastServiceOdometer
        target.isActive = isActive
        VitalScoreManager.snapshot(vehicle, trigger: "Service schedule updated", context: context)
        dismiss()
    }
}

// MARK: - Faults

struct FaultsSection: View {
    let vehicle: Vehicle
    let enteredBy: String

    @State private var selected: VehicleFault?

    var body: some View {
        let open = vehicle.unresolvedFaults
        let resolvedCount = vehicle.faults.count - open.count

        Section {
            if open.isEmpty {
                Text("No unresolved faults")
                    .foregroundStyle(.secondary)
            }
            ForEach(open) { fault in
                Button { selected = fault } label: { FaultRow(fault: fault) }
                    .buttonStyle(.plain)
            }
        } header: {
            Text("Active Faults")
        } footer: {
            if resolvedCount > 0 {
                Text("\(resolvedCount) resolved fault\(resolvedCount == 1 ? " is" : "s are") kept in history.")
            }
        }
        .sheet(item: $selected) { fault in
            FaultDetailView(fault: fault, vehicle: vehicle, enteredBy: enteredBy)
        }
    }
}

private struct FaultRow: View {
    let fault: VehicleFault

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(fault.category.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                StatusBadge(text: fault.severity.title, color: fault.severity.color)
            }
            Text(fault.descriptionText)
                .font(.footnote)
                .lineLimit(2)
            Text("\(fault.status.title) · open \(fault.daysOpen()) day\(fault.daysOpen() == 1 ? "" : "s") · \(fault.evidence.title)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

extension FaultSeverity {
    var color: Color {
        switch self {
        case .minor: Theme.caution
        case .moderate: Theme.caution
        case .critical: Theme.alert
        }
    }
}

struct FaultFormView: View {
    let vehicle: Vehicle
    let reporter: String
    let evidence: EvidenceLevel

    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var category: FaultCategory = .other
    @State private var severity: FaultSeverity = .moderate
    @State private var descriptionText = ""
    @State private var showErrors = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Category", selection: $category) {
                        ForEach(FaultCategory.allCases) { Text($0.title).tag($0) }
                    }
                    Picker("Severity", selection: $severity) {
                        ForEach(FaultSeverity.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField("What's wrong?", text: $descriptionText, axis: .vertical)
                        .lineLimit(3...6)
                } footer: {
                    if severity == .critical {
                        Text("A critical fault places a safety hold: the vehicle can't be dispatched until it is repaired, verified and cleared.")
                            .foregroundStyle(Theme.alert)
                    }
                }
                if showErrors && descriptionText.trimmed.isEmpty {
                    ValidationSection(errors: ["Describe the problem."])
                }
            }
            .navigationTitle("Report Fault")
            .navigationBarTitleDisplayMode(.inline)
            .guestPrompt()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Report") {
                        guard !descriptionText.trimmed.isEmpty else { showErrors = true; return }
                        session.guarded {
                            FaultManager.report(category: category, description: descriptionText.trimmed, severity: severity,
                                                reportedBy: reporter, evidence: evidence, vehicle: vehicle, context: context)
                            dismiss()
                        }
                    }
                }
            }
        }
    }
}

struct FaultDetailView: View {
    let fault: VehicleFault
    let vehicle: Vehicle
    let enteredBy: String

    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var repairDate = Date.now
    @State private var work = ""
    @State private var provider = ""
    @State private var cost: Double?
    @State private var odometer: Double?
    @State private var verification: EvidenceLevel = .ownerVerified
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Fault") {
                    LabeledContent("Category", value: fault.category.title)
                    LabeledContent("Severity", value: fault.severity.title)
                    LabeledContent("Status", value: fault.status.title)
                    LabeledContent("Reported", value: "\(fault.reportedAt.shortDate) by \(fault.reportedBy)")
                    LabeledContent("Evidence", value: fault.evidence.title)
                    Text(fault.descriptionText).font(.footnote)
                }

                switch fault.status {
                case .open:
                    Section {
                        DatePicker("Repair date", selection: $repairDate, in: ...Date.now, displayedComponents: .date)
                        TextField("Work performed", text: $work, axis: .vertical).lineLimit(2...4)
                        TextField("Workshop / mechanic", text: $provider)
                        TextField("Cost (₹)", value: $cost, format: .number).keyboardType(.decimalPad)
                        TextField("Odometer (km, optional)", value: $odometer, format: .number).keyboardType(.decimalPad)
                        Picker("Verification", selection: $verification) {
                            Text("Owner Verified").tag(EvidenceLevel.ownerVerified)
                            Text("Mechanic Verified").tag(EvidenceLevel.mechanicVerified)
                            Text("Not yet verified").tag(EvidenceLevel.driverEntered)
                        }
                    } header: {
                        Text("Record Repair")
                    } footer: {
                        Text("The fault stops affecting the condition score only once the repair is verified.")
                    }
                case .repaired:
                    Section("Repair") {
                        LabeledContent("Date", value: fault.repairDate?.shortDate ?? "—")
                        LabeledContent("Work", value: fault.repairWork ?? "—")
                        LabeledContent("By", value: fault.repairProvider ?? "—")
                        Button("Verify as Owner") { session.guarded { verify(.ownerVerified) } }
                        Button("Verify as Mechanic") { session.guarded { verify(.mechanicVerified) } }
                    }
                case .verified:
                    Section("Resolution") {
                        LabeledContent("Verified", value: fault.verifiedAt?.shortDate ?? "—")
                        LabeledContent("By", value: fault.verifiedBy ?? "—")
                    }
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.caution).font(Theme.Font.detail) }
                }
            }
            .navigationTitle("Fault")
            .navigationBarTitleDisplayMode(.inline)
            .guestPrompt()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                if fault.status == .open {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save Repair") { session.guarded(saveRepair) }
                            .disabled(work.trimmed.isEmpty)
                    }
                }
            }
        }
    }

    private func saveRepair() {
        do {
            try FaultManager.recordRepair(
                fault, date: repairDate, work: work.trimmed, provider: provider.trimmed, cost: cost ?? 0,
                odometer: odometer, enteredBy: enteredBy, verification: verification, vehicle: vehicle, context: context
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func verify(_ evidence: EvidenceLevel) {
        do {
            try FaultManager.verify(fault, by: enteredBy, evidence: evidence, vehicle: vehicle, context: context)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Inspection

struct InspectionFormView: View {
    let vehicle: Vehicle
    let inspector: String
    let evidence: EvidenceLevel

    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var responses: [InspectionResponse] = InspectionComponent.allCases.map { InspectionResponse(component: $0) }
    @State private var odometer: Double?
    @State private var errorMessage: String?

    private var hasSeriousSafetyIssue: Bool {
        responses.contains { $0.result == .serious && $0.component.isSafetyCritical }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Odometer (km, optional)", value: $odometer, format: .number)
                        .keyboardType(.decimalPad)
                } footer: {
                    Text("Leave an item on Not checked if you didn't inspect it. It won't be counted as passed.")
                }

                ForEach($responses, id: \.component) { $response in
                    Section(response.component.title) {
                        Picker("Result", selection: $response.result) {
                            Text("Not checked").tag(InspectionResult?.none)
                            ForEach(InspectionResult.allCases) { Text($0.title).tag(Optional($0)) }
                        }
                        if let result = response.result, result != .passed {
                            TextField("Describe the issue", text: $response.note, axis: .vertical)
                                .lineLimit(1...3)
                        }
                    }
                }

                if hasSeriousSafetyIssue {
                    Section {
                        Label("A serious brake, steering or tyre defect will place a DO NOT DISPATCH safety hold on this vehicle.",
                              systemImage: "exclamationmark.octagon.fill")
                            .font(Theme.Font.detail)
                            .foregroundStyle(Theme.alert)
                    }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.caution).font(Theme.Font.detail) }
                }
            }
            .navigationTitle("Inspection · \(vehicle.registrationNumber)")
            .navigationBarTitleDisplayMode(.inline)
            .guestPrompt()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") { session.guarded {
                        do {
                            try InspectionManager.submit(responses: responses, inspector: inspector, evidence: evidence,
                                                         odometer: odometer, vehicle: vehicle, context: context)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    } }
                    .disabled(!responses.contains { $0.result != nil })
                }
            }
        }
    }
}

// MARK: - Fuel & odometer

struct FuelFormView: View {
    let vehicle: Vehicle
    let enteredBy: String
    let isDriver: Bool
    let trip: Trip?

    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var date = Date.now
    @State private var odometer: Double?
    @State private var quantity: Double?
    @State private var amount: Double?
    @State private var isFullTank = true
    @State private var addExpense = true
    @State private var receipt: PickedFile?
    @State private var attachRequest: AttachmentRequest?
    @State private var previewFile: PickedFile?
    @State private var errorMessage: String?
    @State private var scanNote: (method: ScanMethod, count: Int)?
    @State private var pendingPrefill: (scan: FuelScan, file: PickedFile, method: ScanMethod)?

    init(vehicle: Vehicle, enteredBy: String, isDriver: Bool, trip: Trip?,
         prefill: (scan: FuelScan, file: PickedFile, method: ScanMethod)? = nil) {
        self.vehicle = vehicle
        self.enteredBy = enteredBy
        self.isDriver = isDriver
        self.trip = trip
        _pendingPrefill = State(initialValue: prefill)
    }

    private var unit: FuelUnit { FuelUnit.unit(for: vehicle.fuelType) }

    private func apply(_ scan: FuelScan, file: PickedFile, method: ScanMethod) {
        var count = 0
        if let value = scan.date { date = min(value, .now); count += 1 }
        if let value = scan.odometer { odometer = value; count += 1 }
        if let value = scan.quantity { quantity = value; count += 1 }
        if let value = scan.amount { amount = value; count += 1 }
        receipt = file
        scanNote = (method, count)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ScanButton(title: "Scan Fuel Receipt",
                               subtitle: "Fills litres, amount, date and odometer, and attaches the receipt.") { capture in
                        let (scan, method) = await ScanInterpreter.fuel(from: capture.text)
                        apply(scan, file: capture.file, method: method)
                    }
                    if let scanNote {
                        ScanResultNote(method: scanNote.method, filledCount: scanNote.count)
                    }
                }
                Section {
                    DatePicker("Date", selection: $date, in: ...Date.now)
                    TextField("Odometer (km)", value: $odometer, format: .number).keyboardType(.decimalPad)
                    TextField("Quantity (\(unit.symbol))", value: $quantity, format: .number).keyboardType(.decimalPad)
                    TextField("Amount (₹)", value: $amount, format: .number).keyboardType(.decimalPad)
                    Toggle("Filled to full tank", isOn: $isFullTank)
                } footer: {
                    Text("Fuel efficiency uses full-tank to full-tank distances, so mark full fills accurately.")
                }
                Section {
                    DocumentAttachRow(
                        kind: .other, file: receipt, isRequired: false, title: "Fuel receipt",
                        onPick: { attachRequest = AttachmentRequest(slot: .document(.other), source: $0) },
                        onView: { previewFile = receipt },
                        onRemove: { receipt = nil }
                    )
                    if !isDriver {
                        Toggle("Add to expenses", isOn: $addExpense)
                    }
                } header: {
                    Text("Receipt")
                } footer: {
                    Text(isDriver ? "This also files the bill for approval, so you don't need to upload it again in Bills." : "Adds an approved fuel expense so spend reports stay complete.")
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.caution).font(Theme.Font.detail) }
                }
            }
            .navigationTitle("Log Fuel")
            .navigationBarTitleDisplayMode(.inline)
            .attachmentPickers(request: $attachRequest) { _, file in receipt = file }
            .documentPreview($previewFile)
            .onAppear {
                if let prefill = pendingPrefill {
                    apply(prefill.scan, file: prefill.file, method: prefill.method)
                    pendingPrefill = nil
                }
            }
            .guestPrompt()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { session.guarded(save) }
                        .disabled(odometer == nil || (quantity ?? 0) <= 0)
                }
            }
        }
    }

    private func save() {
        guard let odometer, let quantity else { return }
        do {
            try FuelManager.add(
                date: date, odometer: odometer, quantity: quantity, isFullTank: isFullTank, amount: amount ?? 0,
                receipt: receipt?.data, enteredBy: enteredBy, isDriver: isDriver, trip: trip,
                createExpense: isDriver || addExpense, vehicle: vehicle, context: context
            )
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct OdometerFormView: View {
    let vehicle: Vehicle
    let enteredBy: String
    var evidence: EvidenceLevel = .ownerVerified

    @Environment(\.modelContext) private var context
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    @State private var reading: Double?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Current odometer (km)", value: $reading, format: .number)
                        .keyboardType(.decimalPad)
                } footer: {
                    if let latest = OdometerManager.latestValid(vehicle) {
                        Text("Last reading \(ServicePing.km(latest.reading)) on \(latest.recordedAt.shortDate) (\(latest.source.title)).")
                    } else {
                        Text("No dated reading yet.")
                    }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.caution).font(Theme.Font.detail) }
                }
            }
            .navigationTitle("Update Odometer")
            .navigationBarTitleDisplayMode(.inline)
            .guestPrompt()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { session.guarded {
                        guard let reading else { return }
                        do {
                            try OdometerManager.record(reading, source: .manual, enteredBy: enteredBy,
                                                       evidence: evidence, vehicle: vehicle, context: context)
                            VitalScoreManager.snapshot(vehicle, trigger: "Odometer updated", context: context)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    } }
                    .disabled(reading == nil)
                }
            }
        }
    }
}

// MARK: - Records (evidence trail)

struct HealthRecordsSection: View {
    let vehicle: Vehicle

    var body: some View {
        let inspections = vehicle.inspections.sorted { $0.date > $1.date }.prefix(3)
        let fuel = vehicle.fuelRecords.sorted { $0.date > $1.date }.prefix(3)

        Section {
            if inspections.isEmpty && fuel.isEmpty {
                Text("No inspections or fuel records yet").foregroundStyle(.secondary)
            }
            ForEach(Array(inspections)) { record in
                recordRow(
                    symbol: "checklist",
                    title: "Inspection · \(record.answeredCount)/\(InspectionComponent.allCases.count) checked",
                    detail: "\(record.date.shortDate) · \(record.inspectorName) · worst: \(record.worstResult?.title ?? "—")",
                    evidence: record.evidence
                )
            }
            ForEach(Array(fuel)) { record in
                recordRow(
                    symbol: "fuelpump",
                    title: "\(record.quantity.formatted()) \(record.unit.symbol)\(record.isFullTank ? " · full tank" : " · partial")",
                    detail: "\(record.date.shortDate) · \(ServicePing.km(record.odometer)) · \(record.amount.inr)",
                    evidence: record.evidence
                )
            }
        } header: {
            Text("Recent Records")
        }
    }

    private func recordRow(symbol: String, title: String, detail: String, evidence: EvidenceLevel) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            StatusBadge(text: evidence.title, color: evidence.color)
        }
    }
}
