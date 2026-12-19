import UIKit

enum ReportExportFormat {
    case excel
    case pdf

    var fileExtension: String {
        switch self {
        case .excel: "xlsx"
        case .pdf: "pdf"
        }
    }
}

enum ReportExporter {
    /// Writes the report to a temporary file and returns its URL, ready to hand to a share sheet.
    static func export(_ report: FinancialReport, as format: ReportExportFormat) throws -> URL {
        let data: Data
        switch format {
        case .excel: data = excelData(for: report)
        case .pdf: data = PDFReportRenderer.render(report)
        }

        let directory = FileManager.default.temporaryDirectory.appending(path: "Reports", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: directory)   // keep only the latest export
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(report.fileBaseName).\(format.fileExtension)")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    // MARK: Excel

    static func excelData(for report: FinancialReport) -> Data {
        typealias Cell = XLSXWriter.Cell

        var summary: [[Cell]] = [
            [Cell(value: .text(report.companyName), style: .title)],
            [Cell(value: .text(report.heading), style: .bold)],
            [Cell(value: .text("Period: \(report.period.rawValue) (\(report.period.rangeDescription))"), style: .subtle)],
            [Cell(value: .text("Generated: \(report.generatedAt.formatted(date: .abbreviated, time: .shortened))"), style: .subtle)],
            [],
            [Cell(value: .text("Metric"), style: .header), Cell(value: .text("Value"), style: .header)]
        ]
        for metric in report.metrics {
            summary.append([
                Cell(value: .text(metric.label), style: metric.isHighlighted ? .bold : .normal),
                cell(metric.value, bold: metric.isHighlighted)
            ])
        }
        if !report.notes.isEmpty {
            summary.append([])
            for note in report.notes {
                summary.append([Cell(value: .text(note), style: .subtle)])
            }
        }

        var sheets = [XLSXWriter.Sheet(name: "Summary", rows: summary, columnWidths: [34, 20])]

        for table in report.tables {
            var rows: [[Cell]] = [table.columns.map { Cell(value: .text($0.title), style: .header) }]
            rows += table.rows.map { row in row.map { cell($0, bold: false) } }
            if let totals = table.totals {
                rows.append(totals.map { cell($0, bold: true) })
            }
            let widths = table.columns.map { max($0.weight * 11, Double($0.title.count) + 4) }
            sheets.append(XLSXWriter.Sheet(name: table.title, rows: rows, columnWidths: widths))
        }

        return XLSXWriter.data(for: sheets)
    }

    private static func cell(_ value: ReportCell, bold: Bool) -> XLSXWriter.Cell {
        switch value {
        case .text(let text):
            XLSXWriter.Cell(value: text.isEmpty ? .empty : .text(text), style: bold ? .bold : .normal)
        case .currency(let amount):
            XLSXWriter.Cell(value: .number(amount), style: bold ? .boldCurrency : .currency)
        case .integer(let count):
            XLSXWriter.Cell(value: .number(Double(count)), style: bold ? .boldInteger : .integer)
        case .percent(let fraction):
            XLSXWriter.Cell(value: .number(fraction), style: bold ? .boldPercent : .percent)
        case .date(let date):
            XLSXWriter.Cell(value: .date(date), style: .date)
        }
    }
}

// MARK: - PDF

enum PDFReportRenderer {
    static func render(_ report: FinancialReport) -> Data {
        let pageRect = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)   // A4 in points
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: "\(report.companyName) – \(report.heading)",
            kCGPDFContextAuthor as String: report.companyName,
            kCGPDFContextCreator as String: "FleetPulse"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)
        return renderer.pdfData { context in
            let writer = PDFPageWriter(context: context, pageRect: pageRect, report: report)
            writer.drawReport()
        }
    }
}

private final class PDFPageWriter {
    private let context: UIGraphicsPDFRendererContext
    private let pageRect: CGRect
    private let report: FinancialReport
    private let margin: CGFloat = 36
    private let rowHeight: CGFloat = 18
    private var y: CGFloat = 0
    private var pageNumber = 0

    private let ink = UIColor(white: 0.1, alpha: 1)
    private let muted = UIColor(white: 0.42, alpha: 1)
    private let rule = UIColor(white: 0.85, alpha: 1)
    private let headerFill = UIColor(red: 0.91, green: 0.93, blue: 0.97, alpha: 1)
    private let stripeFill = UIColor(white: 0.97, alpha: 1)

    init(context: UIGraphicsPDFRendererContext, pageRect: CGRect, report: FinancialReport) {
        self.context = context
        self.pageRect = pageRect
        self.report = report
    }

    private var contentWidth: CGFloat { pageRect.width - margin * 2 }
    private var bottomLimit: CGFloat { pageRect.height - margin - 22 }

    func drawReport() {
        beginPage()
        drawTitleBlock()
        drawMetrics()
        for table in report.tables {
            drawTable(table)
        }
        for note in report.notes {
            paragraph(note, font: .italicSystemFont(ofSize: 8.5), color: muted)
        }
    }

    // MARK: Pages

    private func beginPage() {
        context.beginPage()
        pageNumber += 1
        y = margin
        let footerY = pageRect.height - margin + 4
        text("\(report.companyName) · \(report.heading)", font: .systemFont(ofSize: 8), color: muted,
             in: CGRect(x: margin, y: footerY, width: contentWidth * 0.7, height: 12))
        text("Page \(pageNumber)", font: .systemFont(ofSize: 8), color: muted,
             in: CGRect(x: margin, y: footerY, width: contentWidth, height: 12), alignment: .right)
    }

    /// Starts a new page if `height` doesn't fit. Returns true when a page break happened.
    @discardableResult
    private func ensureSpace(_ height: CGFloat) -> Bool {
        guard y + height > bottomLimit else { return false }
        beginPage()
        return true
    }

    // MARK: Blocks

    private func drawTitleBlock() {
        paragraph(report.companyName, font: .boldSystemFont(ofSize: 20), spacingAfter: 2)
        paragraph(report.heading, font: .systemFont(ofSize: 14, weight: .semibold), spacingAfter: 4)
        paragraph(
            "\(report.period.rawValue) · \(report.period.rangeDescription) · Generated \(report.generatedAt.formatted(date: .abbreviated, time: .shortened))",
            font: .systemFont(ofSize: 9), color: muted, spacingAfter: 10
        )
        line(at: y)
        y += 12
    }

    private func drawMetrics() {
        let columns = 2
        let gap: CGFloat = 10
        let boxWidth = (contentWidth - gap * CGFloat(columns - 1)) / CGFloat(columns)
        let boxHeight: CGFloat = 40

        for (index, metric) in report.metrics.enumerated() {
            let column = index % columns
            if column == 0 {
                if index > 0 { y += boxHeight + gap }
                ensureSpace(boxHeight)
            }
            let box = CGRect(x: margin + CGFloat(column) * (boxWidth + gap), y: y, width: boxWidth, height: boxHeight)
            fill(box, with: metric.isHighlighted ? headerFill : stripeFill)
            text(metric.label, font: .systemFont(ofSize: 8.5), color: muted, in: box.insetBy(dx: 8, dy: 6))
            text(metric.value.displayText, font: .boldSystemFont(ofSize: 14), color: ink,
                 in: CGRect(x: box.minX + 8, y: box.minY + 18, width: box.width - 16, height: 18))
        }
        if !report.metrics.isEmpty { y += boxHeight }
        y += 18
    }

    private func drawTable(_ table: ReportTable) {
        let totalWeight = table.columns.reduce(0) { $0 + $1.weight }
        let widths = table.columns.map { CGFloat($0.weight / max(totalWeight, 0.0001)) * contentWidth }

        ensureSpace(22 + rowHeight * 2)
        paragraph(table.title, font: .boldSystemFont(ofSize: 11.5), spacingAfter: 6)
        drawHeaderRow(table, widths: widths)

        if table.rows.isEmpty {
            paragraph("No records for this period.", font: .systemFont(ofSize: 9), color: muted, spacingAfter: 14)
            return
        }

        for (index, row) in table.rows.enumerated() {
            if ensureSpace(rowHeight) { drawHeaderRow(table, widths: widths) }
            if index % 2 == 1 {
                fill(CGRect(x: margin, y: y, width: contentWidth, height: rowHeight), with: stripeFill)
            }
            drawCells(row, table: table, widths: widths, font: .systemFont(ofSize: 8.5))
            y += rowHeight
        }

        if let totals = table.totals {
            if ensureSpace(rowHeight) { drawHeaderRow(table, widths: widths) }
            line(at: y)
            drawCells(totals, table: table, widths: widths, font: .boldSystemFont(ofSize: 8.5))
            y += rowHeight
        }
        y += 16
    }

    private func drawHeaderRow(_ table: ReportTable, widths: [CGFloat]) {
        fill(CGRect(x: margin, y: y, width: contentWidth, height: rowHeight), with: headerFill)
        var x = margin
        for (index, column) in table.columns.enumerated() {
            text(column.title, font: .boldSystemFont(ofSize: 8.5), color: ink,
                 in: CGRect(x: x + 4, y: y + 4, width: widths[index] - 8, height: rowHeight - 4),
                 alignment: column.isNumeric ? .right : .left)
            x += widths[index]
        }
        y += rowHeight
    }

    private func drawCells(_ cells: [ReportCell], table: ReportTable, widths: [CGFloat], font: UIFont) {
        var x = margin
        for (index, cell) in cells.enumerated() where index < widths.count {
            text(cell.displayText, font: font, color: ink,
                 in: CGRect(x: x + 4, y: y + 4, width: widths[index] - 8, height: rowHeight - 4),
                 alignment: table.columns[index].isNumeric ? .right : .left)
            x += widths[index]
        }
    }

    // MARK: Primitives

    private func paragraph(_ string: String, font: UIFont, color: UIColor? = nil, spacingAfter: CGFloat = 4) {
        let attrs = attributes(font: font, color: color ?? ink, alignment: .left, truncate: false)
        let bounds = (string as NSString).boundingRect(
            with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin],
            attributes: attrs,
            context: nil
        )
        let height = ceil(bounds.height)
        ensureSpace(height)
        (string as NSString).draw(
            with: CGRect(x: margin, y: y, width: contentWidth, height: height),
            options: [.usesLineFragmentOrigin],
            attributes: attrs,
            context: nil
        )
        y += height + spacingAfter
    }

    private func text(_ string: String, font: UIFont, color: UIColor, in rect: CGRect, alignment: NSTextAlignment = .left) {
        (string as NSString).draw(
            with: rect,
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: attributes(font: font, color: color, alignment: alignment, truncate: true),
            context: nil
        )
    }

    private func attributes(font: UIFont, color: UIColor, alignment: NSTextAlignment, truncate: Bool) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = truncate ? .byTruncatingTail : .byWordWrapping
        return [.font: font, .foregroundColor: color, .paragraphStyle: style]
    }

    private func fill(_ rect: CGRect, with color: UIColor) {
        context.cgContext.setFillColor(color.cgColor)
        context.cgContext.fill(rect)
    }

    private func line(at lineY: CGFloat) {
        let cg = context.cgContext
        cg.setStrokeColor(rule.cgColor)
        cg.setLineWidth(0.75)
        cg.move(to: CGPoint(x: margin, y: lineY))
        cg.addLine(to: CGPoint(x: pageRect.width - margin, y: lineY))
        cg.strokePath()
    }
}
