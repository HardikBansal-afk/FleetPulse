import SwiftUI
import SwiftData
import PhotosUI
import UIKit

// MARK: - Log expense / upload bill

/// Used by the owner on a trip. Drivers now send bills from the FleetPulse Driver app or website.
struct ExpenseFormView: View {
    let trip: Trip
    let loggedBy: String
    var autoApprove = false

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSession.self) private var session

    @State private var category: ExpenseCategory = .fuel
    @State private var amount: Double?
    @State private var notes = ""
    @State private var pickerItem: PhotosPickerItem?
    @State private var receiptData: Data?
    @State private var isProcessing = false
    @State private var photoFailed = false
    @State private var showErrors = false

    private var errors: [String] {
        var list: [String] = []
        if (amount ?? 0) <= 0 { list.append("Enter an amount greater than 0.") }
        if category == .other && notes.trimmed.isEmpty { list.append("Add a note describing this expense.") }
        if isProcessing { list.append("Wait for the photo to finish processing.") }
        return list
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Category", selection: $category) {
                        ForEach(ExpenseCategory.allCases) { option in
                            Label(option.title, systemImage: option.symbol).tag(option)
                        }
                    }
                    TextField("Amount (₹)", value: $amount, format: .number)
                        .keyboardType(.decimalPad)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                } header: {
                    Text("\(trip.tripCode) · \(trip.routeTitle)")
                        .textCase(nil)
                }

                Section {
                    if let data = receiptData, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("Receipt preview")

                        Text("Compressed to \(ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(receiptData == nil ? "Attach Receipt Photo" : "Replace Photo", systemImage: "camera.fill")
                    }

                    if receiptData != nil {
                        Button("Remove Photo", systemImage: "trash", role: .destructive) {
                            receiptData = nil
                            pickerItem = nil
                        }
                    }

                    if isProcessing {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Processing photo…").foregroundStyle(.secondary)
                        }
                    }

                    if photoFailed {
                        Label("Couldn't read that photo. Try another one.", systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(Theme.caution)
                    }
                } header: {
                    Text("Receipt")
                } footer: {
                    Text("Photos are resized and compressed before saving.")
                }

                if showErrors {
                    ValidationSection(errors: errors)
                }
            }
            .navigationTitle("Log Expense")
            .navigationBarTitleDisplayMode(.inline)
            .guestPrompt()
            .onChange(of: pickerItem) { _, newItem in
                guard let newItem else { return }
                Task { await loadReceipt(from: newItem) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(autoApprove ? "Save" : "Submit") { session.guarded(save) }
                }
            }
        }
    }

    @MainActor
    private func loadReceipt(from item: PhotosPickerItem) async {
        isProcessing = true
        photoFailed = false
        defer { isProcessing = false }

        guard let raw = try? await item.loadTransferable(type: Data.self) else {
            photoFailed = true
            return
        }
        let compressed = await Task.detached(priority: .userInitiated) {
            ImageCompressor.compressedJPEG(from: raw)
        }.value

        if let compressed {
            receiptData = compressed
        } else {
            photoFailed = true
        }
    }

    private func save() {
        guard errors.isEmpty, let amount else {
            showErrors = true
            return
        }

        let expense = Expense(
            date: .now,
            category: category,
            amount: amount,
            notes: notes.trimmed,
            receiptImageData: receiptData,
            isApproved: autoApprove,
            loggedByDriverName: loggedBy
        )
        context.insert(expense)
        expense.trip = trip
        expense.vehicle = trip.assignedVehicle
        dismiss()
    }
}
