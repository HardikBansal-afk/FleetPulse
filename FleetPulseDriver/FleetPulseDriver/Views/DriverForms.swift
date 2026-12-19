import SwiftUI

// Same values the owner app and the server use.

enum BillCategory: String, CaseIterable, Identifiable {
    case fuel, toll, driverAllowance, loadingUnloading, enRouteRepair, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .fuel: "Fuel"
        case .toll: "Toll"
        case .driverAllowance: "Driver Allowance"
        case .loadingUnloading: "Loading / Unloading"
        case .enRouteRepair: "En-route Repair"
        case .other: "Other"
        }
    }
}

enum InspectionPart: String, CaseIterable, Identifiable {
    case brakes, steering, tyres, fluidLeakage, lights, mirrors, horn
    var id: String { rawValue }
    var title: String {
        switch self {
        case .brakes: "Brakes"
        case .steering: "Steering"
        case .tyres: "Tyres"
        case .fluidLeakage: "Fluid Leakage"
        case .lights: "Lights"
        case .mirrors: "Mirrors"
        case .horn: "Horn"
        }
    }
    var isSafetyCritical: Bool { self == .brakes || self == .steering || self == .tyres }
}

enum InspectionAnswer: String, CaseIterable, Identifiable {
    case notChecked, passed, minor, moderate, serious
    var id: String { rawValue }
    var title: String {
        switch self {
        case .notChecked: "Not checked"
        case .passed: "OK"
        case .minor: "Minor"
        case .moderate: "Moderate"
        case .serious: "Serious"
        }
    }
}

enum ProblemArea: String, CaseIterable, Identifiable {
    case brakes, steering, tyres, engine, transmission, electrical, suspension, fluidLeak, lights, body, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .brakes: "Brakes"
        case .steering: "Steering"
        case .tyres: "Tyres"
        case .engine: "Engine"
        case .transmission: "Gearbox / Clutch"
        case .electrical: "Electrical"
        case .suspension: "Suspension"
        case .fluidLeak: "Fluid Leak"
        case .lights: "Lights"
        case .body: "Body / Fittings"
        case .other: "Other"
        }
    }
}

/// Opens the right form for a `DriverForm`.
struct DriverFormSheet: View {
    let form: DriverForm

    var body: some View {
        NavigationStack {
            switch form {
            case .fuel: FuelForm()
            case .bill: BillForm()
            case .inspection: InspectionForm()
            case .problem: ProblemForm()
            case .odometer: OdometerForm()
            }
        }
    }
}

/// Shared Send/Cancel toolbar and error handling.
private struct SendToolbar: ViewModifier {
    let title: String
    let canSend: Bool
    let isSending: Bool
    let send: () -> Void
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSending { ProgressView() } else { Button("Send", action: send).disabled(!canSend) }
                }
            }
            .interactiveDismissDisabled(isSending)
    }
}

private extension View {
    func sendToolbar(_ title: String, canSend: Bool, isSending: Bool, send: @escaping () -> Void) -> some View {
        modifier(SendToolbar(title: title, canSend: canSend, isSending: isSending, send: send))
    }
}

/// Runs a send, shows any error, and closes the form when it worked.
@MainActor
private func sendForm(_ isSending: Binding<Bool>, _ errorText: Binding<String?>, dismiss: DismissAction,
                      _ action: @escaping () async throws -> Void) {
    isSending.wrappedValue = true
    errorText.wrappedValue = nil
    Task {
        do {
            try await action()
            dismiss()
        } catch {
            errorText.wrappedValue = error.localizedDescription
        }
        isSending.wrappedValue = false
    }
}

private struct VehiclePicker: View {
    @Binding var selection: VehicleInfo?
    let vehicles: [VehicleInfo]

    var body: some View {
        Picker("Vehicle", selection: $selection) {
            Text("Choose…").tag(VehicleInfo?.none)
            ForEach(vehicles) { vehicle in
                Text("\(vehicle.registration)\(vehicle.onHold ? " ⛔︎" : "")").tag(Optional(vehicle))
            }
        }
    }
}

// MARK: - Fuel

struct FuelForm: View {
    @Environment(DriverStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var vehicle: VehicleInfo?
    @State private var odometer: Double?
    @State private var quantity: Double?
    @State private var amount: Double?
    @State private var fullTank = true
    @State private var photo: Data?
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                VehiclePicker(selection: $vehicle, vehicles: store.vehicles)
                TextField("Odometer (km)", value: $odometer, format: .number).keyboardType(.numberPad)
                TextField("Quantity (\(vehicle?.fuelUnit ?? "L"))", value: $quantity, format: .number).keyboardType(.decimalPad)
                TextField("Amount (₹)", value: $amount, format: .number).keyboardType(.decimalPad)
                Toggle("Filled the tank full", isOn: $fullTank)
            } footer: {
                if let vehicle { Text("Last reading for \(vehicle.registration): \(vehicle.odometerKm.km)") }
            }
            PhotoField(photo: $photo)
            FormError(text: error)
        }
        .sendToolbar("Log Fuel", canSend: vehicle != nil && odometer != nil && (quantity ?? 0) > 0 && amount != nil,
                     isSending: isSending) {
            guard let vehicle, let odometer, let quantity, let amount else { return }
            let trip = store.openTrips.first { $0.vehicleId == vehicle.id }
            sendForm($isSending, $error, dismiss: dismiss) {
                try await store.logFuel(vehicle: vehicle, trip: trip, odometer: odometer, quantity: quantity,
                                        amount: amount, fullTank: fullTank, photo: photo)
            }
        }
        .onAppear { vehicle = vehicle ?? store.vehicle(store.currentTrip?.vehicleId) ?? store.vehicles.first }
    }
}

// MARK: - Bill

struct BillForm: View {
    @Environment(DriverStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var trip: TripInfo?
    @State private var category = BillCategory.toll
    @State private var amount: Double?
    @State private var notes = ""
    @State private var photo: Data?
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Picker("Trip", selection: $trip) {
                    Text("Choose…").tag(TripInfo?.none)
                    ForEach(store.home?.trips ?? []) { trip in
                        Text("\(trip.tripCode) · \(trip.destination)").tag(Optional(trip))
                    }
                }
                Picker("Category", selection: $category) {
                    ForEach(BillCategory.allCases) { Text($0.title).tag($0) }
                }
                TextField("Amount (₹)", value: $amount, format: .number).keyboardType(.decimalPad)
                TextField(category == .other ? "What was it for? (required)" : "Note (optional)", text: $notes, axis: .vertical)
                    .lineLimit(2...4)
            } footer: {
                Text("Your owner approves each bill. For fuel with litres and odometer, use Log Fuel instead.")
            }
            PhotoField(photo: $photo, title: "Bill photo")
            FormError(text: error)
        }
        .sendToolbar("Upload Bill",
                     canSend: trip != nil && (amount ?? 0) > 0 && (category != .other || !notes.trimmed.isEmpty),
                     isSending: isSending) {
            guard let trip, let amount else { return }
            sendForm($isSending, $error, dismiss: dismiss) {
                try await store.logExpense(trip: trip, category: category.rawValue, amount: amount,
                                           notes: notes.trimmed, photo: photo)
            }
        }
        .onAppear { trip = trip ?? store.currentTrip ?? store.home?.trips.first }
    }
}

// MARK: - Inspection

struct InspectionForm: View {
    @Environment(DriverStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var vehicle: VehicleInfo?
    @State private var odometer: Double?
    @State private var answers: [InspectionPart: InspectionAnswer] = [:]
    @State private var notes: [InspectionPart: String] = [:]
    @State private var isSending = false
    @State private var error: String?

    private var checked: [InspectionPart] {
        InspectionPart.allCases.filter { (answers[$0] ?? .notChecked) != .notChecked }
    }

    private var stopsVehicle: Bool {
        InspectionPart.allCases.contains { $0.isSafetyCritical && answers[$0] == .serious }
    }

    var body: some View {
        Form {
            Section {
                VehiclePicker(selection: $vehicle, vehicles: store.vehicles)
                TextField("Odometer (optional)", value: $odometer, format: .number).keyboardType(.numberPad)
            }
            Section {
                ForEach(InspectionPart.allCases) { part in
                    VStack(alignment: .leading, spacing: 8) {
                        Picker(part.title, selection: binding(for: part)) {
                            ForEach(InspectionAnswer.allCases) { Text($0.title).tag($0) }
                        }
                        if let answer = answers[part], answer != .notChecked, answer != .passed {
                            TextField("What did you see?", text: noteBinding(for: part))
                                .font(.footnote)
                        }
                    }
                }
                Button("Mark All OK", systemImage: "checkmark.circle") {
                    for part in InspectionPart.allCases where (answers[part] ?? .notChecked) == .notChecked {
                        answers[part] = .passed
                    }
                }
            } header: {
                Text("Walk around the vehicle")
            } footer: {
                Text("Only mark what you actually checked. A serious problem with brakes, steering or tyres stops the vehicle until it is repaired.")
            }
            if stopsVehicle, let vehicle {
                Section { HoldBanner(vehicle: vehicle) }
            }
            FormError(text: error)
        }
        .sendToolbar("Daily Inspection", canSend: vehicle != nil && !checked.isEmpty, isSending: isSending) {
            guard let vehicle else { return }
            let items = checked.map { part in
                ["component": part.rawValue, "result": (answers[part] ?? .passed).rawValue, "note": notes[part]?.trimmed ?? ""]
            }
            sendForm($isSending, $error, dismiss: dismiss) {
                try await store.submitInspection(vehicle: vehicle, odometer: odometer, items: items)
            }
        }
        .onAppear { vehicle = vehicle ?? store.vehicle(store.currentTrip?.vehicleId) ?? store.vehicles.first }
    }

    private func binding(for part: InspectionPart) -> Binding<InspectionAnswer> {
        Binding(get: { answers[part] ?? .notChecked }, set: { answers[part] = $0 })
    }

    private func noteBinding(for part: InspectionPart) -> Binding<String> {
        Binding(get: { notes[part] ?? "" }, set: { notes[part] = $0 })
    }
}

// MARK: - Problem

struct ProblemForm: View {
    @Environment(DriverStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var vehicle: VehicleInfo?
    @State private var area = ProblemArea.engine
    @State private var severity = "moderate"
    @State private var details = ""
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                VehiclePicker(selection: $vehicle, vehicles: store.vehicles)
                Picker("Problem with", selection: $area) {
                    ForEach(ProblemArea.allCases) { Text($0.title).tag($0) }
                }
                Picker("How serious", selection: $severity) {
                    Text("Minor").tag("minor")
                    Text("Moderate").tag("moderate")
                    Text("Critical").tag("critical")
                }
                .pickerStyle(.segmented)
                TextField("What's wrong?", text: $details, axis: .vertical)
                    .lineLimit(3...6)
            } footer: {
                Text(severity == "critical"
                     ? "Critical means unsafe to drive. The vehicle is stopped until your owner clears it."
                     : "Your owner sees this straight away on their app.")
            }
            FormError(text: error)
        }
        .sendToolbar("Report a Problem", canSend: vehicle != nil && !details.trimmed.isEmpty, isSending: isSending) {
            guard let vehicle else { return }
            sendForm($isSending, $error, dismiss: dismiss) {
                try await store.reportFault(vehicle: vehicle, category: area.rawValue, severity: severity,
                                            description: details.trimmed)
            }
        }
        .onAppear { vehicle = vehicle ?? store.vehicle(store.currentTrip?.vehicleId) ?? store.vehicles.first }
    }
}

// MARK: - Odometer

struct OdometerForm: View {
    @Environment(DriverStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var vehicle: VehicleInfo?
    @State private var odometer: Double?
    @State private var isSending = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                VehiclePicker(selection: $vehicle, vehicles: store.vehicles)
                TextField("Odometer (km)", value: $odometer, format: .number)
                    .keyboardType(.numberPad)
                    .font(.title2.monospacedDigit())
            } footer: {
                if let vehicle { Text("Last reading: \(vehicle.odometerKm.km)") }
            }
            FormError(text: error)
        }
        .sendToolbar("Update Odometer", canSend: vehicle != nil && odometer != nil, isSending: isSending) {
            guard let vehicle, let odometer else { return }
            sendForm($isSending, $error, dismiss: dismiss) {
                try await store.updateOdometer(vehicle: vehicle, odometer: odometer)
            }
        }
        .onAppear { vehicle = vehicle ?? store.vehicle(store.currentTrip?.vehicleId) ?? store.vehicles.first }
    }
}
