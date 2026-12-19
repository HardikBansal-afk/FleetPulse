import SwiftUI
import SwiftData

// MARK: - Model

/// One maintenance reminder for one component of one vehicle.
struct ServicePing: Identifiable, Hashable {
    enum Severity: Int, Comparable {
        case info, warning, critical

        static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// Stable per schedule, service cycle and status: acknowledging hides it, a new status re-alerts,
    /// and recording the service starts a new cycle (which is what actually resolves it).
    let id: String
    let scheduleID: UUID
    let vehicleID: UUID
    let registration: String
    let vehicleName: String
    let component: String
    let isInspectionItem: Bool
    let status: ServiceStatus
    let currentOdometer: Double?
    let nextServiceKm: Double?
    let remainingKm: Double?
    let nextServiceDate: Date?
    let remainingDays: Int?
    let predictedDate: Date?
    let lastServiceDate: Date
    let distanceUnavailable: Bool

    var severity: Severity {
        switch status {
        case .normal, .approaching: .info
        case .urgent: .warning
        case .due, .overdue: .critical
        }
    }

    /// Due or overdue: an alert. Anything earlier is a reminder that lives in Logs.
    var isAlert: Bool { status >= .due }

    var title: String { "\(component) · \(status.title)" }

    var remainingSummary: String {
        var parts: [String] = []
        if let remainingKm {
            parts.append(remainingKm >= 0 ? "\(Self.km(remainingKm)) left" : "\(Self.km(-remainingKm)) over")
        }
        if let remainingDays {
            if remainingDays == 0 {
                parts.append("due today")
            } else if remainingDays > 0 {
                parts.append("\(remainingDays) day\(remainingDays == 1 ? "" : "s") left")
            } else {
                parts.append("\(-remainingDays) day\(remainingDays == -1 ? "" : "s") late")
            }
        }
        return parts.joined(separator: " · ")
    }

    var message: String { "\(registration) · \(remainingSummary)" }

    var recommendedAction: String {
        let verb = isInspectionItem ? "Carry out the \(component.lowercased())" : "Schedule \(component.lowercased()) service"
        switch status {
        case .overdue, .due: return "\(verb) now."
        case .urgent: return "\(verb) this week."
        case .approaching, .normal: return "\(verb) soon."
        }
    }

    static func km(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(0)))) km"
    }
}

// MARK: - Provider

protocol ServicePingProvider {
    func pings(for vehicles: [Vehicle]) -> [ServicePing]
}

/// Component-wise reminders from each vehicle's maintenance schedules (ServicePing spec §7–8).
struct ScheduleServicePingProvider: ServicePingProvider {
    var config: FleetHealthConfig = .standard

    func pings(for vehicles: [Vehicle]) -> [ServicePing] {
        let now = Date.now
        var pings: [ServicePing] = []
        for vehicle in vehicles where vehicle.status != .inactive {
            let currentOdometer = OdometerManager.currentForCalculations(vehicle, now: now, config: config).value
            for schedule in vehicle.activeSchedules {
                let evaluation = MaintenanceManager.evaluation(for: schedule, vehicle: vehicle, now: now, config: config)
                guard evaluation.status >= .approaching else { continue }
                let cycle = Int(schedule.lastServiceDate.timeIntervalSince1970)
                pings.append(ServicePing(
                    id: "svc-\(schedule.id.uuidString)-\(cycle)-\(evaluation.status.rawValue)",
                    scheduleID: schedule.id,
                    vehicleID: vehicle.id,
                    registration: vehicle.registrationNumber,
                    vehicleName: vehicle.makeModel,
                    component: schedule.displayName,
                    isInspectionItem: schedule.component.isInspection,
                    status: evaluation.status,
                    currentOdometer: currentOdometer,
                    nextServiceKm: evaluation.nextServiceKm,
                    remainingKm: evaluation.remainingKm,
                    nextServiceDate: evaluation.nextServiceDate,
                    remainingDays: evaluation.remainingDays,
                    predictedDate: evaluation.predictedServiceDate,
                    lastServiceDate: schedule.lastServiceDate,
                    distanceUnavailable: evaluation.distanceUnavailable
                ))
            }
        }
        return pings.sorted { lhs, rhs in
            if lhs.status != rhs.status { return lhs.status > rhs.status }
            return (lhs.remainingDays ?? Int.max) < (rhs.remainingDays ?? Int.max)
        }
    }
}

// MARK: - Centre

/// Holds acknowledgement ("read") state and the on-screen banner. Pings are recomputed from live data.
/// Acknowledging never resolves a ping; only recording the service does.
@Observable
final class ServicePingCenter {
    let provider: any ServicePingProvider
    private let defaults: UserDefaults
    private static let readKey = "servicePings.readIDs"

    private(set) var readIDs: Set<String>
    var banner: ServicePing?
    @ObservationIgnored private var banneredIDs: Set<String> = []

    init(provider: any ServicePingProvider = ScheduleServicePingProvider(), defaults: UserDefaults = .standard) {
        self.provider = provider
        self.defaults = defaults
        readIDs = Set(defaults.stringArray(forKey: Self.readKey) ?? [])
    }

    func pings(for vehicles: [Vehicle]) -> [ServicePing] {
        provider.pings(for: vehicles)
    }

    func unread(_ pings: [ServicePing]) -> [ServicePing] {
        pings.filter { !readIDs.contains($0.id) }
    }

    func markRead(_ ping: ServicePing) {
        readIDs.insert(ping.id)
        persist()
        if banner?.id == ping.id { banner = nil }
    }

    func markAllRead(_ pings: [ServicePing]) {
        readIDs.formUnion(pings.map(\.id))
        persist()
        banner = nil
    }

    /// One banner per ping per launch, for alerts only (due or overdue), never repeating the same ping.
    /// Approaching and urgent reminders appear in the Logs tab instead.
    func presentBannerIfNeeded(from pings: [ServicePing]) {
        guard banner == nil,
              let next = unread(pings).first(where: { !banneredIDs.contains($0.id) && $0.isAlert })
        else { return }
        banneredIDs.insert(next.id)
        banner = next
    }

    func reset() {
        readIDs = []
        banneredIDs = []
        banner = nil
        defaults.removeObject(forKey: Self.readKey)
    }

    private func persist() {
        defaults.set(Array(readIDs), forKey: Self.readKey)
    }
}

// MARK: - Banner & bell

struct ServicePingBanner: View {
    let ping: ServicePing
    let onOpen: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: ping.status.symbol)
                .font(.title3)
                .foregroundStyle(ping.status.color)

            VStack(alignment: .leading, spacing: 2) {
                Text(ping.title)
                    .font(.subheadline.weight(.semibold))
                Text(ping.message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Acknowledge")
        }
        .padding(Theme.Space.m + 2)
        .background(Theme.alertFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .padding(.horizontal)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens ServicePing")
    }
}

struct ServicePingButton: View {
    @Environment(ServicePingCenter.self) private var center
    @Query private var vehicles: [Vehicle]
    @State private var showList = false

    var body: some View {
        let unreadCount = center.unread(center.pings(for: vehicles)).count

        Button {
            showList = true
        } label: {
            Image(systemName: unreadCount > 0 ? "bell.badge.fill" : "bell")
        }
        .accessibilityLabel(unreadCount > 0 ? "ServicePing, \(unreadCount) new" : "ServicePing")
        .sheet(isPresented: $showList) {
            ServicePingListView()
        }
    }
}

// MARK: - ServicePing screen

struct ServicePingListView: View {
    @Environment(ServicePingCenter.self) private var center
    @Environment(\.dismiss) private var dismiss
    @Query private var vehicles: [Vehicle]
    @Query(sort: \MaintenanceLog.date, order: .reverse) private var logs: [MaintenanceLog]

    @State private var filter: Filter
    @State private var serviceTarget: ServiceTarget?

    init(initialFilter: Filter = .all) {
        _filter = State(initialValue: initialFilter)
    }

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case approaching = "Approaching"
        case urgent = "Urgent"
        case dueOverdue = "Due & Overdue"
        case history = "History"

        var id: String { rawValue }

        func includes(_ status: ServiceStatus) -> Bool {
            switch self {
            case .all: true
            case .approaching: status == .approaching
            case .urgent: status == .urgent
            case .dueOverdue: status >= .due
            case .history: false
            }
        }
    }

    struct ServiceTarget: Identifiable {
        let vehicle: Vehicle
        let scheduleID: UUID
        var id: UUID { scheduleID }
    }

    var body: some View {
        let pings = center.pings(for: vehicles)
        let shown = pings.filter { filter.includes($0.status) }

        NavigationStack {
            VStack(spacing: 0) {
                filterChips(pings)

                if filter == .history {
                    historyList
                } else if shown.isEmpty {
                    ContentUnavailableView(
                        filter == .all ? "All Services On Track" : "Nothing \(filter.rawValue)",
                        systemImage: "checkmark.seal",
                        description: Text("No component needs attention in this category.")
                    )
                } else {
                    List(shown) { ping in
                        ServicePingCard(
                            ping: ping,
                            isUnread: !center.readIDs.contains(ping.id),
                            onRecordService: {
                                if let vehicle = vehicles.first(where: { $0.id == ping.vehicleID }) {
                                    serviceTarget = ServiceTarget(vehicle: vehicle, scheduleID: ping.scheduleID)
                                }
                            }
                        )
                        .swipeActions {
                            if !center.readIDs.contains(ping.id) {
                                Button("Acknowledge", systemImage: "checkmark") { center.markRead(ping) }
                                    .tint(Theme.good)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("ServicePing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Acknowledge All") { center.markAllRead(pings) }
                        .disabled(center.unread(pings).isEmpty || filter == .history)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $serviceTarget) { target in
                MaintenanceLogFormView(vehicle: target.vehicle, preselectedScheduleID: target.scheduleID)
            }
        }
    }

    private func filterChips(_ pings: [ServicePing]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Filter.allCases) { option in
                    Button {
                        filter = option
                    } label: {
                        Text(option == .history ? option.rawValue : "\(option.rawValue) (\(pings.filter { option.includes($0.status) }.count))")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(filter == option ? Theme.accent : Theme.surface, in: Capsule())
                            .foregroundStyle(filter == option ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private var historyList: some View {
        let history = logs.filter { !$0.componentNames.isEmpty }
        if history.isEmpty {
            ContentUnavailableView("No Completed Services", systemImage: "clock.arrow.circlepath",
                                   description: Text("Recorded component services appear here."))
        } else {
            List(history) { log in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(log.vehicle?.registrationNumber ?? "Unknown vehicle")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        StatusBadge(
                            text: log.verification.isVerified ? log.verification.title : "Pending verification",
                            color: log.verification.isVerified ? Theme.good : Theme.caution
                        )
                    }
                    Text(log.componentNames.joined(separator: ", "))
                        .font(.footnote)
                    Text("\(log.date.shortDate) · \(ServicePing.km(log.odometerAtService)) · \(log.vendorName) · \(log.cost.inr)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
            .listStyle(.insetGrouped)
        }
    }
}

/// The maintenance card from ServicePing spec §9.
struct ServicePingCard: View {
    let ping: ServicePing
    var isUnread = false
    var onRecordService: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ping.component)
                        .font(.headline)
                    Text("\(ping.registration) · \(ping.vehicleName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isUnread {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 8, height: 8)
                        .padding(.top, 6)
                        .accessibilityLabel("New")
                }
                StatusBadge(text: ping.status.title, color: ping.status.color, symbol: ping.status.symbol)
            }

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                gridRow("Current odometer", ping.currentOdometer.map { ServicePing.km($0) } ?? "Not current")
                gridRow("Next service", ping.nextServiceKm.map { ServicePing.km($0) } ?? "—")
                gridRow("Remaining distance", remainingDistance)
                gridRow("Remaining time", remainingTime)
                gridRow("Last service", ping.lastServiceDate.shortDate)
                if let predicted = ping.predictedDate, ping.status < .due {
                    gridRow("Predicted service", predicted.shortDate)
                }
            }
            .font(.footnote)

            if ping.distanceUnavailable {
                Label("Odometer is missing or stale, so distance isn't being checked.", systemImage: "gauge.with.dots.needle.33percent")
                    .font(Theme.Font.caption)
                    .foregroundStyle(Theme.caution)
            }

            HStack {
                Label(ping.recommendedAction, systemImage: "wrench.and.screwdriver")
                    .font(.footnote.weight(.medium))
                Spacer()
                if let onRecordService {
                    Button("Record Service", action: onRecordService)
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var remainingDistance: String {
        guard let remaining = ping.remainingKm else { return "—" }
        return remaining >= 0 ? ServicePing.km(remaining) : "\(ServicePing.km(-remaining)) over"
    }

    private var remainingTime: String {
        guard let days = ping.remainingDays else { return "—" }
        return days >= 0 ? "\(days) day\(days == 1 ? "" : "s")" : "\(-days) day\(days == -1 ? "" : "s") late"
    }

    private func gridRow(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }
}
