import SwiftUI

/// What the driver could send: one sheet per form.
enum DriverForm: String, Identifiable {
    case fuel, bill, inspection, problem, odometer
    var id: String { rawValue }

    var title: String {
        switch self {
        case .fuel: "Log Fuel"
        case .bill: "Upload Bill"
        case .inspection: "Daily Inspection"
        case .problem: "Report a Problem"
        case .odometer: "Update Odometer"
        }
    }

    var subtitle: String {
        switch self {
        case .fuel: "Litres or kg, amount and the receipt"
        case .bill: "Toll, loading, repairs, allowance…"
        case .inspection: "Brakes, tyres, lights and more"
        case .problem: "Something wrong with the vehicle"
        case .odometer: "Current km reading"
        }
    }

    var symbol: String {
        switch self {
        case .fuel: "fuelpump.fill"
        case .bill: "doc.text.fill"
        case .inspection: "checklist"
        case .problem: "exclamationmark.bubble.fill"
        case .odometer: "gauge.with.dots.needle.67percent"
        }
    }
}

struct DriverTabView: View {
    @Environment(DriverStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            TripsTab()
                .tabItem { Label("Trips", systemImage: "road.lanes") }
            SendTab()
                .tabItem { Label("Send", systemImage: "plus.circle.fill") }
            HistoryTab()
                .tabItem { Label("History", systemImage: "clock.fill") }
            MeTab()
                .tabItem { Label("Me", systemImage: "person.crop.circle") }
        }
        .overlay(alignment: .top) { toast }
        .animation(.spring(duration: 0.35), value: store.toast)
        .task(id: scenePhase == .active) {
            // Fresh trips every minute while the app is open.
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let text = store.toast {
            Label(text, systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DriverTheme.good)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: text) {
                    try? await Task.sleep(for: .seconds(2.5))
                    if store.toast == text { store.toast = nil }
                }
        }
    }
}

// MARK: - Trips

struct TripsTab: View {
    @Environment(DriverStore.self) private var store
    @State private var odometerAction: TripAction?
    @State private var form: DriverForm?

    var body: some View {
        NavigationStack {
            List {
                if let error = store.loadError, store.home == nil {
                    FormError(text: error)
                }

                if let trip = store.currentTrip {
                    Section {
                        TripCard(trip: trip, vehicle: store.vehicle(trip.vehicleId), odometerAction: $odometerAction)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    } header: {
                        Text(trip.isOngoing ? "On the way" : "Next trip")
                    }

                    Section("Quick Send") {
                        quickRow
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                } else if store.home != nil {
                    ContentUnavailableView(
                        "No Trips Right Now",
                        systemImage: "steeringwheel",
                        description: Text("When your owner books you on a trip, it shows up here.")
                    )
                    .listRowBackground(Color.clear)
                } else {
                    ProgressView("Loading your trips…")
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }

                let upcoming = store.openTrips.filter { $0.id != store.currentTrip?.id }
                if !upcoming.isEmpty {
                    Section("Upcoming") {
                        ForEach(upcoming) { trip in
                            NavigationLink(value: trip) { TripRow(trip: trip) }
                        }
                    }
                }

                if !store.completedTrips.isEmpty {
                    Section("Completed (last 14 days)") {
                        ForEach(store.completedTrips) { trip in
                            NavigationLink(value: trip) { TripRow(trip: trip) }
                        }
                    }
                }
            }
            .navigationTitle(store.home.map { "Hi, \($0.driver.firstName)" } ?? "My Trips")
            .navigationDestination(for: TripInfo.self) { trip in
                ScrollView {
                    TripCard(trip: trip, vehicle: store.vehicle(trip.vehicleId), odometerAction: $odometerAction)
                        .padding()
                }
                .background(DriverTheme.background)
                .navigationTitle(trip.tripCode)
                .navigationBarTitleDisplayMode(.inline)
            }
            .refreshable { await store.refresh() }
            .sheet(item: $odometerAction) { action in
                TripOdometerSheet(action: action)
                    .presentationDetents([.medium])
            }
            .sheet(item: $form) { form in
                DriverFormSheet(form: form)
            }
        }
    }

    private var quickRow: some View {
        HStack(spacing: 10) {
            ForEach([DriverForm.fuel, .bill, .inspection, .problem]) { item in
                Button {
                    form = item
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: item.symbol)
                            .font(.title3)
                            .foregroundStyle(item == .problem ? DriverTheme.caution : DriverTheme.good)
                        Text(item.title.replacingOccurrences(of: "Report a ", with: "").replacingOccurrences(of: "Daily ", with: ""))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(DriverTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct TripAction: Identifiable {
    enum Kind { case start, complete }
    let kind: Kind
    let trip: TripInfo
    let vehicle: VehicleInfo?
    var id: String { "\(trip.id)-\(kind)" }
}

struct TripRow: View {
    let trip: TripInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(trip.route).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text([trip.tripCode, trip.start?.formatted(date: .abbreviated, time: .shortened), trip.vehicleRegistration]
                .compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct TripCard: View {
    let trip: TripInfo
    let vehicle: VehicleInfo?
    @Binding var odometerAction: TripAction?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                StatusPill(text: trip.statusTitle,
                           color: trip.isOngoing ? DriverTheme.good : (trip.isCompleted ? .secondary : DriverTheme.caution),
                           symbol: trip.isOngoing ? "location.fill" : (trip.isCompleted ? "flag.checkered" : "calendar"))
                Spacer()
                Text(trip.tripCode).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 12) {
                place("FROM", trip.origin)
                Image(systemName: "arrow.right").foregroundStyle(DriverTheme.good).padding(.top, 18)
                place("TO", trip.destination)
            }

            HStack(spacing: 16) {
                Label(trip.distanceKm.km, systemImage: "arrow.left.and.right")
                if let start = trip.start {
                    Label(start.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)

            if let vehicle {
                if vehicle.onHold { HoldBanner(vehicle: vehicle) }
                Label("\(vehicle.registration) · \(vehicle.makeModel)", systemImage: "box.truck.fill")
                    .font(.subheadline)
            } else if let registration = trip.vehicleRegistration {
                Label(registration, systemImage: "box.truck.fill").font(.subheadline)
            } else {
                Label("Vehicle not assigned yet", systemImage: "box.truck").font(.subheadline).foregroundStyle(.secondary)
            }

            if !trip.coDrivers.isEmpty || trip.helperName != nil {
                Label((trip.coDrivers.map { "\($0) (co-driver)" } + [trip.helperName.map { "\($0) (helper)" }].compactMap { $0 })
                        .joined(separator: ", "),
                      systemImage: "person.2.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if !trip.notes.trimmed.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Instructions").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(trip.notes).font(.callout)
                }
            }

            if let started = trip.startOdometer {
                Text("Started at \(started.km)" + (trip.endOdometer.map { ", finished at \($0.km)" } ?? ""))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if trip.isBooked {
                Button {
                    odometerAction = TripAction(kind: .start, trip: trip, vehicle: vehicle)
                } label: {
                    Label("Start Trip", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(vehicle?.onHold == true || trip.vehicleId == nil)
            } else if trip.isOngoing {
                Button {
                    odometerAction = TripAction(kind: .complete, trip: trip, vehicle: vehicle)
                } label: {
                    Label("Complete Trip", systemImage: "flag.checkered").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .card()
    }

    private func place(_ label: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(name).font(.title3.weight(.semibold)).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Asks for the odometer when starting or finishing a trip.
struct TripOdometerSheet: View {
    let action: TripAction
    @Environment(DriverStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var odometer: Double?
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Odometer (km)", value: $odometer, format: .number)
                        .keyboardType(.numberPad)
                        .font(.title2.monospacedDigit())
                } header: {
                    Text(action.kind == .start ? "Odometer now, before you leave" : "Odometer now, at the destination")
                } footer: {
                    if let last = action.trip.startOdometer ?? action.vehicle?.odometerKm {
                        Text("Last reading: \(last.km)")
                    }
                }
                FormError(text: error)
            }
            .navigationTitle(action.kind == .start ? "Start Trip" : "Complete Trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending { ProgressView() } else {
                        Button(action.kind == .start ? "Start" : "Complete") { submit() }
                            .disabled(odometer == nil)
                    }
                }
            }
        }
    }

    private func submit() {
        guard let odometer else { return }
        isSending = true
        error = nil
        Task {
            do {
                switch action.kind {
                case .start: try await store.startTrip(action.trip, odometer: odometer)
                case .complete: try await store.completeTrip(action.trip, odometer: odometer)
                }
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            isSending = false
        }
    }
}

// MARK: - Send

struct SendTab: View {
    @Environment(DriverStore.self) private var store
    @State private var form: DriverForm?

    var body: some View {
        NavigationStack {
            List {
                if store.vehicles.isEmpty && store.home != nil {
                    Section {
                        Label("You can send updates once you're on a trip with a vehicle.", systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    ForEach([DriverForm.fuel, .bill, .inspection, .problem, .odometer]) { item in
                        Button {
                            form = item
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: item.symbol)
                                    .font(.title3)
                                    .foregroundStyle(item == .problem ? DriverTheme.caution : DriverTheme.good)
                                    .frame(width: 32)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                    Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .disabled(item == .bill ? store.home?.trips.isEmpty ?? true : store.vehicles.isEmpty)
                    }
                } footer: {
                    Text("Everything you send goes to \(store.home?.driver.company ?? "your fleet owner"). Bills wait for their approval.")
                }
            }
            .navigationTitle("Send")
            .sheet(item: $form) { form in
                DriverFormSheet(form: form)
            }
        }
    }
}

// MARK: - History

struct HistoryTab: View {
    @Environment(DriverStore.self) private var store

    var body: some View {
        NavigationStack {
            List {
                if let history = store.home?.history, !history.isEmpty {
                    Section {
                        ForEach(history) { item in
                            HistoryRow(item: item)
                        }
                    } footer: {
                        Text("“Received” means your owner's app has picked it up.")
                    }
                } else {
                    ContentUnavailableView("Nothing Sent Yet", systemImage: "tray",
                                           description: Text("Fuel, bills and checks you send appear here."))
                        .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("History")
            .refreshable { await store.refresh() }
        }
    }
}

struct HistoryRow: View {
    let item: HistoryItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(item.kind == "fault" ? DriverTheme.caution : DriverTheme.good)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text([detail, item.date?.formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if item.received {
                Label("Received", systemImage: "checkmark.circle.fill")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(DriverTheme.good)
                    .accessibilityLabel("Received by owner")
            } else {
                Label("Sent", systemImage: "clock")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Sent, waiting for owner")
            }
        }
    }

    private var symbol: String {
        switch item.kind {
        case "trip_start": "play.circle.fill"
        case "trip_complete": "flag.checkered"
        case "fuel": "fuelpump.fill"
        case "expense": "doc.text.fill"
        case "inspection": "checklist"
        case "fault": "exclamationmark.bubble.fill"
        default: "gauge.with.dots.needle.67percent"
        }
    }

    private var title: String {
        switch item.kind {
        case "trip_start": "Trip started"
        case "trip_complete": "Trip completed"
        case "fuel": "Fuel"
        case "expense": BillCategory(rawValue: item.payload.category ?? "")?.title ?? "Bill"
        case "inspection": "Inspection"
        case "fault": "Problem reported"
        default: "Odometer"
        }
    }

    private var detail: String? {
        let p = item.payload
        switch item.kind {
        case "fuel":
            return [p.quantity.map { "\($0.formatted()) \(p.unit ?? "")" }, p.amount.map(\.inr)].compactMap { $0 }.joined(separator: " · ")
        case "expense": return p.amount.map(\.inr)
        case "fault": return p.description
        default: return p.odometer.map(\.km)
        }
    }
}

// MARK: - Me

struct MeTab: View {
    @Environment(DriverStore.self) private var store
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            List {
                if let driver = store.home?.driver {
                    Section {
                        LabeledContent("Name", value: driver.name)
                        if !driver.phone.isEmpty { LabeledContent("Phone", value: driver.phone) }
                        if let company = driver.company { LabeledContent("Fleet", value: company) }
                    }
                }
                Section {
                    if let updated = store.lastUpdated {
                        LabeledContent("Updated", value: updated.formatted(.relative(presentation: .named)))
                    }
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await store.refresh() } }
                }
                Section {
                    Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        confirmSignOut = true
                    }
                } footer: {
                    Text("To sign in again you'll need a new QR from your fleet owner.")
                }
            }
            .navigationTitle("Me")
            .confirmationDialog("Sign out of FleetPulse Driver?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { Task { await store.signOut() } }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}
