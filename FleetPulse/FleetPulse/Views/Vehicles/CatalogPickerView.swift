import SwiftUI

/// What the vehicle form receives when the owner picks (or describes) a model.
struct VehicleModelChoice: Equatable {
    var brand: String
    var model: String
    var catalogID: String?
    var vehicleType: VehicleType?
    var fuel: FuelType?
    var specs: VehicleSpecs?

    var displayName: String { [brand, model].filter { !$0.isEmpty }.joined(separator: " ") }

    init(catalog: CatalogModel) {
        brand = catalog.brand
        model = catalog.model
        catalogID = catalog.id
        vehicleType = catalog.vehicleType
        fuel = catalog.fuel
        specs = catalog.specs
    }

    init(brand: String, model: String, vehicleType: VehicleType? = nil, fuel: FuelType? = nil, specs: VehicleSpecs? = nil) {
        self.brand = brand
        self.model = model
        self.catalogID = nil
        self.vehicleType = vehicleType
        self.fuel = fuel
        self.specs = specs
    }
}

/// Brand → model picker over the built-in catalog, filtered to the business's vehicle types.
/// Models that aren't listed can be typed in, and Apple Intelligence can suggest their specs.
struct CatalogPickerView: View {
    var allowedTypes: [VehicleType]
    let onPick: (VehicleModelChoice) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var models: [CatalogModel] {
        VehicleCatalog.models.filter { allowedTypes.contains($0.vehicleType) }
    }

    private var brands: [String] {
        Array(Set(models.map(\.brand))).sorted()
    }

    private var searchResults: [CatalogModel] {
        let query = search.trimmed.lowercased()
        guard !query.isEmpty else { return [] }
        return models.filter { $0.displayName.lowercased().contains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if !search.trimmed.isEmpty {
                    Section("Matches") {
                        ForEach(searchResults) { model in
                            modelRow(model)
                        }
                        NavigationLink {
                            ManualModelView(prefill: search.trimmed, allowedTypes: allowedTypes, onPick: finish)
                        } label: {
                            Label("“\(search.trimmed)” isn't listed — enter it", systemImage: "square.and.pencil")
                        }
                    }
                } else {
                    Section {
                        ForEach(brands, id: \.self) { brand in
                            NavigationLink {
                                BrandModelsView(brand: brand, models: models.filter { $0.brand == brand }, onPick: finish)
                            } label: {
                                HStack {
                                    Text(brand).font(Theme.Font.rowTitle)
                                    Spacer()
                                    Text("\(models.filter { $0.brand == brand }.count)")
                                        .font(Theme.Font.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        Text("Brands")
                    } footer: {
                        Text("Specs come from each maker's published figures. They vary by variant, so check them against the RC.")
                    }

                    Section {
                        NavigationLink {
                            ManualModelView(prefill: "", allowedTypes: allowedTypes, onPick: finish)
                        } label: {
                            Label("Model not listed", systemImage: "square.and.pencil")
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "Brand or model, e.g. Ace, Dzire")
            .navigationTitle("Brand & Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func modelRow(_ model: CatalogModel) -> some View {
        Button { finish(VehicleModelChoice(catalog: model)) } label: {
            CatalogModelRow(model: model)
        }
        .buttonStyle(.plain)
    }

    private func finish(_ choice: VehicleModelChoice) {
        onPick(choice)
        dismiss()
    }
}

private struct BrandModelsView: View {
    let brand: String
    let models: [CatalogModel]
    let onPick: (VehicleModelChoice) -> Void

    var body: some View {
        List(models.sorted { $0.model < $1.model }) { model in
            Button { onPick(VehicleModelChoice(catalog: model)) } label: {
                CatalogModelRow(model: model)
            }
            .buttonStyle(.plain)
        }
        .navigationTitle(brand)
    }
}

struct CatalogModelRow: View {
    let model: CatalogModel

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            VehicleIcon(type: model.vehicleType, fuel: model.fuel, size: 40)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(model.model).font(Theme.Font.rowTitle)
                Text("\(model.vehicleType.rawValue) · \(model.summary)")
                    .font(Theme.Font.caption)
                    .foregroundStyle(.secondary)
                if model.specs.serviceIntervalKm != nil {
                    Label("Maker service schedule included", systemImage: "calendar.badge.checkmark")
                        .font(Theme.Font.caption)
                        .foregroundStyle(Theme.good)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
        .padding(.vertical, Theme.Space.xxs)
    }
}

/// For models that aren't in the catalog: type brand and model, optionally ask Apple Intelligence.
private struct ManualModelView: View {
    let prefill: String
    let allowedTypes: [VehicleType]
    let onPick: (VehicleModelChoice) -> Void

    @State private var brand = ""
    @State private var model = ""
    @State private var suggestion: FleetIntelligence.SpecSuggestion?
    @State private var isAsking = false
    @State private var askFailed = false

    var body: some View {
        Form {
            Section {
                TextField("Brand, e.g. Tata", text: $brand)
                    .textInputAutocapitalization(.words)
                TextField("Model, e.g. Signa 2830.K", text: $model)
                    .textInputAutocapitalization(.words)
            }

            Section {
                Button {
                    Task { await ask() }
                } label: {
                    HStack {
                        Label("Suggest specs with Apple Intelligence",
                              systemImage: SymbolResolver.resolve("apple.intelligence", fallback: "sparkles"))
                        Spacer()
                        if isAsking { ProgressView() }
                    }
                }
                .disabled(!FleetIntelligence.isAvailable || brand.trimmed.isEmpty || model.trimmed.isEmpty || isAsking)
            } footer: {
                if let reason = FleetIntelligence.unavailableReason {
                    Text(reason)
                } else {
                    Text("Runs on this device. Suggestions can be wrong, so they're marked for you to confirm against the RC and owner's manual.")
                }
            }

            if askFailed {
                Section {
                    Label("No confident suggestion. Fill in the details on the vehicle form.", systemImage: "info.circle")
                        .font(Theme.Font.detail)
                        .foregroundStyle(Theme.caution)
                }
            }

            if let suggestion {
                Section("Suggested — please confirm") {
                    if let type = suggestion.vehicleType { LabeledContent("Type", value: type.rawValue) }
                    if let fuel = suggestion.fuel { LabeledContent("Fuel", value: fuel.rawValue) }
                    ForEach(suggestion.specs.rows, id: \.label) { row in
                        LabeledContent(row.label, value: row.value)
                    }
                }
            }

            Section {
                Button("Use This Model") {
                    onPick(VehicleModelChoice(
                        brand: brand.trimmed, model: model.trimmed,
                        vehicleType: suggestion?.vehicleType.flatMap { allowedTypes.contains($0) ? $0 : nil },
                        fuel: suggestion?.fuel,
                        specs: suggestion?.specs
                    ))
                }
                .disabled(brand.trimmed.isEmpty || model.trimmed.isEmpty)
            }
        }
        .navigationTitle("Enter Model")
        .onAppear {
            guard brand.isEmpty, model.isEmpty, !prefill.isEmpty else { return }
            let words = prefill.split(separator: " ")
            brand = words.first.map(String.init) ?? ""
            model = words.dropFirst().joined(separator: " ")
        }
    }

    private func ask() async {
        isAsking = true
        askFailed = false
        defer { isAsking = false }
        suggestion = await FleetIntelligence.suggestSpecs(brand: brand.trimmed, model: model.trimmed)
        askFailed = suggestion == nil
    }
}

/// Specification rows with where they came from.
struct SpecsSection: View {
    let specs: VehicleSpecs

    var body: some View {
        ForEach(specs.rows, id: \.label) { row in
            LabeledContent(row.label, value: row.value)
        }
        if let note = specs.serviceNote {
            Text(note)
                .font(Theme.Font.caption)
                .foregroundStyle(.secondary)
        }
        HStack(spacing: Theme.Space.xs) {
            Image(systemName: specs.origin == .appleIntelligence
                  ? SymbolResolver.resolve("apple.intelligence", fallback: "sparkles")
                  : "checkmark.seal")
            if let url = specs.sourceURL.flatMap(URL.init(string:)), let title = specs.sourceTitle {
                Link(title, destination: url)
            } else {
                Text(specs.sourceTitle ?? specs.origin.title)
            }
        }
        .font(Theme.Font.caption)
        .foregroundStyle(specs.origin == .appleIntelligence ? Theme.caution : Color.secondary)
    }
}
