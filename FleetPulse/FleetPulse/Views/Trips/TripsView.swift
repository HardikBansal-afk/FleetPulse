import SwiftUI
import SwiftData

// MARK: - Trips list

struct TripsView: View {
    @Query(sort: \Trip.startDate, order: .reverse) private var trips: [Trip]
    @State private var filter: TripStatus = .ongoing
    @State private var showCreate = false

    private let filters: [TripStatus] = [.ongoing, .booked, .completed]

    private var filteredTrips: [Trip] {
        trips.filter { $0.status == filter }
    }

    private func count(for status: TripStatus) -> Int {
        trips.filter { $0.status == status }.count
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Status", selection: $filter) {
                    ForEach(filters) { status in
                        Text("\(status.title) (\(count(for: status)))").tag(status)
                    }
                }
                .pickerStyle(.segmented)
                .padding([.horizontal, .top])
                .padding(.bottom, 8)

                if filteredTrips.isEmpty {
                    ContentUnavailableView {
                        Label("No \(filter.title) Trips", systemImage: "road.lanes")
                    } description: {
                        Text(emptyMessage)
                    } actions: {
                        if filter != .completed {
                            Button("Create Trip") { showCreate = true }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    List(filteredTrips) { trip in
                        NavigationLink(value: trip) {
                            TripRow(trip: trip)
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Trips")
            .navigationDestination(for: Trip.self) { trip in
                TripDetailView(trip: trip)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    RoleSwitcherButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New Trip", systemImage: "plus") { showCreate = true }
                }
            }
            .sheet(isPresented: $showCreate) {
                CreateTripView()
            }
        }
    }

    private var emptyMessage: String {
        switch filter {
        case .ongoing: "Trips appear here once they are started."
        case .booked: "Book a trip to reserve a vehicle and crew."
        case .completed: "Finished trips and their earnings show up here."
        }
    }
}

private struct TripRow: View {
    let trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(trip.tripCode)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                StatusBadge(text: trip.status.title, color: trip.status.color, symbol: trip.status.symbol)
            }

            Text(trip.routeTitle)
                .font(.headline)

            HStack(spacing: 12) {
                Label(trip.assignedVehicle?.registrationNumber ?? "No vehicle", systemImage: trip.requiredVehicleType.symbol)
                Label("\(trip.allCrew.count) crew", systemImage: "person.2")
                Spacer()
                Text(trip.freightRevenue.inr)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Create trip

struct CreateTripView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session

    @Query private var allTrips: [Trip]
    @Query(sort: \Vehicle.registrationNumber) private var vehicles: [Vehicle]
    @Query(sort: \CrewMember.name) private var crew: [CrewMember]
    @Query private var organizations: [Organization]

    @State private var origin = ""
    @State private var destination = ""
    @State private var distanceKm: Double?
    @State private var route: RouteDistance.Result?
    @State private var isRouting = false
    @State private var routeFailed = false
    /// Set when the owner types a distance themselves; auto-fill then stops overwriting it.
    @State private var distanceEditedByHand = false
    @State private var pickingEnd: RouteEnd?
    @State private var vehicleType: VehicleType = .lcv
    @State private var vehicle: Vehicle?
    @State private var selectedDriverIDs: Set<UUID> = []
    @State private var helper: CrewMember?
    @State private var freightRevenue: Double?
    @State private var startDate = Date.now
    @State private var notes = ""
    @State private var showErrors = false

    private var eligibleVehicles: [Vehicle] {
        vehicles.filter {
            $0.status == .readyForTrip && $0.vehicleType == vehicleType && !$0.hasOpenBooking && !$0.hasActiveSafetyHold
        }
    }

    private var drivers: [CrewMember] {
        crew.filter { $0.role == .driver }
    }

    /// The organisation's vehicle types, plus any type already in the fleet.
    private var typeOptions: [VehicleType] {
        VehicleType.options(for: organizations.first?.businessType, including: vehicles.map(\.vehicleType))
    }

    private var eligibleHelpers: [CrewMember] {
        crew.filter { $0.role == .helper && $0.isAvailable }
    }

    private func isSelectable(_ driver: CrewMember) -> Bool {
        driver.isAvailable && driver.isEligibleForAssignment
    }

    private func unavailableReason(_ driver: CrewMember) -> String? {
        if !driver.isEligibleForAssignment { return "Licence expired" }
        if !driver.isAvailable { return "Assigned to another trip" }
        return nil
    }

    enum RouteEnd: Identifiable {
        case origin, destination
        var id: Int { self == .origin ? 0 : 1 }
    }

    private func placeField(_ title: String, text: Binding<String>, end: RouteEnd) -> some View {
        HStack {
            TextField(title, text: text)
                .textInputAutocapitalization(.words)
            Button {
                pickingEnd = end
            } label: {
                Image(systemName: "building.2.crop.circle")
                    .font(.title3)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Pick \(title.lowercased()) city from list")
        }
    }

    private func updateDistance() async {
        let from = origin.trimmed
        let to = destination.trimmed
        guard from.count >= 2, to.count >= 2, from.caseInsensitiveCompare(to) != .orderedSame else {
            route = nil
            routeFailed = false
            return
        }
        try? await Task.sleep(for: .milliseconds(800))
        guard !Task.isCancelled else { return }

        isRouting = true
        defer { isRouting = false }
        let result = await RouteDistance.calculate(from: from, to: to)
        guard !Task.isCancelled else { return }
        route = result
        routeFailed = result == nil
        if let result, !distanceEditedByHand {
            distanceKm = result.kilometres.rounded()
        }
    }

    private var errors: [String] {
        var list: [String] = []
        if origin.trimmed.isEmpty { list.append("Enter an origin.") }
        if destination.trimmed.isEmpty { list.append("Enter a destination.") }
        if !origin.trimmed.isEmpty,
           origin.trimmed.caseInsensitiveCompare(destination.trimmed) == .orderedSame {
            list.append("Origin and destination must be different.")
        }
        if (distanceKm ?? 0) <= 0 { list.append("Enter a distance greater than 0 km.") }
        if vehicle == nil { list.append("Select a vehicle that is ready for a trip.") }
        if selectedDriverIDs.isEmpty { list.append("Assign at least one driver.") }
        if (freightRevenue ?? 0) <= 0 { list.append("Enter the freight revenue.") }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    placeField("Origin", text: $origin, end: .origin)
                    placeField("Destination", text: $destination, end: .destination)
                    HStack {
                        TextField("Distance (km)", value: Binding(
                            get: { distanceKm },
                            set: { newValue in
                                distanceKm = newValue
                                distanceEditedByHand = newValue != nil && newValue != route?.kilometres.rounded()
                            }
                        ), format: .number)
                        .keyboardType(.decimalPad)
                        if isRouting {
                            ProgressView()
                        } else if distanceEditedByHand, route != nil {
                            Button("Use map distance") {
                                distanceEditedByHand = false
                                distanceKm = route?.kilometres.rounded()
                            }
                            .font(Theme.Font.caption)
                            .buttonStyle(.borderless)
                        }
                    }
                    DatePicker("Start", selection: $startDate)
                } header: {
                    Text("Route")
                } footer: {
                    if let route, !distanceEditedByHand {
                        Label(route.summary, systemImage: route.method == .road ? "map" : "ruler")
                            .foregroundStyle(route.method == .road ? Color.secondary : Theme.caution)
                    } else if routeFailed {
                        Label("Couldn't find one of these places. Check the spelling or pick a city, or type the distance.", systemImage: "mappin.slash")
                            .foregroundStyle(Theme.caution)
                    }
                }

                Section {
                    Picker("Required Type", selection: $vehicleType) {
                        ForEach(typeOptions) { type in
                            Label(type.rawValue, systemImage: type.symbol).tag(type)
                        }
                    }

                    if eligibleVehicles.isEmpty {
                        Label("No \(vehicleType.rawValue) vehicles are ready right now.", systemImage: "exclamationmark.circle")
                            .font(.footnote)
                            .foregroundStyle(Theme.caution)
                    } else {
                        Picker("Vehicle", selection: $vehicle) {
                            Text("Select").tag(Vehicle?.none)
                            ForEach(eligibleVehicles) { candidate in
                                Text("\(candidate.registrationNumber) · \(candidate.makeModel)")
                                    .tag(Optional(candidate))
                            }
                        }
                    }
                } header: {
                    Text("Vehicle")
                } footer: {
                    Text("Only vehicles that are ready, have no pending booking and no safety hold are listed.")
                }

                Section {
                    ForEach(drivers) { driver in
                        driverRow(driver)
                    }
                } header: {
                    Text("Drivers (1 or more)")
                } footer: {
                    Text("\(selectedDriverIDs.count) selected")
                }

                Section("Helper (optional)") {
                    Picker("Helper", selection: $helper) {
                        Text("None").tag(CrewMember?.none)
                        ForEach(eligibleHelpers) { member in
                            Text(member.name).tag(Optional(member))
                        }
                    }
                }

                Section("Commercials") {
                    TextField("Freight revenue (₹)", value: $freightRevenue, format: .number)
                        .keyboardType(.decimalPad)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...5)
                }

                if showErrors {
                    ValidationSection(errors: errors)
                }
            }
            .navigationTitle("New Trip")
            .navigationBarTitleDisplayMode(.inline)
            .guestPrompt()
            // Recalculate a moment after the owner stops typing.
            .task(id: origin.trimmed.lowercased() + "→" + destination.trimmed.lowercased()) {
                await updateDistance()
            }
            .sheet(item: $pickingEnd) { end in
                CityQuickPickSheet(title: end == .origin ? "Origin" : "Destination") { value in
                    if end == .origin { origin = value } else { destination = value }
                }
            }
            .onChange(of: vehicleType) { _, _ in
                vehicle = nil
            }
            .onAppear {
                if !typeOptions.contains(vehicleType), let first = typeOptions.first {
                    vehicleType = first
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Book Trip") { session.guarded(save) }
                }
            }
        }
    }

    private func driverRow(_ driver: CrewMember) -> some View {
        let selected = selectedDriverIDs.contains(driver.id)
        return Button {
            if selected {
                selectedDriverIDs.remove(driver.id)
            } else {
                selectedDriverIDs.insert(driver.id)
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(driver.name)
                    Text(unavailableReason(driver)
                         ?? "\(driver.experienceYears) yrs experience · \(driver.licenseClass?.rawValue ?? "—")")
                        .font(.caption)
                        .foregroundStyle(unavailableReason(driver) == nil ? Color.secondary : (driver.isEligibleForAssignment ? Theme.caution : Theme.alert))
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.accent : Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isSelectable(driver))
        .opacity(isSelectable(driver) ? 1 : 0.5)
    }

    private func save() {
        guard errors.isEmpty,
              let vehicle,
              let distanceKm,
              let freightRevenue else {
            showErrors = true
            return
        }

        let nextNumber = (allTrips.compactMap { Int($0.tripCode.dropFirst(3)) }.max() ?? 1000) + 1
        let trip = Trip(
            tripCode: "FP-\(nextNumber)",
            origin: origin.trimmed,
            destination: destination.trimmed,
            distanceKm: distanceKm,
            requiredVehicleType: vehicleType,
            startDate: startDate,
            freightRevenue: freightRevenue,
            status: .booked,
            notes: notes.trimmed
        )
        context.insert(trip)
        trip.assignedVehicle = vehicle
        trip.assignedDrivers = drivers.filter { selectedDriverIDs.contains($0.id) }
        trip.assignedHelper = helper
        trip.transition(to: .booked)
        dismiss()
    }
}

// MARK: - Trip detail

struct TripDetailView: View {
    @Bindable var trip: Trip
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session

    @State private var showExpenseForm = false
    @State private var showLog = false
    @State private var confirmStart = false
    @State private var confirmComplete = false
    @State private var confirmCancel = false

    private var startBlockReason: String? {
        guard trip.status == .booked else { return nil }
        guard let vehicle = trip.assignedVehicle else { return "This trip has no vehicle assigned." }
        switch vehicle.status {
        case .underMaintenance: return "\(vehicle.registrationNumber) is under maintenance."
        case .inactive: return "\(vehicle.registrationNumber) is inactive."
        case .onTrip: return "\(vehicle.registrationNumber) is already on another trip."
        case .readyForTrip: break
        }
        if vehicle.hasActiveSafetyHold {
            return "DO NOT DISPATCH: \(vehicle.registrationNumber) has a safety hold. Clear it from the vehicle's page after inspection."
        }
        if trip.assignedDrivers.isEmpty { return "Assign at least one driver before starting." }
        return nil
    }

    var body: some View {
        List {
            summarySection
            actionSection
            vehicleSection
            crewSection
            expensesSection
            financialSection
        }
        .navigationTitle(trip.tripCode)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ViewLogButton { showLog = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .accessibilityLabel("Trip actions")
                }
            }
        }
        .sheet(isPresented: $showLog) {
            ActivityLogView(scope: .trip(trip))
        }
        .guestPrompt()
        .sheet(isPresented: $showExpenseForm) {
            ExpenseFormView(trip: trip, loggedBy: "Fleet Manager", autoApprove: true)
        }
        .confirmationDialog("Start this trip?", isPresented: $confirmStart, titleVisibility: .visible) {
            Button("Start Trip") { session.guarded { trip.transition(to: .ongoing) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The vehicle will be marked On Trip and the crew unavailable.")
        }
        .confirmationDialog("Complete this trip?", isPresented: $confirmComplete, titleVisibility: .visible) {
            Button("Complete Trip") { session.guarded { trip.transition(to: .completed) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The vehicle returns to Ready for Trip, its odometer advances by \(Int(trip.distanceKm)) km and the crew are released.")
        }
        .confirmationDialog("Cancel this booking?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Cancel Booking", role: .destructive) {
                session.guarded {
                    trip.releaseCrew()
                    context.delete(trip)
                    dismiss()
                }
            }
            Button("Keep Booking", role: .cancel) {}
        } message: {
            Text("The trip is deleted and the crew are released.")
        }
    }

    // MARK: Sections

    private var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    StatusBadge(text: trip.status.title, color: trip.status.color, symbol: trip.status.symbol)
                    Spacer()
                    Text(trip.requiredVehicleType.rawValue)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(trip.routeTitle)
                    .font(.title3.weight(.semibold))
                HStack(spacing: 16) {
                    Label("\(Int(trip.distanceKm)) km", systemImage: "arrow.left.and.right")
                    Label(trip.startDate.shortDate, systemImage: "calendar")
                    if let end = trip.endDate {
                        Label(end.shortDate, systemImage: "flag.checkered")
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)

                if !trip.notes.isEmpty {
                    Text(trip.notes)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var actionSection: some View {
        switch trip.status {
        case .booked:
            Section {
                Button {
                    confirmStart = true
                } label: {
                    Label("Start Trip", systemImage: "play.fill")
                }
                .disabled(startBlockReason != nil)

                Button(role: .destructive) {
                    confirmCancel = true
                } label: {
                    Label("Cancel Booking", systemImage: "xmark.circle")
                }
            } footer: {
                if let reason = startBlockReason {
                    Text(reason).foregroundStyle(reason.hasPrefix("DO NOT DISPATCH") ? Theme.alert : Theme.caution)
                }
            }
        case .ongoing:
            Section {
                Button {
                    confirmComplete = true
                } label: {
                    Label("Complete Trip", systemImage: "flag.checkered")
                }
            } footer: {
                if trip.pendingExpenseTotal > 0 {
                    Text("There are bills still awaiting approval. You can approve them after completing the trip.")
                }
            }
        case .completed:
            EmptyView()
        }
    }

    private var vehicleSection: some View {
        Section("Vehicle") {
            if let vehicle = trip.assignedVehicle {
                HStack {
                    Image(systemName: vehicle.vehicleType.symbol)
                        .foregroundStyle(.tint)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vehicle.registrationNumber).font(.headline)
                        Text("\(vehicle.makeModel) · \(vehicle.capacityDescription)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusBadge(text: vehicle.status.title, color: vehicle.status.color)
                }
            } else {
                Text("No vehicle assigned").foregroundStyle(.secondary)
            }
        }
    }

    private var crewSection: some View {
        Section("Crew") {
            ForEach(trip.assignedDrivers) { driver in
                crewRow(driver, label: "Driver")
            }
            if let helper = trip.assignedHelper {
                crewRow(helper, label: "Helper")
            } else {
                Label("No helper assigned", systemImage: "person.slash")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func crewRow(_ member: CrewMember, label: String) -> some View {
        HStack {
            Image(systemName: member.role.symbol)
                .foregroundStyle(.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.name)
                Text("\(label) · \(member.phone) · \(member.dailyAllowanceRate.inr)/day")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var expensesSection: some View {
        Section {
            if trip.expenses.isEmpty {
                Text("No expenses logged yet")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(trip.sortedExpenses) { expense in
                    ExpenseRow(expense: expense, canApprove: true)
                }
                .onDelete { offsets in
                    let items = trip.sortedExpenses
                    session.guarded { offsets.forEach { context.delete(items[$0]) } }
                }
            }

            Button {
                showExpenseForm = true
            } label: {
                Label("Add Expense", systemImage: "plus.circle.fill")
            }
        } header: {
            Text("Trip Expenses")
        } footer: {
            if trip.pendingExpenseTotal > 0 {
                Text("\(trip.pendingExpenseTotal.inr) pending approval. Only approved bills count toward profit and loss.")
            }
        }
    }

    private var financialSection: some View {
        Section("Trip Financials") {
            LabeledContent("Freight Revenue", value: trip.freightRevenue.inr)
            LabeledContent("Approved Expenses", value: trip.approvedExpenseTotal.inr)
            LabeledContent("Net Margin") {
                Text(trip.netMargin.inr)
                    .fontWeight(.semibold)
                    .foregroundStyle(trip.netMargin >= 0 ? Theme.good : Theme.caution)
            }
        }
    }
}

// MARK: - Expense row (shared with Driver mode)

struct ExpenseRow: View {
    @Bindable var expense: Expense
    var canApprove: Bool
    @Environment(AppSession.self) private var session
    @State private var confirmApprove = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: expense.category.symbol)
                .foregroundStyle(.tint)
                .frame(width: 28)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(expense.category.title)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(expense.amount.inr)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }

                if !expense.notes.isEmpty {
                    Text(expense.notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 4) {
                    Text(expense.date.shortDate)
                    if let name = expense.loggedByDriverName {
                        Text("· \(name)")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)

                if canApprove {
                    // A checkbox that locks once ticked: approval is final, so spend reports can't change later.
                    Button {
                        guard !expense.isApproved else { return }
                        session.guarded { confirmApprove = true }
                    } label: {
                        Label(expense.isApproved ? "Approved" : "Approve bill",
                              systemImage: expense.isApproved ? "checkmark.square.fill" : "square")
                            .font(Theme.Font.caption.weight(.medium))
                            .foregroundStyle(expense.isApproved ? Theme.good : Theme.caution)
                    }
                    .buttonStyle(.borderless)
                    .disabled(expense.isApproved)
                    .accessibilityHint(expense.isApproved ? "Approved bills can't be unapproved" : "Approves this bill. This can't be undone.")
                    .confirmationDialog("Approve this \(expense.amount.inr) bill?", isPresented: $confirmApprove, titleVisibility: .visible) {
                        Button("Approve") { expense.isApproved = true }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Once approved it counts as trip spend and can't be unchecked.")
                    }
                } else {
                    StatusBadge(
                        text: expense.isApproved ? "Approved" : "Pending Approval",
                        color: expense.isApproved ? Theme.good : Theme.caution,
                        symbol: expense.isApproved ? "checkmark.seal.fill" : "clock.fill"
                    )
                    .padding(.top, 2)
                }
            }

            if let data = expense.receiptImageData {
                ReceiptThumbnail(data: data)
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    TripsView()
        .modelContainer(SampleData.previewContainer)
        .environment(AppSession())
        .environment(ServicePingCenter())
        .environment(CloudSync())
}
