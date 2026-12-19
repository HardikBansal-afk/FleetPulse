import SwiftUI
import SwiftData

/// Whose log to show. Opened from the "…" menu on a vehicle, crew member or trip.
enum LogScope {
    case vehicle(Vehicle)
    case crew(CrewMember)
    case trip(Trip)

    var title: String {
        switch self {
        case .vehicle(let vehicle): "\(vehicle.registrationNumber) Log"
        case .crew(let member): "\(member.name) Log"
        case .trip(let trip): "\(trip.tripCode) Log"
        }
    }

    var fileStem: String {
        switch self {
        case .vehicle(let vehicle): vehicle.registrationNumber
        case .crew(let member): member.name
        case .trip(let trip): trip.tripCode
        }
    }
}

/// Activity log for one vehicle, crew member or trip: services, fuel, inspections, faults,
/// trips and bills, newest first, with a CSV export.
struct ActivityLogView: View {
    let scope: LogScope

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MaintenanceLog.date, order: .reverse) private var services: [MaintenanceLog]
    @Query(sort: \FuelRecord.date, order: .reverse) private var fuel: [FuelRecord]
    @Query(sort: \InspectionRecord.date, order: .reverse) private var inspections: [InspectionRecord]
    @Query(sort: \VehicleFault.reportedAt, order: .reverse) private var faults: [VehicleFault]
    @Query(sort: \Trip.startDate, order: .reverse) private var trips: [Trip]
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]

    @State private var filter: LogFilter = .all
    @State private var exportURL: URL?

    enum LogFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case service = "Service"
        case fuel = "Fuel"
        case checks = "Checks"
        case trips = "Trips"
        case bills = "Bills"
        var id: String { rawValue }
    }

    var body: some View {
        let all = entries
        let shown = all.filter { filter == .all || $0.filter == filter }
        let days = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }
            .sorted { $0.key > $1.key }

        NavigationStack {
            List {
                Section {
                    Picker("Show", selection: $filter) {
                        ForEach(LogFilter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                ForEach(days, id: \.key) { day, items in
                    Section(dayTitle(day)) {
                        ForEach(items.sorted { $0.date > $1.date }) { entry in
                            LogRow(entry: entry, showRegistration: !isVehicleScope)
                        }
                    }
                }

                if days.isEmpty {
                    ContentUnavailableView("Nothing Logged", systemImage: "list.bullet.rectangle",
                                           description: Text("Records appear here as they're added."))
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(scope.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Export Log", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .task(id: all.count) {
                exportURL = writeCSV(all)
            }
        }
    }

    private var isVehicleScope: Bool {
        if case .vehicle = scope { return true }
        return false
    }

    private func dayTitle(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(date: .complete, time: .omitted)
    }

    // MARK: Scope matching

    private func matches(vehicle: Vehicle?, person: String?, date: Date, trip: Trip? = nil) -> Bool {
        switch scope {
        case .vehicle(let selected):
            return vehicle?.id == selected.id
        case .crew(let member):
            return person.map { $0.caseInsensitiveCompare(member.name) == .orderedSame } ?? false
        case .trip(let selected):
            if let trip { return trip.id == selected.id }
            // Records for the trip's vehicle while the trip was running.
            guard let vehicle, vehicle.id == selected.assignedVehicle?.id, selected.status != .booked else { return false }
            return date >= selected.startDate && date <= (selected.endDate ?? .now)
        }
    }

    private func tripMatches(_ trip: Trip) -> Bool {
        switch scope {
        case .vehicle(let selected): trip.assignedVehicle?.id == selected.id
        case .crew(let member): trip.assignedDrivers.contains { $0.id == member.id } || trip.assignedHelper?.id == member.id
        case .trip(let selected): trip.id == selected.id
        }
    }

    // MARK: Entries

    private var entries: [LogEntry] {
        var list: [LogEntry] = []

        for log in services where matches(vehicle: log.vehicle, person: nil, date: log.date) {
            let what = log.componentNames.isEmpty ? log.descriptionText : log.componentNames.joined(separator: ", ")
            list.append(LogEntry(
                id: "svc-\(log.id)", date: log.date, filter: .service,
                symbol: log.serviceType.symbol, tone: log.verification.isVerified ? Theme.good : Theme.caution,
                title: "\(log.serviceType.rawValue): \(what)",
                detail: "\(log.vendorName) · \(log.cost.inr)" + (log.verification.isVerified ? "" : " · awaiting verification"),
                registration: log.vehicle?.registrationNumber ?? ""
            ))
        }
        for record in fuel where matches(vehicle: record.vehicle, person: record.enteredBy, date: record.date) {
            list.append(LogEntry(
                id: "fuel-\(record.id)", date: record.date, filter: .fuel,
                symbol: "fuelpump.fill", tone: Theme.good,
                title: "Fuel: \(record.quantity.formatted()) \(record.unit.symbol)\(record.isFullTank ? " (full tank)" : "")",
                detail: "\(ServicePing.km(record.odometer)) · \(record.amount.inr) · \(record.enteredBy)",
                registration: record.vehicle?.registrationNumber ?? ""
            ))
        }
        for inspection in inspections where matches(vehicle: inspection.vehicle, person: inspection.inspectorName, date: inspection.date) {
            let worst = inspection.worstResult
            list.append(LogEntry(
                id: "insp-\(inspection.id)", date: inspection.date, filter: .checks,
                symbol: "checklist", tone: (worst?.severity ?? 0) >= 0.6 ? Theme.caution : Theme.good,
                title: "Inspection · \(inspection.answeredCount)/\(InspectionComponent.allCases.count) checked",
                detail: "\(inspection.inspectorName) · worst: \(worst?.title ?? "—")",
                registration: inspection.vehicle?.registrationNumber ?? ""
            ))
        }
        for fault in faults where matches(vehicle: fault.vehicle, person: fault.reportedBy, date: fault.reportedAt) {
            list.append(LogEntry(
                id: "fault-\(fault.id)", date: fault.reportedAt, filter: .checks,
                symbol: "exclamationmark.bubble.fill",
                tone: fault.severity == .critical && fault.isUnresolved ? Theme.alert : Theme.caution,
                title: "\(fault.severity.title) fault: \(fault.category.title)",
                detail: "\(fault.descriptionText) · \(fault.status.title)",
                registration: fault.vehicle?.registrationNumber ?? ""
            ))
        }
        for trip in trips where tripMatches(trip) {
            let registration = trip.assignedVehicle?.registrationNumber ?? ""
            list.append(LogEntry(
                id: "trip-book-\(trip.id)", date: trip.startDate, filter: .trips,
                symbol: trip.status == .booked ? "calendar" : "play.circle.fill", tone: Theme.neutral,
                title: "\(trip.status == .booked ? "Trip booked" : "Trip started"): \(trip.routeTitle)",
                detail: trip.tripCode, registration: registration
            ))
            if trip.status == .completed, let end = trip.endDate {
                list.append(LogEntry(
                    id: "trip-end-\(trip.id)", date: end, filter: .trips,
                    symbol: "flag.checkered", tone: Theme.good,
                    title: "Trip completed: \(trip.routeTitle)",
                    detail: "\(trip.tripCode) · \(trip.freightRevenue.inr)", registration: registration
                ))
            }
        }
        for expense in expenses {
            let vehicle = expense.vehicle ?? expense.trip?.assignedVehicle
            guard matches(vehicle: vehicle, person: expense.loggedByDriverName, date: expense.date, trip: expense.trip) else { continue }
            list.append(LogEntry(
                id: "exp-\(expense.id)", date: expense.date, filter: .bills,
                symbol: expense.category.symbol, tone: expense.isApproved ? Theme.good : Theme.caution,
                title: "\(expense.category.title) bill · \(expense.amount.inr)",
                detail: (expense.isApproved ? "Approved" : "Awaiting approval") + (expense.loggedByDriverName.map { " · \($0)" } ?? ""),
                registration: vehicle?.registrationNumber ?? ""
            ))
        }
        return list.sorted { $0.date > $1.date }
    }

    // MARK: Export

    private func writeCSV(_ entries: [LogEntry]) -> URL? {
        func field(_ value: String) -> String { "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        var lines = ["Date,Type,Vehicle,Event,Details"]
        for entry in entries {
            lines.append([formatter.string(from: entry.date), entry.filter.rawValue, entry.registration, entry.title, entry.detail]
                .map(field).joined(separator: ","))
        }
        let name = scope.fileStem.filter { $0.isLetter || $0.isNumber || $0 == " " }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name) Log.csv")
        do {
            try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}

struct LogEntry: Identifiable {
    let id: String
    let date: Date
    let filter: ActivityLogView.LogFilter
    let symbol: String
    let tone: Color
    let title: String
    let detail: String
    let registration: String
}

private struct LogRow: View {
    let entry: LogEntry
    var showRegistration = true

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Image(systemName: entry.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(entry.tone)
                .frame(width: 30, height: 30)
                .background(entry.tone.pastelFill, in: RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous))
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(entry.title)
                    .font(Theme.Font.rowTitle)
                    .lineLimit(2)
                Text(entry.detail)
                    .font(Theme.Font.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: Theme.Space.s)
            VStack(alignment: .trailing, spacing: Theme.Space.xxs) {
                if showRegistration && !entry.registration.isEmpty {
                    Text(entry.registration)
                        .font(Theme.Font.badge)
                }
                Text(entry.date.formatted(date: .omitted, time: .shortened))
                    .font(Theme.Font.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, Theme.Space.xxs)
        .accessibilityElement(children: .combine)
    }
}

/// The "…" menu item that opens a log. Drop into any toolbar Menu.
struct ViewLogButton: View {
    let action: () -> Void

    var body: some View {
        Button("View Log", systemImage: "list.bullet.rectangle.portrait", action: action)
    }
}
