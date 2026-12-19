import Foundation

/// Writes a minimal but valid Office Open XML workbook (.xlsx) without third-party dependencies.
/// Cells use inline strings, so no shared-strings table is needed.
nonisolated enum XLSXWriter {
    nonisolated enum Style: Int {
        case normal = 0
        case bold = 1
        case currency = 2
        case date = 3
        case boldCurrency = 4
        case title = 5
        case header = 6
        case percent = 7
        case boldPercent = 8
        case integer = 9
        case boldInteger = 10
        case subtle = 11
    }

    nonisolated enum Value {
        case text(String)
        case number(Double)
        case date(Date)
        case empty
    }

    nonisolated struct Cell {
        var value: Value
        var style: Style = .normal
    }

    nonisolated struct Sheet {
        var name: String
        var rows: [[Cell]]
        /// Column widths in Excel character units.
        var columnWidths: [Double] = []
    }

    static func data(for sheets: [Sheet]) -> Data {
        let names = uniqueSheetNames(sheets.map(\.name))
        var zip = ZipArchiveWriter()
        zip.add("[Content_Types].xml", contentTypes(sheetCount: sheets.count))
        zip.add("_rels/.rels", rootRelationships)
        zip.add("xl/workbook.xml", workbook(names: names))
        zip.add("xl/_rels/workbook.xml.rels", workbookRelationships(sheetCount: sheets.count))
        zip.add("xl/styles.xml", styles)
        for (index, sheet) in sheets.enumerated() {
            zip.add("xl/worksheets/sheet\(index + 1).xml", worksheet(sheet))
        }
        return zip.build()
    }

    // MARK: Parts

    private static let header = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"#
    private static let mainNS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let relNS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let pkgRelNS = "http://schemas.openxmlformats.org/package/2006/relationships"

    private static func contentTypes(sheetCount: Int) -> String {
        var xml = header + #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">"#
        xml += #"<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>"#
        xml += #"<Default Extension="xml" ContentType="application/xml"/>"#
        xml += #"<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>"#
        xml += #"<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>"#
        for index in 1...max(sheetCount, 1) {
            xml += #"<Override PartName="/xl/worksheets/sheet\#(index).xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>"#
        }
        return xml + "</Types>"
    }

    private static var rootRelationships: String {
        let parts: [String] = [
            header,
            #"<Relationships xmlns="\#(pkgRelNS)">"#,
            #"<Relationship Id="rId1" Type="\#(relNS)/officeDocument" Target="xl/workbook.xml"/>"#,
            "</Relationships>"
        ]
        return parts.joined()
    }

    private static func workbook(names: [String]) -> String {
        var xml = header + #"<workbook xmlns="\#(mainNS)" xmlns:r="\#(relNS)"><sheets>"#
        for (index, name) in names.enumerated() {
            xml += #"<sheet name="\#(escape(name))" sheetId="\#(index + 1)" r:id="rId\#(index + 1)"/>"#
        }
        return xml + "</sheets></workbook>"
    }

    private static func workbookRelationships(sheetCount: Int) -> String {
        var xml = header + #"<Relationships xmlns="\#(pkgRelNS)">"#
        for index in 1...max(sheetCount, 1) {
            xml += #"<Relationship Id="rId\#(index)" Type="\#(relNS)/worksheet" Target="worksheets/sheet\#(index).xml"/>"#
        }
        xml += #"<Relationship Id="rId\#(sheetCount + 1)" Type="\#(relNS)/styles" Target="styles.xml"/>"#
        return xml + "</Relationships>"
    }

    /// Style indexes in `cellXfs` must match `Style` raw values.
    private static var styles: String {
        let parts: [String] = [
            header,
            #"<styleSheet xmlns="\#(mainNS)">"#,
            #"<numFmts count="3">"#,
            #"<numFmt numFmtId="164" formatCode="&quot;₹&quot;#,##0"/>"#,
            #"<numFmt numFmtId="165" formatCode="dd mmm yyyy"/>"#,
            #"<numFmt numFmtId="166" formatCode="0.0%"/>"#,
            "</numFmts>",
            #"<fonts count="4">"#,
            #"<font><sz val="11"/><name val="Calibri"/></font>"#,
            #"<font><b/><sz val="11"/><name val="Calibri"/></font>"#,
            #"<font><b/><sz val="14"/><name val="Calibri"/></font>"#,
            #"<font><sz val="10"/><color rgb="FF6B6B6B"/><name val="Calibri"/></font>"#,
            "</fonts>",
            #"<fills count="3">"#,
            #"<fill><patternFill patternType="none"/></fill>"#,
            #"<fill><patternFill patternType="gray125"/></fill>"#,
            #"<fill><patternFill patternType="solid"><fgColor rgb="FFE8EEF7"/><bgColor indexed="64"/></patternFill></fill>"#,
            "</fills>",
            #"<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>"#,
            #"<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>"#,
            #"<cellXfs count="12">"#,
            #"<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>"#,
            #"<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>"#,
            #"<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>"#,
            #"<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>"#,
            #"<xf numFmtId="164" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>"#,
            #"<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>"#,
            #"<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>"#,
            #"<xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>"#,
            #"<xf numFmtId="166" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>"#,
            #"<xf numFmtId="3" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>"#,
            #"<xf numFmtId="3" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>"#,
            #"<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>"#,
            "</cellXfs>",
            #"<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>"#,
            "</styleSheet>"
        ]
        return parts.joined()
    }

    private static func worksheet(_ sheet: Sheet) -> String {
        var xml = header + #"<worksheet xmlns="\#(mainNS)">"#

        if !sheet.columnWidths.isEmpty {
            xml += "<cols>"
            for (index, width) in sheet.columnWidths.enumerated() {
                xml += #"<col min="\#(index + 1)" max="\#(index + 1)" width="\#(width)" customWidth="1"/>"#
            }
            xml += "</cols>"
        }

        xml += "<sheetData>"
        for (rowIndex, row) in sheet.rows.enumerated() {
            let rowNumber = rowIndex + 1
            xml += #"<row r="\#(rowNumber)">"#
            for (columnIndex, cell) in row.enumerated() {
                let ref = "\(columnName(columnIndex))\(rowNumber)"
                let style = cell.style.rawValue
                switch cell.value {
                case .empty:
                    if style != 0 { xml += #"<c r="\#(ref)" s="\#(style)"/>"# }
                case .text(let text):
                    xml += #"<c r="\#(ref)" s="\#(style)" t="inlineStr"><is><t xml:space="preserve">\#(escape(text))</t></is></c>"#
                case .number(let number):
                    let safe = number.isFinite ? number : 0
                    xml += #"<c r="\#(ref)" s="\#(style)"><v>\#(safe)</v></c>"#
                case .date(let date):
                    xml += #"<c r="\#(ref)" s="\#(style)"><v>\#(serialDate(date))</v></c>"#
                }
            }
            xml += "</row>"
        }
        xml += "</sheetData></worksheet>"
        return xml
    }

    // MARK: Helpers

    static func columnName(_ index: Int) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        var number = index + 1
        var name = ""
        while number > 0 {
            let remainder = (number - 1) % 26
            name = String(letters[remainder]) + name
            number = (number - 1) / 26
        }
        return name
    }

    /// Excel serial date: days since 1899-12-30, using the calendar day in the user's time zone.
    static func serialDate(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let day = utc.date(from: parts) else { return 0 }
        return Int((day.timeIntervalSince1970 / 86_400).rounded()) + 25_569
    }

    static func escape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&apos;"
            case "\t", "\n", "\r": result.unicodeScalars.append(scalar)
            default:
                // XML 1.0 forbids most control characters; drop them rather than corrupt the file.
                if scalar.value >= 0x20 { result.unicodeScalars.append(scalar) }
            }
        }
        return result
    }

    /// Sheet names: max 31 chars, none of []:*?/\ and unique (case-insensitive).
    static func uniqueSheetNames(_ names: [String]) -> [String] {
        let forbidden = CharacterSet(charactersIn: "[]:*?/\\")
        var used = Set<String>()
        return names.enumerated().map { index, raw in
            var base = String(raw.unicodeScalars.filter { !forbidden.contains($0) }.map(Character.init))
                .trimmingCharacters(in: .whitespaces)
            if base.isEmpty { base = "Sheet\(index + 1)" }
            base = String(base.prefix(31))
            var candidate = base
            var counter = 2
            while used.contains(candidate.lowercased()) {
                let suffix = " (\(counter))"
                candidate = String(base.prefix(31 - suffix.count)) + suffix
                counter += 1
            }
            used.insert(candidate.lowercased())
            return candidate
        }
    }
}

// MARK: - ZIP (stored, no compression)

nonisolated struct ZipArchiveWriter {
    private var entries: [(name: String, data: Data)] = []

    mutating func add(_ name: String, _ text: String) {
        entries.append((name, Data(text.utf8)))
    }

    mutating func add(_ name: String, data: Data) {
        entries.append((name, data))
    }

    func build(date: Date = .now) -> Data {
        let (dosTime, dosDate) = Self.dosDateTime(date)
        var archive = Data()
        var directory = Data()

        for entry in entries {
            let name = Data(entry.name.utf8)
            let crc = CRC32.checksum(entry.data)
            let size = UInt32(entry.data.count)
            let offset = UInt32(archive.count)

            // Local file header
            archive.appendLE(UInt32(0x0403_4B50))
            archive.appendLE(UInt16(20))          // version needed
            archive.appendLE(UInt16(0x0800))      // flags: UTF-8 names
            archive.appendLE(UInt16(0))           // method: stored
            archive.appendLE(dosTime)
            archive.appendLE(dosDate)
            archive.appendLE(crc)
            archive.appendLE(size)                // compressed size
            archive.appendLE(size)                // uncompressed size
            archive.appendLE(UInt16(name.count))
            archive.appendLE(UInt16(0))           // extra length
            archive.append(name)
            archive.append(entry.data)

            // Central directory record
            directory.appendLE(UInt32(0x0201_4B50))
            directory.appendLE(UInt16(20))        // version made by
            directory.appendLE(UInt16(20))        // version needed
            directory.appendLE(UInt16(0x0800))
            directory.appendLE(UInt16(0))
            directory.appendLE(dosTime)
            directory.appendLE(dosDate)
            directory.appendLE(crc)
            directory.appendLE(size)
            directory.appendLE(size)
            directory.appendLE(UInt16(name.count))
            directory.appendLE(UInt16(0))         // extra length
            directory.appendLE(UInt16(0))         // comment length
            directory.appendLE(UInt16(0))         // disk number
            directory.appendLE(UInt16(0))         // internal attributes
            directory.appendLE(UInt32(0))         // external attributes
            directory.appendLE(offset)
            directory.append(name)
        }

        let directoryOffset = UInt32(archive.count)
        archive.append(directory)

        // End of central directory
        archive.appendLE(UInt32(0x0605_4B50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(UInt16(entries.count))
        archive.appendLE(UInt32(directory.count))
        archive.appendLE(directoryOffset)
        archive.appendLE(UInt16(0))
        return archive
    }

    private static func dosDateTime(_ date: Date) -> (time: UInt16, date: UInt16) {
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max((parts.year ?? 1980) - 1980, 0)
        let time = ((parts.hour ?? 0) << 11) | ((parts.minute ?? 0) << 5) | ((parts.second ?? 0) / 2)
        let day = (year << 9) | ((parts.month ?? 1) << 5) | (parts.day ?? 1)
        return (UInt16(truncatingIfNeeded: time), UInt16(truncatingIfNeeded: day))
    }
}

nonisolated enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = (value & 1) != 0 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1
        }
        return value
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFF_FFFF
    }
}

private extension Data {
    nonisolated mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        for shift in stride(from: 0, to: T.bitWidth, by: 8) {
            append(UInt8(truncatingIfNeeded: value >> shift))
        }
    }
}
