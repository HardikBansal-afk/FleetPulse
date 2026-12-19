import SwiftUI
import SwiftData

// MARK: - Service & records (merged "last service" + "data coverage")

/// One card for "where does this vehicle stand on maintenance": last service, next due, how fresh
/// the records are, and how complete they are. Replaces the separate Data Coverage card.
struct ServiceSnapshotSection: View {
    let vehicle: Vehicle
    let coverage: Double
    let missing: [String]

    var body: some View {
        let last = vehicle.lastService
        let next = vehicle.nextService()
        let odometer = OdometerManager.latestValid(vehicle)

        Section {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                HStack(alignment: .top, spacing: Theme.Space.m) {
                    tile(
                        title: "Last service",
                        value: last.map { $0.date.shortDate } ?? "None yet",
                        detail: last.map { "\(daysAgo($0.date)) · \(ServicePing.km($0.odometerAtService))" } ?? "Record one to start the history",
                        symbol: "checkmark.circle.fill",
                        tone: last == nil ? Theme.neutral : Theme.good
                    )
                    tile(
                        title: "Next due",
                        value: next?.schedule.displayName ?? "No schedule",
                        detail: next.map { dueDetail($0) } ?? "Set up a service schedule",
                        symbol: next?.evaluation.status.symbol ?? "calendar.badge.plus",
                        tone: next.map { $0.evaluation.status == .normal ? Theme.good : $0.evaluation.status.color } ?? Theme.neutral
                    )
                }

                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    HStack {
                        Text("Record coverage")
                            .font(Theme.Font.detail.weight(.semibold))
                        Spacer()
                        Text("\(Int(coverage.rounded()))%")
                            .font(Theme.Font.detail.weight(.semibold).monospacedDigit())
                            .foregroundStyle(coverage >= 75 ? Theme.good : Theme.caution)
                    }
                    ProgressView(value: min(max(coverage, 0), 100), total: 100)
                        .tint(coverage >= 75 ? Theme.good : Theme.caution)
                }

                Grid(alignment: .leading, horizontalSpacing: Theme.Space.m, verticalSpacing: Theme.Space.xs) {
                    recordRow("Last inspection", vehicle.latestInspection.map { daysAgo($0.date) })
                    recordRow("Last fuel entry", vehicle.latestFuelRecord.map { daysAgo($0.date) })
                    recordRow("Odometer reading", odometer.map { "\(ServicePing.km($0.reading)) · \(daysAgo($0.recordedAt))" })
                }
                .font(Theme.Font.caption)

                if !missing.isEmpty {
                    HStack(spacing: Theme.Space.xs) {
                        Label("\(missing.count) record\(missing.count == 1 ? "" : "s") missing", systemImage: "questionmark.circle")
                            .font(Theme.Font.caption)
                            .foregroundStyle(Theme.caution)
                        InfoButton(missing.map { "• \($0)" }.joined(separator: "\n"), title: "Missing records")
                    }
                }
            }
            .padding(.vertical, Theme.Space.xs)
        } header: {
            InfoHeader(title: "Service & Records", info: "Coverage shows how much of the service, fuel and inspection record is filled in. It isn't a measure of the vehicle's condition.")
        }
    }

    private func tile(title: String, value: String, detail: String, symbol: String, tone: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Label(title, systemImage: symbol)
                .font(Theme.Font.caption.weight(.semibold))
                .foregroundStyle(tone)
            Text(value)
                .font(Theme.Font.rowTitle)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(Theme.Font.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.pastelFill, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
    }

    private func recordRow(_ label: String, _ value: String?) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value ?? "None").foregroundStyle(value == nil ? Theme.caution : Color.primary)
        }
    }

    private func dueDetail(_ next: NextService) -> String {
        var parts: [String] = []
        if next.evaluation.status >= .due { parts.append(next.evaluation.status.title) }
        if let km = next.evaluation.remainingKm {
            parts.append(km >= 0 ? "\(ServicePing.km(km)) left" : "\(ServicePing.km(-km)) over")
        }
        if let days = next.evaluation.remainingDays {
            parts.append(days >= 0 ? "\(days)d left" : "\(-days)d late")
        }
        return parts.isEmpty ? next.evaluation.status.title : parts.joined(separator: " · ")
    }

    private func daysAgo(_ date: Date) -> String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date),
                                                   to: Calendar.current.startOfDay(for: .now)).day ?? 0
        switch days {
        case ..<1: return "Today"
        case 1: return "Yesterday"
        default: return "\(days) days ago"
        }
    }
}

// MARK: - Vehicle-wise service history

struct VehicleServiceHistoryView: View {
    let vehicle: Vehicle

    @State private var filter: HistoryFilter = .all
    @State private var showRecord = false
    @State private var expanded: Set<UUID> = []

    enum HistoryFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case scheduled = "Scheduled"
        case repairs = "Repairs"
        case other = "Other"
        var id: String { rawValue }

        func includes(_ log: MaintenanceLog) -> Bool {
            switch self {
            case .all: true
            case .scheduled: log.serviceType == .scheduledService
            case .repairs: log.serviceType == .repair
            case .other: log.serviceType == .tireBattery || log.serviceType == .compliance
            }
        }
    }

    var body: some View {
        let logs = vehicle.sortedMaintenance
        let shown = logs.filter { filter.includes($0) }
        let spend = logs.reduce(0) { $0 + $1.cost }
        let verified = logs.filter(\.verification.isVerified).count

        List {
            Section {
                HStack(spacing: Theme.Space.m) {
                    VehicleIcon(type: vehicle.vehicleType, fuel: vehicle.fuelType, size: 48)
                    VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                        Text(vehicle.registrationNumber).font(Theme.Font.section)
                        Text(vehicle.makeModel).font(Theme.Font.caption).foregroundStyle(.secondary)
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: Theme.Space.l, verticalSpacing: Theme.Space.s) {
                    GridRow {
                        stat("\(logs.count)", "Services")
                        stat(spend.inrCompact, "Total spend")
                        stat(logs.isEmpty ? "—" : "\(Int((Double(verified) / Double(logs.count) * 100).rounded()))%", "Verified")
                    }
                }
            }

            Section("Components") {
                if vehicle.activeSchedules.isEmpty {
                    Text("No service schedule set up yet.").foregroundStyle(.secondary)
                }
                ForEach(vehicle.activeSchedules.sorted { $0.displayName < $1.displayName }) { schedule in
                    let evaluation = MaintenanceManager.evaluation(for: schedule, vehicle: vehicle)
                    HStack(spacing: Theme.Space.m) {
                        Image(systemName: schedule.component.symbol)
                            .foregroundStyle(Theme.accent)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                            Text(schedule.displayName).font(Theme.Font.rowTitle)
                            Text("Last done \(schedule.lastServiceDate.shortDate)"
                                 + (schedule.lastServiceOdometer.map { " at \(ServicePing.km($0))" } ?? "")
                                 + " · \(schedule.intervalSource == .manufacturer ? "Maker routine" : schedule.intervalSource == .suggested ? "Suggested interval" : "Custom")")
                                .font(Theme.Font.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        StatusBadge(text: evaluation.status.title, color: evaluation.status.color)
                    }
                }
            }

            Section {
                Picker("Type", selection: $filter) {
                    ForEach(HistoryFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())

                if shown.isEmpty {
                    Text("No records of this type.").foregroundStyle(.secondary)
                }
                ForEach(shown) { log in
                    ServiceRecordCard(log: log, isExpanded: expanded.contains(log.id)) {
                        withAnimation(.snappy) {
                            if expanded.contains(log.id) { expanded.remove(log.id) } else { expanded.insert(log.id) }
                        }
                    }
                }
            } header: {
                Text("History")
            }
        }
        .navigationTitle("Service History")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    FinancialReportView(kind: .maintenance, vehicle: vehicle)
                } label: {
                    Label("Report", systemImage: "doc.text.magnifyingglass")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Record Service", systemImage: "plus") { showRecord = true }
            }
        }
        .sheet(isPresented: $showRecord) {
            MaintenanceLogFormView(vehicle: vehicle)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xxs) {
            Text(value).font(Theme.Font.number)
            Text(label).font(Theme.Font.caption).foregroundStyle(.secondary)
        }
    }
}

/// A service record with its specification section, expandable.
struct ServiceRecordCard: View {
    let log: MaintenanceLog
    let isExpanded: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Button(action: toggle) {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    HStack {
                        Label(log.serviceType.rawValue, systemImage: log.serviceType.symbol)
                            .font(Theme.Font.rowTitle)
                        Spacer()
                        Text(log.cost.inr)
                            .font(Theme.Font.number)
                    }
                    Text(log.componentNames.isEmpty ? log.descriptionText : log.componentNames.joined(separator: " · "))
                        .font(Theme.Font.detail)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    HStack {
                        Text("\(log.date.shortDate) · \(ServicePing.km(log.odometerAtService)) · \(log.vendorName)")
                            .font(Theme.Font.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    StatusBadge(text: log.verification.isVerified ? log.verification.title : "Pending verification",
                                color: log.verification.isVerified ? Theme.good : Theme.caution)
                    specRow("Work", log.descriptionText)
                    specRow("Job card", log.jobCardNumber)
                    specRow("Technician", log.technician)
                    specRow("Engine oil", [log.oilGrade, log.oilQuantityLitres.map { "\($0.formatted()) L" } ?? ""]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    if log.labourCost > 0 { specRow("Labour", log.labourCost.inr) }
                    if log.partsCost > 0 { specRow("Parts", log.partsCost.inr) }
                    if let next = log.nextServiceDueKm { specRow("Next due at", ServicePing.km(next)) }
                    if !log.lineItems.isEmpty {
                        Divider()
                        ForEach(log.lineItems) { item in
                            HStack(spacing: Theme.Space.s) {
                                Image(systemName: item.kind.symbol)
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18)
                                Text(item.name + (item.partNumber.isEmpty ? "" : " (\(item.partNumber))"))
                                Spacer()
                                if item.quantity != 1 { Text("×\(item.quantity.formatted())").foregroundStyle(.secondary) }
                                Text(item.amount.inr).monospacedDigit()
                            }
                            .font(Theme.Font.caption)
                        }
                    }
                    Text("Captured: \(log.capturedBy)\(log.invoiceData != nil ? " · invoice attached" : "")")
                        .font(Theme.Font.caption)
                        .foregroundStyle(.secondary)
                }
                .transition(.opacity)
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }

    @ViewBuilder
    private func specRow(_ label: String, _ value: String) -> some View {
        if !value.trimmed.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .foregroundStyle(.secondary)
                    .frame(width: 84, alignment: .leading)
                Text(value)
            }
            .font(Theme.Font.caption)
        }
    }
}
