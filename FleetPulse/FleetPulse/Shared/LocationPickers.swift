import SwiftUI

/// State → City, as two rows that each open a searchable list. Picking a state clears a city
/// from a different state.
struct StateCityPicker: View {
    @Binding var state: String
    @Binding var city: String

    @State private var picking: Step?
    @State private var openCityNext = false

    enum Step: Identifiable {
        case state, city
        var id: Int { self == .state ? 0 : 1 }
    }

    var body: some View {
        VStack(spacing: Theme.Space.m) {
            row(label: "State / UT", value: state, placeholder: "Choose state") { picking = .state }
            row(label: "City", value: city, placeholder: state.isEmpty ? "Choose a state first" : "Choose city") {
                picking = .city
            }
            .disabled(state.isEmpty)
            .opacity(state.isEmpty ? 0.5 : 1)
        }
        .sheet(item: $picking, onDismiss: {
            // After choosing a state, go straight on to its cities.
            if openCityNext {
                openCityNext = false
                picking = .city
            }
        }) { step in
            switch step {
            case .state:
                SearchListSheet(title: "State / UT", items: IndiaLocations.states.map(\.name), selected: state) { picked in
                    if picked != state { city = "" }
                    state = picked
                    openCityNext = city.isEmpty
                }
            case .city:
                SearchListSheet(title: "City in \(state)",
                                items: IndiaLocations.state(named: state)?.cities.map(\.name) ?? [],
                                selected: city) { picked in
                    city = picked
                }
            }
        }
    }

    private func row(label: String, value: String, placeholder: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(label)
                        .font(Theme.Font.caption)
                        .foregroundStyle(.secondary)
                    Text(value.isEmpty ? placeholder : value)
                        .font(Theme.Font.body)
                        .foregroundStyle(value.isEmpty ? Color.secondary : Color.primary)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(AuthFieldStyle())
        .accessibilityLabel("\(label): \(value.isEmpty ? "not chosen" : value)")
    }
}

/// A searchable list in a sheet; tapping an item picks it and closes the sheet.
struct SearchListSheet: View {
    let title: String
    let items: [String]
    let selected: String
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var filtered: [String] {
        let query = search.trimmed
        guard !query.isEmpty else { return items }
        // Names starting with the query first, then names containing it.
        let starts = items.filter { $0.lowercased().hasPrefix(query.lowercased()) }
        let contains = items.filter { !$0.lowercased().hasPrefix(query.lowercased()) && $0.localizedCaseInsensitiveContains(query) }
        return starts + contains
    }

    var body: some View {
        NavigationStack {
            List(filtered, id: \.self) { item in
                Button {
                    onPick(item)
                    dismiss()
                } label: {
                    HStack {
                        Text(item).foregroundStyle(.primary)
                        Spacer()
                        if item == selected {
                            Image(systemName: "checkmark").foregroundStyle(Theme.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.large])
    }
}

/// Picks a city anywhere in India (state first, then city) and returns "City, State".
/// Used for trip origin and destination.
struct CityQuickPickSheet: View {
    let title: String
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private struct Match: Hashable {
        let city: String
        let state: String
    }

    private var results: [Match] {
        let query = search.trimmed.lowercased()
        guard query.count >= 2 else { return [] }
        var starts: [Match] = []
        var contains: [Match] = []
        for state in IndiaLocations.states {
            for city in state.cities {
                let name = city.name.lowercased()
                if name.hasPrefix(query) { starts.append(Match(city: city.name, state: state.name)) }
                else if name.contains(query) { contains.append(Match(city: city.name, state: state.name)) }
            }
        }
        return Array((starts + contains).prefix(60))
    }

    var body: some View {
        NavigationStack {
            List {
                if search.trimmed.count < 2 {
                    ForEach(IndiaLocations.states) { state in
                        NavigationLink(state.name) {
                            List(state.cities) { city in
                                Button(city.name) { pick("\(city.name), \(state.name)") }
                                    .foregroundStyle(.primary)
                            }
                            .navigationTitle(state.name)
                        }
                    }
                } else {
                    ForEach(results, id: \.self) { match in
                        Button {
                            pick("\(match.city), \(match.state)")
                        } label: {
                            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                                Text(match.city).foregroundStyle(.primary)
                                Text(match.state).font(Theme.Font.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search any city")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func pick(_ value: String) {
        onPick(value)
        dismiss()
    }
}
