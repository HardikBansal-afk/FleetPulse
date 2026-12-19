import SwiftUI

/// "What do the icons mean?" — one key for every symbol and colour the app uses.
/// Built from the same enums the screens use, so it stays in step with them.
struct SymbolLegendView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    colourRow(Theme.good, "Green", "Good, done or available. Nothing to do.")
                    colourRow(Theme.caution, "Orange", "Needs attention soon, or waiting on someone.")
                    colourRow(Theme.alert, "Red", "Act now. Used only for real alerts.")
                } header: {
                    Text("Colours")
                }

                Section("Vehicle status") {
                    ForEach(VehicleStatus.allCases) { status in
                        row(status.symbol, status.color, status.title, meaning(for: status))
                    }
                }

                Section("Warnings on a vehicle") {
                    row("exclamationmark.octagon.fill", Theme.alert, "Safety hold",
                        "A serious defect was found. Don't dispatch until an inspection clears it.")
                    row("doc.badge.clock.fill", Theme.alert, "Papers expired",
                        "Insurance, fitness, PUC, permit or road tax has expired.")
                    row("doc.badge.clock", Theme.caution, "Papers need attention",
                        "A document expires within 30 days, or a required one hasn't been added.")
                    row("wrench.and.screwdriver", Theme.caution, "Service coming up",
                        "Shown in the Fleet list when a service is due or under 1,000 km away.")
                }

                Section("Service status") {
                    ForEach(ServiceStatus.allCases, id: \.self) { status in
                        row(status.symbol, status == .normal ? Theme.good : status.color, status.title, meaning(for: status))
                    }
                }

                Section("Crew") {
                    row("checkmark.circle.fill", Theme.good, "Available", "Free to be assigned to a trip.")
                    row("clock.fill", Theme.caution, "Assigned", "Booked on, or driving, a trip.")
                    row("doc.badge.ellipsis", Theme.caution, "Documents incomplete", "Aadhaar or driving licence not added yet.")
                }

                Section("Bills") {
                    row("square", Theme.caution, "Awaiting approval", "Tick to approve. Not counted as spend yet.")
                    row("checkmark.square.fill", Theme.good, "Approved", "Counted as trip spend. Approval is final.")
                }

                Section {
                    vehicleIconRow(.lcv, nil, "Goods vehicle", "Orange tile: trucks, pickups and cargo vehicles.")
                    vehicleIconRow(.sedan, nil, "Car or auto", "Green tile: cabs, cars and autos.")
                    vehicleIconRow(.seaterBus, nil, "Bus", "Grey tile: buses and tempo travellers.")
                    vehicleIconRow(.reefer, nil, "Reefer", "Snowflake badge: refrigerated truck.")
                    vehicleIconRow(.tanker, nil, "Tanker", "Drop badge: liquid tanker.")
                    vehicleIconRow(.trailer, nil, "Trailer", "Link badge: trailer or semi-trailer.")
                    vehicleIconRow(.sleeperBus, nil, "Sleeper bus", "Bed badge.")
                    vehicleIconRow(.luxury, nil, "Luxury car", "Star badge.")
                    vehicleIconRow(.autoRickshaw, nil, "Three-wheeler", "3 badge: auto or cargo three-wheeler.")
                    vehicleIconRow(.sedan, .electric, "Electric", "Bolt badge on any vehicle.")
                    vehicleIconRow(.hatchback, .cng, "CNG", "Leaf badge on any vehicle.")
                } header: {
                    Text("Vehicle icons")
                }
            }
            .navigationTitle("What the Icons Mean")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: Rows

    private func row(_ symbol: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(title).font(Theme.Font.rowTitle)
                Text(detail).font(Theme.Font.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func colourRow(_ color: Color, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Circle()
                .fill(color)
                .frame(width: 22, height: 22)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(title).font(Theme.Font.rowTitle)
                Text(detail).font(Theme.Font.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func vehicleIconRow(_ type: VehicleType, _ fuel: FuelType?, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            VehicleIcon(type: type, fuel: fuel, size: 34)
                .frame(width: 40)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(title).font(Theme.Font.rowTitle)
                Text(detail).font(Theme.Font.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func meaning(for status: VehicleStatus) -> String {
        switch status {
        case .readyForTrip: "Available to book."
        case .onTrip: "Out on a trip right now."
        case .underMaintenance: "In the workshop; can't be booked."
        case .inactive: "Parked or out of use; can't be booked."
        }
    }

    private func meaning(for status: ServiceStatus) -> String {
        switch status {
        case .normal: "On track. Nothing due soon."
        case .approaching: "Coming up in the next few weeks."
        case .urgent: "Coming up very soon — plan it."
        case .due: "Due now."
        case .overdue: "Past its due date or distance."
        }
    }
}

/// Toolbar button that opens the icon key.
struct SymbolLegendButton: View {
    @State private var isShowing = false

    var body: some View {
        Button {
            isShowing = true
        } label: {
            Image(systemName: "questionmark.circle")
        }
        .accessibilityLabel("What the icons mean")
        .sheet(isPresented: $isShowing) {
            SymbolLegendView()
        }
    }
}

/// A one-time hint pointing at the icon key. Dismissed for good once closed.
struct SymbolLegendHint: View {
    @AppStorage("symbolLegendHintDismissed") private var dismissed = false
    @State private var showLegend = false

    var body: some View {
        if !dismissed {
            HStack(spacing: Theme.Space.s) {
                Image(systemName: "questionmark.circle.fill")
                    .foregroundStyle(Theme.accent)
                Button("Not sure what an icon means? Tap here or ?") { showLegend = true }
                    .font(Theme.Font.caption)
                    .buttonStyle(.plain)
                Spacer(minLength: 0)
                Button {
                    withAnimation { dismissed = true }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss hint")
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .background(Theme.goodFill.opacity(0.6), in: Capsule())
            .sheet(isPresented: $showLegend) {
                SymbolLegendView()
            }
        }
    }
}
