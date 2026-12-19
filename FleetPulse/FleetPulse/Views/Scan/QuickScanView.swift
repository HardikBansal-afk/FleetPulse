import SwiftUI
import SwiftData

/// Scan anything — a fuel receipt, a workshop invoice or a vehicle paper — and FleetPulse works out
/// what it is and which vehicle it belongs to (from the registration number on it), then opens the
/// right form already filled in.
struct QuickScanView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Vehicle.registrationNumber) private var vehicles: [Vehicle]
    @Query private var organizations: [Organization]

    @State private var capture: ScanCapture?
    @State private var kind: ScanKind = .unknown
    @State private var detectedRegistration: String?
    @State private var vehicle: Vehicle?
    @State private var isPreparing = false
    @State private var destination: Destination?

    enum Destination: Identifiable {
        case fuel(Vehicle, FuelScan, PickedFile, ScanMethod)
        case service(Vehicle, ServiceScan, PickedFile, ScanMethod)
        case document(Vehicle, DocumentScan, PickedFile, ScanMethod)

        var id: String {
            switch self {
            case .fuel: "fuel"
            case .service: "service"
            case .document: "document"
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ScanButton(title: capture == nil ? "Scan a Receipt, Invoice or Paper" : "Scan Again",
                               subtitle: "Works with fuel receipts, service invoices, insurance, PUC, permits and RCs.") { result in
                        capture = result
                        let classified = await ScanInterpreter.classify(result.text)
                        kind = classified.kind
                        detectedRegistration = classified.registration
                        vehicle = match(classified.registration)
                    }
                }

                if capture != nil {
                    Section("What is it?") {
                        Picker("Type", selection: $kind) {
                            ForEach(ScanKind.allCases.filter { $0 != .unknown }, id: \.self) { option in
                                Label(option.title, systemImage: option.symbol).tag(option)
                            }
                            if kind == .unknown {
                                Text("Not sure — choose one").tag(ScanKind.unknown)
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }

                    Section {
                        Picker("Vehicle", selection: $vehicle) {
                            Text("Choose a vehicle").tag(Vehicle?.none)
                            ForEach(vehicles) { candidate in
                                Text("\(candidate.registrationNumber) · \(candidate.makeModel)").tag(Optional(candidate))
                            }
                        }
                    } header: {
                        Text("Which vehicle?")
                    } footer: {
                        if let detectedRegistration {
                            Text(vehicle != nil && match(detectedRegistration) == vehicle
                                 ? "Matched from \(detectedRegistration) on the scan."
                                 : "Found \(detectedRegistration) on the scan, but it isn't in your fleet.")
                        } else {
                            Text("No registration number was found on the scan.")
                        }
                    }

                    Section {
                        Button {
                            Task { await continueToForm() }
                        } label: {
                            HStack {
                                Text("Continue to Form")
                                    .font(Theme.Font.section)
                                Spacer()
                                if isPreparing { ProgressView() }
                            }
                        }
                        .disabled(vehicle == nil || kind == .unknown || isPreparing)
                    }
                }
            }
            .navigationTitle("Quick Scan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .sheet(item: $destination, onDismiss: { dismiss() }) { destination in
                switch destination {
                case let .fuel(vehicle, scan, file, method):
                    FuelFormView(vehicle: vehicle, enteredBy: ownerName, isDriver: false, trip: nil,
                                 prefill: (scan, file, method))
                case let .service(vehicle, scan, file, method):
                    MaintenanceLogFormView(vehicle: vehicle, prefill: (scan, file, method))
                case let .document(vehicle, scan, file, method):
                    VehicleDocumentEditor(vehicle: vehicle, prefill: (scan, file, method))
                }
            }
        }
    }

    private var ownerName: String { organizations.first?.ownerName ?? "Fleet Manager" }

    private func match(_ registration: String?) -> Vehicle? {
        guard let registration else { return nil }
        let target = Patterns.normalizeRegistration(registration)
        return vehicles.first { Patterns.normalizeRegistration($0.registrationNumber) == target }
    }

    private func continueToForm() async {
        guard let capture, let vehicle else { return }
        isPreparing = true
        defer { isPreparing = false }
        switch kind {
        case .fuelReceipt:
            let (scan, method) = await ScanInterpreter.fuel(from: capture.text)
            destination = .fuel(vehicle, scan, capture.file, method)
        case .serviceInvoice:
            let (scan, method) = await ScanInterpreter.service(from: capture.text)
            destination = .service(vehicle, scan, capture.file, method)
        case .vehicleDocument:
            let (scan, method) = await ScanInterpreter.document(from: capture.text)
            destination = .document(vehicle, scan, capture.file, method)
        case .unknown:
            break
        }
    }
}
