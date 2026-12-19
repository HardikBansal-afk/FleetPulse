import SwiftUI
import SwiftData

struct FinancialReportView: View {
    let kind: ReportKind
    /// Set for a vehicle-wise report.
    var vehicle: Vehicle? = nil

    @Query private var vehicles: [Vehicle]
    @Query private var trips: [Trip]
    @Query private var logs: [MaintenanceLog]
    @Query private var expenses: [Expense]
    @Query private var organizations: [Organization]

    @State private var period: ReportPeriod = .allTime
    @State private var exportFile: ExportedFile?
    @State private var exportError: String?

    /// Rows shown on screen per table; the downloaded file always contains every row.
    private let onScreenRowLimit = 100

    private func makeReport() -> FinancialReport {
        FinancialReportBuilder.build(
            kind: kind,
            period: period,
            companyName: organizations.first?.name ?? "FleetPulse",
            vehicles: vehicles,
            trips: trips,
            logs: logs,
            expenses: expenses,
            vehicle: vehicle
        )
    }

    var body: some View {
        let report = makeReport()

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                periodHeader
                metricsGrid(report.metrics)
                ForEach(report.tables) { table in
                    ReportTableCard(table: table, rowLimit: onScreenRowLimit)
                }
                ForEach(report.notes, id: \.self) { note in
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(vehicle.map { "\(kind.shortTitle) · \($0.registrationNumber)" } ?? kind.shortTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Excel (.xlsx)", systemImage: "tablecells") { export(report, as: .excel) }
                    Button("PDF", systemImage: "doc.richtext") { export(report, as: .pdf) }
                } label: {
                    Label("Download", systemImage: "square.and.arrow.down")
                }
            }
        }
        .sheet(item: $exportFile) { file in
            ActivityView(items: [file.url])
                .presentationDetents([.medium, .large])
        }
        .alert(
            "Couldn't Create Report",
            isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(exportError ?? "")
        }
    }

    // MARK: Sections

    private var periodHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(period.rawValue)
                    .font(.headline)
                Text(period.rangeDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Period", selection: $period) {
                ForEach(ReportPeriod.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.menu)
        }
        .cardStyle()
    }

    private func metricsGrid(_ metrics: [ReportMetric]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(metrics) { metric in
                VStack(alignment: .leading, spacing: 4) {
                    Text(metric.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(metric.value.displayText)
                        .font((metric.isHighlighted ? Font.title3 : Font.headline).weight(.bold).monospacedDigit())
                        .foregroundStyle(tint(for: metric))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func tint(for metric: ReportMetric) -> Color {
        guard metric.isHighlighted else { return .primary }
        switch kind {
        case .revenue: return Theme.good
        case .expenditure: return Theme.caution
        case .profit:
            if case .currency(let value) = metric.value { return value >= 0 ? Theme.good : Theme.caution }
            return .primary
        case .maintenance:
            return .primary
        }
    }

    // MARK: Export

    private func export(_ report: FinancialReport, as format: ReportExportFormat) {
        do {
            exportFile = ExportedFile(url: try ReportExporter.export(report, as: format))
        } catch {
            exportError = error.localizedDescription
        }
    }
}

// MARK: - Table card

private struct ReportTableCard: View {
    let table: ReportTable
    let rowLimit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(table.title)
                .font(.headline)

            if table.rows.isEmpty {
                Text("No records for this period.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                        GridRow {
                            ForEach(table.columns.indices, id: \.self) { index in
                                Text(table.columns[index].title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .gridColumnAlignment(table.columns[index].isNumeric ? .trailing : .leading)
                            }
                        }
                        Divider()
                        ForEach(Array(table.rows.prefix(rowLimit).enumerated()), id: \.offset) { _, row in
                            cellsRow(row, bold: false)
                        }
                        if let totals = table.totals {
                            Divider()
                            cellsRow(totals, bold: true)
                        }
                    }
                }

                if table.rows.count > rowLimit {
                    Text("Showing \(rowLimit) of \(table.rows.count) rows. Download the report for the full list.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .cardStyle()
    }

    private func cellsRow(_ cells: [ReportCell], bold: Bool) -> some View {
        GridRow {
            ForEach(cells.indices, id: \.self) { index in
                Text(cells[index].displayText)
                    .font(.subheadline.weight(bold ? .semibold : .regular).monospacedDigit())
                    .lineLimit(1)
                    .frame(maxWidth: index < table.columns.count && table.columns[index].weight > 2 ? 220 : nil,
                           alignment: .leading)
            }
        }
    }
}

#Preview {
    NavigationStack {
        FinancialReportView(kind: .profit)
    }
    .modelContainer(SampleData.previewContainer)
}
