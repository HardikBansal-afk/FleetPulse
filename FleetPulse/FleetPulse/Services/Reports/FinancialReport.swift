import Foundation

// MARK: - Kinds & periods

enum ReportKind: String, Hashable, Identifiable, CaseIterable {
    case revenue
    case expenditure
    case profit
    case maintenance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .revenue: "Revenue Report"
        case .expenditure: "Expenditure Report"
        case .profit: "Profit & Loss Report"
        case .maintenance: "Service & Maintenance Report"
        }
    }

    var shortTitle: String {
        switch self {
        case .revenue: "Revenue"
        case .expenditure: "Expenditure"
        case .profit: "Profit & Loss"
        case .maintenance: "Service & Maintenance"
        }
    }
}

enum ReportPeriod: String, CaseIterable, Identifiable {
    case thisMonth = "This Month"
    case lastThreeMonths = "Last 3 Months"
    case lastSixMonths = "Last 6 Months"
    case financialYear = "This Financial Year"
    case allTime = "All Time"

    var id: String { rawValue }

    /// Half-open interval [start, end). `nil` means no filtering.
    func interval(now: Date = .now, calendar: Calendar = .current) -> DateInterval? {
        guard let monthStart = calendar.dateInterval(of: .month, for: now)?.start,
              let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart)
        else { return nil }

        switch self {
        case .allTime:
            return nil
        case .thisMonth:
            return DateInterval(start: monthStart, end: nextMonth)
        case .lastThreeMonths:
            let start = calendar.date(byAdding: .month, value: -2, to: monthStart) ?? monthStart
            return DateInterval(start: start, end: nextMonth)
        case .lastSixMonths:
            let start = calendar.date(byAdding: .month, value: -5, to: monthStart) ?? monthStart
            return DateInterval(start: start, end: nextMonth)
        case .financialYear:
            // Indian financial year: 1 April – 31 March.
            let year = calendar.component(.year, from: now)
            let month = calendar.component(.month, from: now)
            let startYear = month >= 4 ? year : year - 1
            guard let start = calendar.date(from: DateComponents(year: startYear, month: 4, day: 1)),
                  let end = calendar.date(from: DateComponents(year: startYear + 1, month: 4, day: 1))
            else { return nil }
            return DateInterval(start: start, end: end)
        }
    }

    func contains(_ date: Date) -> Bool {
        guard let interval = interval() else { return true }
        return date >= interval.start && date < interval.end
    }

    var rangeDescription: String {
        guard let interval = interval() else { return "All recorded activity" }
        let lastDay = interval.end.addingTimeInterval(-1)
        return "\(interval.start.shortDate) – \(lastDay.shortDate)"
    }
}

// MARK: - Report structure

enum ReportCell {
    case text(String)
    case currency(Double)
    case integer(Int)
    /// A fraction, e.g. 0.25 for 25 %.
    case percent(Double)
    case date(Date)

    var displayText: String {
        switch self {
        case .text(let value): value
        case .currency(let value): value.inr
        case .integer(let value): value.formatted()
        case .percent(let value): value.formatted(.percent.precision(.fractionLength(1)))
        case .date(let value): value.shortDate
        }
    }
}

struct ReportColumn {
    let title: String
    /// Relative width used by the PDF renderer and as a hint for Excel column widths.
    let weight: Double
    var isNumeric = false
}

struct ReportTable: Identifiable {
    let id = UUID()
    let title: String
    let columns: [ReportColumn]
    let rows: [[ReportCell]]
    var totals: [ReportCell]? = nil
}

struct ReportMetric: Identifiable {
    let id = UUID()
    let label: String
    let value: ReportCell
    var isHighlighted = false
}

struct FinancialReport {
    let kind: ReportKind
    let period: ReportPeriod
    let companyName: String
    let generatedAt: Date
    let metrics: [ReportMetric]
    let tables: [ReportTable]
    var notes: [String] = []
    /// Set for a single-vehicle report.
    var vehicleRegistration: String? = nil

    /// Report heading line, e.g. "Profit & Loss Report · UK07CA4521".
    var heading: String {
        vehicleRegistration.map { "\(kind.title) · \($0)" } ?? kind.title
    }

    var fileBaseName: String {
        let company = companyName
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let date = generatedAt.formatted(.iso8601.year().month().day())
        let kindName = kind.shortTitle.replacingOccurrences(of: " & ", with: "-and-")
        let vehiclePart = vehicleRegistration.map { [$0.filter { $0.isLetter || $0.isNumber }] } ?? []
        return ([company.isEmpty ? "FleetPulse" : company] + vehiclePart + [kindName, "Report", date]).joined(separator: "-")
    }
}

// MARK: - Builder

enum FinancialReportBuilder {
    private struct SpendItem {
        let date: Date
        let source: String
        let category: String
        let vehicle: String
        let detail: String
        let amount: Double
    }

    static func build(
        kind: ReportKind,
        period: ReportPeriod,
        companyName: String,
        vehicles allVehicles: [Vehicle],
        trips allTrips: [Trip],
        logs allLogs: [MaintenanceLog],
        expenses allExpenses: [Expense],
        vehicle: Vehicle? = nil,
        now: Date = .now
    ) -> FinancialReport {
        // Vehicle-wise report: keep only this vehicle's records.
        let vehicles = vehicle.map { [$0] } ?? allVehicles
        let trips = vehicle.map { selected in allTrips.filter { $0.assignedVehicle?.id == selected.id } } ?? allTrips
        let logs = vehicle.map { selected in allLogs.filter { $0.vehicle?.id == selected.id } } ?? allLogs
        let expenses = vehicle.map { selected in
            allExpenses.filter { ($0.vehicle ?? $0.trip?.assignedVehicle)?.id == selected.id }
        } ?? allExpenses

        let completedTrips = trips
            .filter { $0.status == .completed && period.contains(completionDate($0)) }
            .sorted { completionDate($0) > completionDate($1) }

        let maintenance = logs.filter { period.contains($0.date) }
        let approved = expenses.filter { $0.isApproved && period.contains($0.date) }
        let pending = expenses.filter { !$0.isApproved && period.contains($0.date) }

        var spendItems: [SpendItem] = []
        for log in maintenance {
            spendItems.append(SpendItem(
                date: log.date,
                source: "Maintenance",
                category: log.serviceType.rawValue,
                vehicle: vehicleName(log.vehicle),
                detail: "\(log.descriptionText) · \(log.vendorName)",
                amount: log.cost
            ))
        }
        for expense in approved {
            var detailParts: [String] = []
            if let code = expense.trip?.tripCode { detailParts.append(code) }
            if !expense.notes.isEmpty { detailParts.append(expense.notes) }
            spendItems.append(SpendItem(
                date: expense.date,
                source: "Trip expense",
                category: expense.category.title,
                vehicle: vehicleName(expense.vehicle ?? expense.trip?.assignedVehicle),
                detail: detailParts.joined(separator: " · "),
                amount: expense.amount
            ))
        }
        spendItems.sort { $0.date > $1.date }

        let revenue = completedTrips.reduce(0) { $0 + $1.freightRevenue }
        let maintenanceTotal = maintenance.reduce(0) { $0 + $1.cost }
        let tripSpendTotal = approved.reduce(0) { $0 + $1.amount }
        let expenditure = maintenanceTotal + tripSpendTotal

        let metrics: [ReportMetric]
        let tables: [ReportTable]
        var notes: [String] = []

        switch kind {
        case .revenue:
            let distance = completedTrips.reduce(0) { $0 + $1.distanceKm }
            metrics = [
                ReportMetric(label: "Total Revenue", value: .currency(revenue), isHighlighted: true),
                ReportMetric(label: "Completed Trips", value: .integer(completedTrips.count)),
                ReportMetric(label: "Average per Trip", value: .currency(completedTrips.isEmpty ? 0 : revenue / Double(completedTrips.count))),
                ReportMetric(label: "Revenue per km", value: .currency(distance > 0 ? revenue / distance : 0))
            ]
            tables = [revenueByVehicle(completedTrips, total: revenue), tripsTable(completedTrips, total: revenue)]
            notes.append("Revenue counts completed trips only, dated by trip completion.")

        case .expenditure:
            let pendingTotal = pending.reduce(0) { $0 + $1.amount }
            metrics = [
                ReportMetric(label: "Total Expenditure", value: .currency(expenditure), isHighlighted: true),
                ReportMetric(label: "Maintenance", value: .currency(maintenanceTotal)),
                ReportMetric(label: "Trip Expenses", value: .currency(tripSpendTotal)),
                ReportMetric(label: "Awaiting Approval", value: .currency(pendingTotal))
            ]
            tables = [
                spendByCategory(spendItems, total: expenditure),
                spendByVehicle(spendItems, total: expenditure),
                lineItems(spendItems, total: expenditure)
            ]
            notes.append("Trip expenses count once approved. Bills awaiting approval are shown separately and not included in totals.")

        case .profit:
            let profit = revenue - expenditure
            metrics = [
                ReportMetric(label: "Revenue", value: .currency(revenue)),
                ReportMetric(label: "Expenditure", value: .currency(expenditure)),
                ReportMetric(label: profit >= 0 ? "Net Profit" : "Net Loss", value: .currency(profit), isHighlighted: true),
                ReportMetric(label: "Margin", value: .percent(revenue > 0 ? profit / revenue : 0))
            ]
            tables = [
                profitByVehicle(vehicles: vehicles, trips: completedTrips, spend: spendItems),
                profitByMonth(trips: completedTrips, spend: spendItems)
            ]
            notes.append("Revenue counts completed trips; expenditure counts maintenance and approved trip expenses.")

        case .maintenance:
            let health = maintenanceHealth(vehicles: vehicles, logs: maintenance, period: period, now: now)
            metrics = health.metrics
            tables = health.tables
            notes.append("Service history and parts come from recorded service records, including scanned invoices. Unverified records are marked Pending.")
            notes.append("Condition scores summarise recorded data. They are not a mechanical diagnosis or certified safety rating.")
        }

        return FinancialReport(
            kind: kind, period: period, companyName: companyName, generatedAt: now,
            metrics: metrics, tables: tables, notes: notes,
            vehicleRegistration: vehicle?.registrationNumber
        )
    }

    // MARK: Helpers

    private static func completionDate(_ trip: Trip) -> Date {
        trip.endDate ?? trip.startDate
    }

    private static func vehicleName(_ vehicle: Vehicle?) -> String {
        vehicle?.registrationNumber ?? "Unassigned"
    }

    private static func revenueByVehicle(_ trips: [Trip], total: Double) -> ReportTable {
        let grouped = Dictionary(grouping: trips) { (trip: Trip) -> String in vehicleName(trip.assignedVehicle) }
        let summaries = grouped.map { (name: String, group: [Trip]) -> (name: String, count: Int, amount: Double) in
            (name, group.count, group.reduce(0) { $0 + $1.freightRevenue })
        }
        let rows = summaries
            .sorted { $0.amount > $1.amount }
            .map { summary -> [ReportCell] in [.text(summary.name), .integer(summary.count), .currency(summary.amount)] }
        return ReportTable(
            title: "Revenue by Vehicle",
            columns: [
                ReportColumn(title: "Vehicle", weight: 2),
                ReportColumn(title: "Trips", weight: 1, isNumeric: true),
                ReportColumn(title: "Revenue", weight: 1.4, isNumeric: true)
            ],
            rows: rows,
            totals: [.text("Total"), .integer(trips.count), .currency(total)]
        )
    }

    private static func tripsTable(_ trips: [Trip], total: Double) -> ReportTable {
        ReportTable(
            title: "Completed Trips",
            columns: [
                ReportColumn(title: "Date", weight: 1.1),
                ReportColumn(title: "Trip", weight: 0.9),
                ReportColumn(title: "Route", weight: 2.2),
                ReportColumn(title: "Vehicle", weight: 1.4),
                ReportColumn(title: "Revenue", weight: 1.2, isNumeric: true)
            ],
            rows: trips.map {
                [.date(completionDate($0)), .text($0.tripCode), .text($0.routeTitle),
                 .text(vehicleName($0.assignedVehicle)), .currency($0.freightRevenue)]
            },
            totals: [.text("Total"), .text(""), .text(""), .text(""), .currency(total)]
        )
    }

    private static func spendByCategory(_ items: [SpendItem], total: Double) -> ReportTable {
        let grouped = Dictionary(grouping: items) { (item: SpendItem) -> String in "\(item.source)|\(item.category)" }
        let summaries = grouped.values.map { (group: [SpendItem]) -> (source: String, category: String, amount: Double) in
            (group[0].source, group[0].category, group.reduce(0) { $0 + $1.amount })
        }
        let rows = summaries
            .sorted { $0.amount > $1.amount }
            .map { summary -> [ReportCell] in
                [.text(summary.category), .text(summary.source), .currency(summary.amount),
                 .percent(total > 0 ? summary.amount / total : 0)]
            }
        return ReportTable(
            title: "Spend by Category",
            columns: [
                ReportColumn(title: "Category", weight: 1.8),
                ReportColumn(title: "Type", weight: 1.3),
                ReportColumn(title: "Amount", weight: 1.3, isNumeric: true),
                ReportColumn(title: "Share", weight: 0.9, isNumeric: true)
            ],
            rows: rows,
            totals: [.text("Total"), .text(""), .currency(total), .percent(total > 0 ? 1 : 0)]
        )
    }

    private static func spendByVehicle(_ items: [SpendItem], total: Double) -> ReportTable {
        let grouped = Dictionary(grouping: items, by: \.vehicle)
        let summaries = grouped.map { (name: String, group: [SpendItem]) -> (name: String, maintenance: Double, trip: Double) in
            let maintenance = group.filter { $0.source == "Maintenance" }.reduce(0) { $0 + $1.amount }
            let trip = group.filter { $0.source != "Maintenance" }.reduce(0) { $0 + $1.amount }
            return (name, maintenance, trip)
        }
        let rows = summaries
            .sorted { $0.maintenance + $0.trip > $1.maintenance + $1.trip }
            .map { summary -> [ReportCell] in
                [.text(summary.name), .currency(summary.maintenance), .currency(summary.trip),
                 .currency(summary.maintenance + summary.trip)]
            }
        let maintenanceTotal = items.filter { $0.source == "Maintenance" }.reduce(0) { $0 + $1.amount }
        return ReportTable(
            title: "Spend by Vehicle",
            columns: [
                ReportColumn(title: "Vehicle", weight: 1.8),
                ReportColumn(title: "Maintenance", weight: 1.3, isNumeric: true),
                ReportColumn(title: "Trip Expenses", weight: 1.3, isNumeric: true),
                ReportColumn(title: "Total", weight: 1.3, isNumeric: true)
            ],
            rows: rows,
            totals: [.text("Total"), .currency(maintenanceTotal), .currency(total - maintenanceTotal), .currency(total)]
        )
    }

    private static func lineItems(_ items: [SpendItem], total: Double) -> ReportTable {
        ReportTable(
            title: "Line Items",
            columns: [
                ReportColumn(title: "Date", weight: 1.1),
                ReportColumn(title: "Type", weight: 1.1),
                ReportColumn(title: "Category", weight: 1.3),
                ReportColumn(title: "Vehicle", weight: 1.3),
                ReportColumn(title: "Details", weight: 2.4),
                ReportColumn(title: "Amount", weight: 1.1, isNumeric: true)
            ],
            rows: items.map {
                [.date($0.date), .text($0.source), .text($0.category), .text($0.vehicle), .text($0.detail), .currency($0.amount)]
            },
            totals: [.text("Total"), .text(""), .text(""), .text(""), .text(""), .currency(total)]
        )
    }

    private static func profitByVehicle(vehicles: [Vehicle], trips: [Trip], spend: [SpendItem]) -> ReportTable {
        var revenue: [String: Double] = [:]
        var cost: [String: Double] = [:]
        for vehicle in vehicles { revenue[vehicle.registrationNumber] = 0 }
        for trip in trips { revenue[vehicleName(trip.assignedVehicle), default: 0] += trip.freightRevenue }
        for item in spend { cost[item.vehicle, default: 0] += item.amount }

        let names = Set(revenue.keys).union(cost.keys)
        let rows = names
            .map { name -> (name: String, revenue: Double, cost: Double) in (name, revenue[name] ?? 0, cost[name] ?? 0) }
            .sorted { $0.revenue - $0.cost > $1.revenue - $1.cost }
            .map { row -> [ReportCell] in
                let profit = row.revenue - row.cost
                return [.text(row.name), .currency(row.revenue), .currency(row.cost), .currency(profit),
                        row.revenue > 0 ? .percent(profit / row.revenue) : .text("—")]
            }

        let totalRevenue = revenue.values.reduce(0, +)
        let totalCost = cost.values.reduce(0, +)
        let totalProfit = totalRevenue - totalCost
        return ReportTable(
            title: "Profit by Vehicle",
            columns: [
                ReportColumn(title: "Vehicle", weight: 1.7),
                ReportColumn(title: "Revenue", weight: 1.3, isNumeric: true),
                ReportColumn(title: "Expenditure", weight: 1.3, isNumeric: true),
                ReportColumn(title: "Profit", weight: 1.3, isNumeric: true),
                ReportColumn(title: "Margin", weight: 0.9, isNumeric: true)
            ],
            rows: rows,
            totals: [.text("Total"), .currency(totalRevenue), .currency(totalCost), .currency(totalProfit),
                     totalRevenue > 0 ? .percent(totalProfit / totalRevenue) : .text("—")]
        )
    }

    private static func profitByMonth(trips: [Trip], spend: [SpendItem]) -> ReportTable {
        let calendar = Calendar.current
        func monthStart(_ date: Date) -> Date {
            calendar.dateInterval(of: .month, for: date)?.start ?? date
        }

        var revenue: [Date: Double] = [:]
        var cost: [Date: Double] = [:]
        for trip in trips { revenue[monthStart(completionDate(trip)), default: 0] += trip.freightRevenue }
        for item in spend { cost[monthStart(item.date), default: 0] += item.amount }

        let months = Set(revenue.keys).union(cost.keys).sorted()
        let rows = months.map { month -> [ReportCell] in
            let r = revenue[month] ?? 0
            let c = cost[month] ?? 0
            return [.text(month.formatted(.dateTime.month(.abbreviated).year())), .currency(r), .currency(c), .currency(r - c)]
        }
        let totalRevenue = revenue.values.reduce(0, +)
        let totalCost = cost.values.reduce(0, +)
        return ReportTable(
            title: "Monthly Summary",
            columns: [
                ReportColumn(title: "Month", weight: 1.4),
                ReportColumn(title: "Revenue", weight: 1.3, isNumeric: true),
                ReportColumn(title: "Expenditure", weight: 1.3, isNumeric: true),
                ReportColumn(title: "Profit", weight: 1.3, isNumeric: true)
            ],
            rows: rows,
            totals: [.text("Total"), .currency(totalRevenue), .currency(totalCost), .currency(totalRevenue - totalCost)]
        )
    }

    // MARK: Maintenance & health

    private static func penaltyText(_ value: Double?) -> ReportCell {
        guard let value else { return .text("Not scored") }
        return .text(value < 0.005 ? "0" : "−\(VitalScoreEngine.format(value))")
    }

    private static func maintenanceHealth(
        vehicles: [Vehicle], logs: [MaintenanceLog], period: ReportPeriod, now: Date
    ) -> (metrics: [ReportMetric], tables: [ReportTable]) {
        let scored = vehicles.map { (vehicle: $0, result: $0.vitalScore) }
            .sorted { ($0.result.score ?? 101) < ($1.result.score ?? 101) }
        let scores = scored.compactMap(\.result.score)
        let average = scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count)
        let needsAttention = scored.filter { $0.vehicle.hasActiveSafetyHold || ($0.result.score ?? 100) < 70 }.count
        let pings = ScheduleServicePingProvider().pings(for: vehicles)
        let spend = logs.reduce(0) { $0 + $1.cost }

        let metrics = [
            ReportMetric(label: "Services Recorded", value: .integer(logs.count), isHighlighted: true),
            ReportMetric(label: "Maintenance Spend", value: .currency(spend)),
            ReportMetric(label: "Services Due or Overdue", value: .integer(pings.filter { $0.status >= .due }.count)),
            ReportMetric(label: "Due Within 30 Days", value: .integer(pings.filter { $0.status == .approaching || $0.status == .urgent }.count)),
            ReportMetric(label: "Vehicles Needing Attention", value: .integer(needsAttention)),
            ReportMetric(label: "Average Condition Score", value: average.map { ReportCell.text(VitalScoreEngine.format($0.rounded())) } ?? .text("—"))
        ]

        // Current scores with change since the first stored score in the period.
        let scoreRows = scored.map { item -> [ReportCell] in
            let history = item.vehicle.vitalScoreRecords
                .filter { period.contains($0.computedAt) && $0.score != nil }
                .sorted { $0.computedAt < $1.computedAt }
            var change: ReportCell = .text("—")
            if let first = history.first?.score, let current = item.result.score {
                let delta = current - first
                change = .text(delta == 0 ? "0" : (delta > 0 ? "+\(delta)" : "\(delta)"))
            }
            let statusText = item.result.status.title + (item.result.confidence == .provisional ? " (provisional)" : "")
            return [
                .text(item.vehicle.registrationNumber),
                item.result.score.map { ReportCell.integer($0) } ?? .text("—"),
                .text(item.vehicle.hasActiveSafetyHold ? "SAFETY HOLD · " + statusText : statusText),
                .percent(item.result.coverage / 100),
                change
            ]
        }
        let scoreTable = ReportTable(
            title: "Condition Scores",
            columns: [
                ReportColumn(title: "Vehicle", weight: 1.4),
                ReportColumn(title: "Score", weight: 0.7, isNumeric: true),
                ReportColumn(title: "Status", weight: 2.4),
                ReportColumn(title: "Coverage", weight: 0.9, isNumeric: true),
                ReportColumn(title: "Change", weight: 0.8, isNumeric: true)
            ],
            rows: scoreRows
        )

        let records = vehicles
            .flatMap { vehicle in vehicle.vitalScoreRecords.map { (vehicle: vehicle, record: $0) } }
            .filter { period.contains($0.record.computedAt) }
            .sorted { $0.record.computedAt > $1.record.computedAt }
        let historyTable = ReportTable(
            title: "Condition Score History",
            columns: [
                ReportColumn(title: "Date", weight: 1.1),
                ReportColumn(title: "Vehicle", weight: 1.3),
                ReportColumn(title: "Score", weight: 0.6, isNumeric: true),
                ReportColumn(title: "Maint.", weight: 0.8, isNumeric: true),
                ReportColumn(title: "Fuel", weight: 0.8, isNumeric: true),
                ReportColumn(title: "Insp.", weight: 0.8, isNumeric: true),
                ReportColumn(title: "Repairs", weight: 0.8, isNumeric: true),
                ReportColumn(title: "Trigger", weight: 1.6)
            ],
            rows: records.map { item -> [ReportCell] in
                [
                    .date(item.record.computedAt),
                    .text(item.vehicle.registrationNumber),
                    item.record.score.map { ReportCell.integer($0) } ?? .text("—"),
                    penaltyText(item.record.maintenancePenalty),
                    penaltyText(item.record.fuelPenalty),
                    penaltyText(item.record.inspectionPenalty),
                    penaltyText(item.record.repairPenalty),
                    .text(item.record.trigger)
                ]
            }
        )

        let sortedLogs = logs.sorted { $0.date > $1.date }
        let serviceTable = ReportTable(
            title: "Service History",
            columns: [
                ReportColumn(title: "Date", weight: 1.1),
                ReportColumn(title: "Vehicle", weight: 1.3),
                ReportColumn(title: "Work", weight: 2.4),
                ReportColumn(title: "Provider", weight: 1.4),
                ReportColumn(title: "Verification", weight: 1.3),
                ReportColumn(title: "Cost", weight: 1.0, isNumeric: true)
            ],
            rows: sortedLogs.map { log -> [ReportCell] in
                let work = log.componentNames.isEmpty ? log.descriptionText : log.componentNames.joined(separator: ", ")
                return [
                    .date(log.date),
                    .text(vehicleName(log.vehicle)),
                    .text(work),
                    .text(log.vendorName),
                    .text(log.verification.isVerified ? log.verification.title : "Pending"),
                    .currency(log.cost)
                ]
            },
            totals: [.text("Total"), .text(""), .text(""), .text(""), .text(""), .currency(spend)]
        )

        var scheduled: [String: Double] = [:]
        var repairs: [String: Double] = [:]
        for log in logs {
            let name = vehicleName(log.vehicle)
            if log.serviceType == .repair {
                repairs[name, default: 0] += log.cost
            } else {
                scheduled[name, default: 0] += log.cost
            }
        }
        let spendNames = Set(scheduled.keys).union(repairs.keys).sorted {
            (scheduled[$0] ?? 0) + (repairs[$0] ?? 0) > (scheduled[$1] ?? 0) + (repairs[$1] ?? 0)
        }
        let spendTable = ReportTable(
            title: "Maintenance Spend by Vehicle",
            columns: [
                ReportColumn(title: "Vehicle", weight: 1.6),
                ReportColumn(title: "Servicing", weight: 1.3, isNumeric: true),
                ReportColumn(title: "Repairs", weight: 1.3, isNumeric: true),
                ReportColumn(title: "Total", weight: 1.3, isNumeric: true)
            ],
            rows: spendNames.map { name -> [ReportCell] in
                let s = scheduled[name] ?? 0
                let r = repairs[name] ?? 0
                return [.text(name), .currency(s), .currency(r), .currency(s + r)]
            },
            totals: [.text("Total"), .currency(scheduled.values.reduce(0, +)),
                     .currency(repairs.values.reduce(0, +)), .currency(spend)]
        )

        let openFaults = vehicles
            .flatMap { vehicle in vehicle.unresolvedFaults.map { (vehicle: vehicle, fault: $0) } }
            .sorted { $0.fault.severity.value > $1.fault.severity.value }
        let faultTable = ReportTable(
            title: "Open Faults",
            columns: [
                ReportColumn(title: "Vehicle", weight: 1.3),
                ReportColumn(title: "Category", weight: 1.2),
                ReportColumn(title: "Severity", weight: 0.9),
                ReportColumn(title: "Description", weight: 2.4),
                ReportColumn(title: "Days open", weight: 0.9, isNumeric: true),
                ReportColumn(title: "Status", weight: 1.4)
            ],
            rows: openFaults.map { item -> [ReportCell] in
                [
                    .text(item.vehicle.registrationNumber),
                    .text(item.fault.category.title),
                    .text(item.fault.severity.title),
                    .text(item.fault.descriptionText),
                    .integer(item.fault.daysOpen(asOf: now)),
                    .text(item.fault.status.title)
                ]
            }
        )

        // Parts, fluids and labour from the service records' specification sections.
        let lineRows = sortedLogs.flatMap { log in
            log.lineItems.map { item -> [ReportCell] in
                [.date(log.date), .text(vehicleName(log.vehicle)), .text(item.kind.title),
                 .text(item.name), .text(item.partNumber), .text(item.quantity.formatted()), .currency(item.amount)]
            }
        }
        let lineTotal = sortedLogs.flatMap(\.lineItems).reduce(0) { $0 + $1.amount }
        let partsTable = ReportTable(
            title: "Parts, Fluids & Labour",
            columns: [
                ReportColumn(title: "Date", weight: 1.0),
                ReportColumn(title: "Vehicle", weight: 1.2),
                ReportColumn(title: "Type", weight: 0.9),
                ReportColumn(title: "Item", weight: 2.0),
                ReportColumn(title: "Part No.", weight: 1.1),
                ReportColumn(title: "Qty", weight: 0.5, isNumeric: true),
                ReportColumn(title: "Amount", weight: 1.0, isNumeric: true)
            ],
            rows: lineRows,
            totals: lineRows.isEmpty ? nil : [.text("Total"), .text(""), .text(""), .text(""), .text(""), .text(""), .currency(lineTotal)]
        )

        // Where every component stands now.
        let componentRows = vehicles.flatMap { vehicle in
            vehicle.activeSchedules.sorted { $0.displayName < $1.displayName }.map { schedule -> [ReportCell] in
                let evaluation = MaintenanceManager.evaluation(for: schedule, vehicle: vehicle, now: now)
                let remaining = [
                    evaluation.remainingKm.map { $0 >= 0 ? "\(ServicePing.km($0)) left" : "\(ServicePing.km(-$0)) over" },
                    evaluation.remainingDays.map { $0 >= 0 ? "\($0)d left" : "\(-$0)d late" }
                ].compactMap { $0 }.joined(separator: " · ")
                return [.text(vehicle.registrationNumber), .text(schedule.displayName), .date(schedule.lastServiceDate),
                        .text(remaining.isEmpty ? "—" : remaining), .text(evaluation.status.title),
                        .text(schedule.intervalSource == .manufacturer ? "Maker" : schedule.intervalSource == .suggested ? "Suggested" : "Custom")]
            }
        }
        let componentTable = ReportTable(
            title: "Component Service Status",
            columns: [
                ReportColumn(title: "Vehicle", weight: 1.2),
                ReportColumn(title: "Component", weight: 1.5),
                ReportColumn(title: "Last Done", weight: 1.1),
                ReportColumn(title: "Remaining", weight: 1.8),
                ReportColumn(title: "Status", weight: 0.9),
                ReportColumn(title: "Interval", weight: 0.9)
            ],
            rows: componentRows
        )

        return (metrics, [serviceTable, partsTable, componentTable, spendTable, faultTable, scoreTable, historyTable])
    }
}
