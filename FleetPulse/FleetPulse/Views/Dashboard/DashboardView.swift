import SwiftUI
import SwiftData
import Charts

struct DashboardView: View {
    @Environment(\.modelContext) private var context
    @Environment(ServicePingCenter.self) private var pingCenter
    @Query private var vehicles: [Vehicle]
    @Query private var trips: [Trip]
    @Query private var logs: [MaintenanceLog]
    @Query private var expenses: [Expense]
    @Query private var organizations: [Organization]

    @State private var confirmClearDemo = false
    @State private var pingFilter: ServicePingListView.Filter?
    @State private var showQuickScan = false
    @State private var showNewTrip = false
    @State private var showAddVehicle = false
    @State private var serviceVehicle: Vehicle?
    @State private var heldVehicle: Vehicle?

    private struct MonthlyPoint: Identifiable {
        let id = UUID()
        let month: Date
        let series: String
        let amount: Double
    }

    // MARK: Fleet-wide numbers

    private var totalRevenue: Double {
        trips.filter { $0.status == .completed }.reduce(0) { $0 + $1.freightRevenue }
    }

    private var maintenanceSpend: Double {
        logs.reduce(0) { $0 + $1.cost }
    }

    private var tripSpend: Double {
        expenses.filter { $0.isApproved }.reduce(0) { $0 + $1.amount }
    }

    private var totalExpenditure: Double { maintenanceSpend + tripSpend }
    private var netProfit: Double { totalRevenue - totalExpenditure }

    private var activeVehicles: Int {
        vehicles.filter { $0.status == .readyForTrip || $0.status == .onTrip }.count
    }

    private var vehiclesOnTrip: Int {
        vehicles.filter { $0.status == .onTrip }.count
    }

    private var rankedVehicles: [Vehicle] {
        vehicles.sorted { $0.netProfit > $1.netProfit }
    }

    private var pendingApprovals: Int {
        expenses.filter { !$0.isApproved }.count
    }

    // MARK: Monthly series (last six months)

    private var monthlyData: [MonthlyPoint] {
        let calendar = Calendar.current
        let thisMonth = calendar.dateInterval(of: .month, for: .now)?.start ?? .now
        let months = (0..<6).reversed().compactMap {
            calendar.date(byAdding: .month, value: -$0, to: thisMonth)
        }

        func monthStart(_ date: Date) -> Date {
            calendar.dateInterval(of: .month, for: date)?.start ?? date
        }

        var earnings: [Date: Double] = [:]
        var spend: [Date: Double] = [:]

        for trip in trips where trip.status == .completed {
            earnings[monthStart(trip.endDate ?? trip.startDate), default: 0] += trip.freightRevenue
        }
        for log in logs {
            spend[monthStart(log.date), default: 0] += log.cost
        }
        for expense in expenses where expense.isApproved {
            spend[monthStart(expense.date), default: 0] += expense.amount
        }

        return months.flatMap { month in
            [
                MonthlyPoint(month: month, series: "Earnings", amount: earnings[month] ?? 0),
                MonthlyPoint(month: month, series: "Spend", amount: spend[month] ?? 0)
            ]
        }
    }

    // MARK: Body

    var body: some View {
        let pings = pingCenter.pings(for: vehicles)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    safetyWarnings
                    if let organization = organizations.first, organization.isUsingDemoData {
                        demoBanner(organization)
                    }
                    quickActions
                    financeTiles
                    // Maintenance sits right above the earnings-vs-spend chart.
                    MaintenanceCard(
                        pings: pings,
                        vehicles: vehicles,
                        open: { pingFilter = $0 },
                        record: { serviceVehicle = $0 }
                    )
                    chartCard
                    vehiclePnLSection
                }
                .padding(Theme.Space.l)
            }
            .background(Theme.background)
            .navigationTitle(organizations.first?.name ?? "Dashboard")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ServicePingButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    RoleSwitcherButton()
                }
            }
            .navigationDestination(for: Vehicle.self) { vehicle in
                VehicleDetailView(vehicle: vehicle)
            }
            .navigationDestination(item: $heldVehicle) { vehicle in
                VehicleDetailView(vehicle: vehicle)
            }
            .navigationDestination(for: ReportKind.self) { kind in
                FinancialReportView(kind: kind)
            }
            .sheet(item: $pingFilter) { filter in
                ServicePingListView(initialFilter: filter)
            }
            .sheet(isPresented: $showQuickScan) {
                QuickScanView()
            }
            .sheet(isPresented: $showNewTrip) {
                CreateTripView()
            }
            .sheet(isPresented: $showAddVehicle) {
                VehicleFormView()
            }
            .sheet(item: $serviceVehicle) { vehicle in
                MaintenanceLogFormView(vehicle: vehicle)
            }
        }
    }

    /// Safety holds: one slim line that opens the vehicle (or the list, when several are held).
    @ViewBuilder
    private var safetyWarnings: some View {
        let held = vehicles.filter(\.hasActiveSafetyHold)
        if let first = held.first {
            let label = HStack(spacing: Theme.Space.s) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .font(.footnote)
                Text(held.count == 1 ? "\(first.registrationNumber) on safety hold" : "\(held.count) vehicles on safety hold")
                    .font(Theme.Font.detail.weight(.semibold))
                Text("· don't dispatch")
                    .font(Theme.Font.detail)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(Theme.alert)
            .padding(.horizontal, Theme.Space.m)
            .padding(.vertical, Theme.Space.s)
            .background(Theme.alertFill.opacity(0.6), in: Capsule())
            .contentShape(Capsule())

            if held.count == 1 {
                NavigationLink(value: first) { label }
                    .buttonStyle(.plain)
            } else {
                Menu {
                    ForEach(held) { vehicle in
                        Button(vehicle.registrationNumber) { heldVehicle = vehicle }
                    }
                } label: { label }
                    .buttonStyle(.plain)
            }
        }
    }

    // MARK: Sections

    private func demoBanner(_ organization: Organization) -> some View {
        HStack(spacing: Theme.Space.s) {
            Image(systemName: "sparkles")
                .foregroundStyle(Theme.accent)
            Text("Demo data")
                .font(Theme.Font.detail.weight(.semibold))
            InfoButton("You're exploring a sample \(organization.businessType.title.lowercased()) fleet. \"Use My Fleet\" deletes the samples and opens setup.", title: "Demo data")
            Spacer(minLength: Theme.Space.s)
            Button("Use My Fleet") { confirmClearDemo = true }
                .font(Theme.Font.badge)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, Theme.Space.m)
        .padding(.vertical, Theme.Space.xs)
        .background(Theme.goodFill.opacity(0.6), in: Capsule())
        .confirmationDialog("Clear demo data?", isPresented: $confirmClearDemo, titleVisibility: .visible) {
            Button("Clear & Set Up My Fleet", role: .destructive) {
                DemoMode.exit(for: organization, in: context)
                pingCenter.reset()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All demo vehicles, crew, trips and documents will be deleted, and setup will open so you can add your own.")
        }
    }

    /// Quick Scan leads; New Trip and Add Vehicle sit beside it.
    private var quickActions: some View {
        HStack(spacing: Theme.Space.s) {
            Button { showQuickScan = true } label: {
                HStack(spacing: Theme.Space.m) {
                    Image(systemName: "text.viewfinder")
                        .font(.title2.weight(.semibold))
                    VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                        Text("Quick Scan")
                            .font(Theme.Font.rowTitle)
                        Text("Bill, invoice or paper")
                            .font(.caption2)
                            .opacity(0.85)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white)
                .padding(Theme.Space.m)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            }
            .accessibilityHint("Scan a fuel receipt, service invoice or vehicle paper and fill the form automatically")

            actionTile("New Trip", "road.lanes") { showNewTrip = true }
            actionTile("Add Vehicle", "plus") { showAddVehicle = true }
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func actionTile(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: Theme.Space.xs) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.accent)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(width: 76)
            .frame(maxHeight: .infinity)
            .padding(.vertical, Theme.Space.m)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
    }

    /// Revenue, expenditure and profit in one compact row; each opens its report.
    private var financeTiles: some View {
        HStack(spacing: 10) {
            NavigationLink(value: ReportKind.revenue) {
                FinanceTile(
                    title: "Revenue",
                    amount: totalRevenue,
                    symbol: "banknote.fill",
                    tint: Theme.good,
                    note: "\(trips.filter { $0.status == .completed }.count) trips"
                )
            }
            NavigationLink(value: ReportKind.expenditure) {
                FinanceTile(
                    title: "Expenditure",
                    amount: totalExpenditure,
                    symbol: "creditcard.fill",
                    tint: Theme.caution,
                    note: pendingApprovals > 0 ? "\(pendingApprovals) to approve" : nil
                )
            }
            NavigationLink(value: ReportKind.profit) {
                FinanceTile(
                    title: netProfit >= 0 ? "Profit" : "Loss",
                    amount: netProfit,
                    symbol: netProfit >= 0 ? "chart.line.uptrend.xyaxis" : "chart.line.downtrend.xyaxis",
                    tint: netProfit >= 0 ? Theme.good : Theme.caution,
                    note: totalRevenue > 0 ? "\((netProfit / totalRevenue).formatted(.percent.precision(.fractionLength(0)))) margin" : nil
                )
            }
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: Theme.Space.xs) {
                Text("Earnings vs Spend")
                    .font(Theme.Font.section)
                InfoButton("Last six months. Spend includes maintenance and approved trip expenses. Tap Revenue, Expenditure or Profit above for full reports.", title: "Earnings vs Spend")
            }

            Chart(monthlyData) { point in
                BarMark(
                    x: .value("Month", point.month, unit: .month),
                    y: .value("Amount", point.amount)
                )
                .foregroundStyle(by: .value("Type", point.series))
                .position(by: .value("Type", point.series))
            }
            .chartForegroundStyleScale(["Earnings": Theme.good, "Spend": Theme.caution])
            .chartXAxis {
                AxisMarks(values: .stride(by: .month)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated))
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(amount.compact)
                        }
                    }
                }
            }
            .frame(height: 180)
            .accessibilityLabel("Monthly earnings versus spend for the last six months")
        }
        .cardStyle()
    }

    private var vehiclePnLSection: some View {
        let shown = Array(rankedVehicles.prefix(5))
        // One scale for every row, so bar lengths compare across vehicles.
        let scale = max(rankedVehicles.map { max($0.totalEarnings, $0.totalMaintenanceCost + $0.totalTripExpenses) }.max() ?? 0, 1)

        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.xs) {
                Text("Vehicle-wise P&L")
                    .font(Theme.Font.section)
                InfoButton("Each vehicle's earnings from completed trips against its spend (maintenance plus approved trip bills). Bars share one scale, so you can compare vehicles. Tap a vehicle for details.", title: "Vehicle-wise P&L")
                Spacer()
                if vehicles.count > shown.count {
                    NavigationLink("See all") {
                        ScrollView {
                            PnLCard(vehicles: rankedVehicles, scale: scale)
                                .padding(Theme.Space.l)
                        }
                        .background(Theme.background)
                        .navigationTitle("Vehicle-wise P&L")
                    }
                    .font(Theme.Font.detail)
                }
            }

            if vehicles.isEmpty {
                ContentUnavailableView(
                    "No Vehicles Yet",
                    systemImage: "truck.box",
                    description: Text("Add vehicles in the Fleet tab to see profit and loss.")
                )
            } else {
                PnLCard(vehicles: shown, scale: scale)
            }
        }
    }
}

/// All vehicles' P&L in one card, ranked by profit.
private struct PnLCard: View {
    let vehicles: [Vehicle]
    let scale: Double

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.m) {
                legend(Theme.good, "Earnings")
                legend(Theme.caution, "Spend")
                Spacer()
            }
            .padding(.horizontal, Theme.Space.m)
            .padding(.top, Theme.Space.m)
            .padding(.bottom, Theme.Space.xs)

            ForEach(Array(vehicles.enumerated()), id: \.element.id) { index, vehicle in
                if index > 0 { Divider().padding(.leading, Theme.Space.m) }
                NavigationLink(value: vehicle) {
                    VehiclePLRow(vehicle: vehicle, scale: scale)
                        .padding(.horizontal, Theme.Space.m)
                        .padding(.vertical, Theme.Space.m)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }

    private func legend(_ color: Color, _ title: String) -> some View {
        HStack(spacing: Theme.Space.xs) {
            Capsule().fill(color).frame(width: 12, height: 6)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: - P&L row

private struct VehiclePLRow: View {
    let vehicle: Vehicle
    /// Largest earnings or spend across the fleet, so bars compare between rows.
    var scale: Double = 1

    private var spend: Double { vehicle.totalMaintenanceCost + vehicle.totalTripExpenses }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.m) {
                VehicleIcon(type: vehicle.vehicleType, fuel: vehicle.fuelType, size: 36)
                VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                    Text(vehicle.registrationNumber)
                        .font(Theme.Font.rowTitle)
                    Text(vehicle.makeModel)
                        .font(Theme.Font.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: Theme.Space.xxs) {
                    Text(vehicle.netProfit.inrCompact)
                        .font(Theme.Font.number)
                        .foregroundStyle(vehicle.netProfit >= 0 ? Theme.good : Theme.caution)
                    Text(vehicle.netProfit >= 0 ? "Profit" : "Loss")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }

            // Earnings vs spend, on the fleet-wide scale.
            VStack(spacing: 3) {
                bar(vehicle.totalEarnings, Theme.good)
                bar(spend, Theme.caution)
            }
            .padding(.leading, 48)

            HStack(spacing: Theme.Space.m) {
                figure("Earned", vehicle.totalEarnings)
                figure("Maintenance", vehicle.totalMaintenanceCost)
                figure("Trip bills", vehicle.totalTripExpenses)
            }
            .padding(.leading, 48)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(vehicle.registrationNumber). Earned \(vehicle.totalEarnings.inr), maintenance \(vehicle.totalMaintenanceCost.inr), trip bills \(vehicle.totalTripExpenses.inr). \(vehicle.netProfit >= 0 ? "Profit" : "Loss") \(vehicle.netProfit.inr).")
    }

    private func bar(_ value: Double, _ color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.neutralFill)
                Capsule()
                    .fill(color)
                    .frame(width: max(geo.size.width * CGFloat(min(value / scale, 1)), value > 0 ? 4 : 0))
            }
        }
        .frame(height: 6)
    }

    private func figure(_ label: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value.inrCompact)
                .font(Theme.Font.caption.weight(.semibold).monospacedDigit())
        }
    }
}

// MARK: - Maintenance (headline card)

private struct MaintenanceCard: View {
    let pings: [ServicePing]
    let vehicles: [Vehicle]
    let open: (ServicePingListView.Filter) -> Void
    let record: (Vehicle) -> Void

    var body: some View {
        let dueNow = pings.filter(\.isAlert).count
        let comingUp = pings.filter { !$0.isAlert }.count
        let busy = Set(pings.map(\.vehicleID))
        let onTrack = vehicles.filter { !$0.activeSchedules.isEmpty && !busy.contains($0.id) }.count

        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack {
                Text("Maintenance")
                    .font(Theme.Font.section)
                Spacer()
                Button("See all") { open(.all) }
                    .font(Theme.Font.detail)
            }

            HStack(spacing: Theme.Space.s) {
                countButton(dueNow, "Due now", Theme.alert) { open(.dueOverdue) }
                countButton(comingUp, "Coming up", Theme.caution) { open(.all) }
                countButton(onTrack, "On track", Theme.good) { open(.all) }
            }

            ForEach(pings.prefix(2)) { ping in
                Button {
                    if let vehicle = vehicles.first(where: { $0.id == ping.vehicleID }) { record(vehicle) }
                } label: {
                    HStack(spacing: Theme.Space.s) {
                        Image(systemName: ping.status.symbol)
                            .foregroundStyle(ping.status.color)
                            .frame(width: 20)
                        Text("\(ping.registration) · \(ping.component)")
                            .font(Theme.Font.detail)
                            .lineLimit(1)
                        Spacer(minLength: Theme.Space.s)
                        Text(ping.isAlert ? ping.status.title : (ping.remainingSummary.components(separatedBy: " · ").first ?? ""))
                            .font(Theme.Font.caption.weight(.medium))
                            .foregroundStyle(ping.status.color)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Record this service")
            }
        }
        .cardStyle()
    }

    private func countButton(_ count: Int, _ label: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: Theme.Space.xxs) {
                Text("\(count)")
                    .font(Theme.Font.number)
                    .foregroundStyle(count == 0 ? Color.secondary : tint)
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s)
            .background(count == 0 ? Theme.neutralFill : tint.pastelFill,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(count) \(label)")
    }
}

#Preview {
    DashboardView()
        .modelContainer(SampleData.previewContainer)
        .environment(AppSession())
        .environment(ServicePingCenter())
        .environment(CloudSync())
}
