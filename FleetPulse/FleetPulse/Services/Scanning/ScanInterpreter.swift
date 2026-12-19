import Foundation

// MARK: - What a scan can fill in

/// What a scanned document looks like it is.
nonisolated enum ScanKind: String, Sendable, CaseIterable {
    case fuelReceipt, serviceInvoice, vehicleDocument, unknown

    var title: String {
        switch self {
        case .fuelReceipt: "Fuel receipt"
        case .serviceInvoice: "Service / repair invoice"
        case .vehicleDocument: "Vehicle document"
        case .unknown: "Document"
        }
    }

    var symbol: String {
        switch self {
        case .fuelReceipt: "fuelpump.fill"
        case .serviceInvoice: "wrench.and.screwdriver.fill"
        case .vehicleDocument: "doc.text.fill"
        case .unknown: "doc.viewfinder"
        }
    }
}

nonisolated struct FuelScan: Sendable {
    var date: Date?
    var odometer: Double?
    var quantity: Double?
    var amount: Double?
    var registration: String?
}

nonisolated struct ServiceScan: Sendable {
    var date: Date?
    var odometer: Double?
    var vendor: String?
    var work: String?
    var jobCardNumber: String?
    var technician: String?
    var totalCost: Double?
    var labourCost: Double?
    var partsCost: Double?
    var oilGrade: String?
    var nextServiceDueKm: Double?
    var lineItems: [ServiceLineItem] = []
    var registration: String?
}

nonisolated struct DocumentScan: Sendable {
    var kind: DocumentKind?
    var number: String?
    var expiry: Date?
    var registration: String?
    var makeModel: String?
}

/// How the fields were found, shown to the user so they know what to double-check.
nonisolated enum ScanMethod: String, Sendable {
    case appleIntelligence = "Scanned + Apple Intelligence"
    case patterns = "Scanned"
}

// MARK: - Interpreter

/// Turns OCR text into form fields. Uses Apple Intelligence when the device supports it, and
/// falls back to text patterns otherwise. Either way the user reviews every field before saving.
nonisolated enum ScanInterpreter {
    static func classify(_ text: String) async -> (kind: ScanKind, registration: String?) {
        if let result = await FleetIntelligence.classify(text) {
            return (result.kind, result.registration ?? Patterns.registration(in: text))
        }
        return (Patterns.kind(of: text), Patterns.registration(in: text))
    }

    static func fuel(from text: String) async -> (FuelScan, ScanMethod) {
        let fallback = Patterns.fuel(text)
        guard var ai = await FleetIntelligence.fuel(text) else { return (fallback, .patterns) }
        ai.date = ai.date ?? fallback.date
        ai.odometer = ai.odometer ?? fallback.odometer
        ai.quantity = ai.quantity ?? fallback.quantity
        ai.amount = ai.amount ?? fallback.amount
        ai.registration = ai.registration ?? fallback.registration
        return (ai, .appleIntelligence)
    }

    static func service(from text: String) async -> (ServiceScan, ScanMethod) {
        let fallback = Patterns.service(text)
        guard var ai = await FleetIntelligence.service(text) else { return (fallback, .patterns) }
        ai.date = ai.date ?? fallback.date
        ai.odometer = ai.odometer ?? fallback.odometer
        ai.totalCost = ai.totalCost ?? fallback.totalCost
        ai.jobCardNumber = ai.jobCardNumber ?? fallback.jobCardNumber
        ai.nextServiceDueKm = ai.nextServiceDueKm ?? fallback.nextServiceDueKm
        ai.registration = ai.registration ?? fallback.registration
        return (ai, .appleIntelligence)
    }

    static func document(from text: String) async -> (DocumentScan, ScanMethod) {
        let fallback = Patterns.document(text)
        guard var ai = await FleetIntelligence.document(text) else { return (fallback, .patterns) }
        ai.kind = ai.kind ?? fallback.kind
        ai.number = ai.number ?? fallback.number
        ai.expiry = ai.expiry ?? fallback.expiry
        ai.registration = ai.registration ?? fallback.registration
        return (ai, .appleIntelligence)
    }
}

// MARK: - Text patterns (no Apple Intelligence needed)

nonisolated enum Patterns {
    /// Indian registration numbers, e.g. MH 12 AB 1234, DL1CAB1234, KA05MN0001. Also BH series (22 BH 1234 AA).
    static func registration(in text: String) -> String? {
        let upper = text.uppercased()
        let patterns = [
            #"\b[A-Z]{2}[\s\-\.]?\d{1,2}(?:[\s\-\.]?[A-Z]{1,3}){0,2}[\s\-\.]?\d{4}\b"#,
            #"\b\d{2}[\s\-]?BH[\s\-]?\d{4}[\s\-]?[A-Z]{1,2}\b"#
        ]
        for pattern in patterns {
            if let range = upper.range(of: pattern, options: .regularExpression) {
                return normalizeRegistration(String(upper[range]))
            }
        }
        return nil
    }

    static func normalizeRegistration(_ value: String) -> String {
        value.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    static func kind(of text: String) -> ScanKind {
        let lower = text.lowercased()
        func score(_ words: [String]) -> Int { words.filter { lower.contains($0) }.count }
        let fuel = score(["litre", "ltr", "liters", "diesel", "petrol", "hsd", "nozzle", "pump", "rate/l", "density",
                          "cng", "kg/", "volume", "fuel", "indian oil", "iocl", "hpcl", "bpcl", "bharat petroleum",
                          "hindustan petroleum", "nayara", "jio-bp", "shell", "fcc", "preset"])
        let service = score(["labour", "labor", "job card", "spares", "spare parts", "invoice", "oil filter", "workshop",
                             "technician", "service advisor", "periodic service", "repair order", "wheel alignment"])
        let document = score(["policy", "insurance", "certificate", "pollution", "puc", "permit", "fitness",
                              "registration certificate", "valid upto", "valid till", "road tax", "chassis no", "engine no"])
        let scores = [(ScanKind.fuelReceipt, fuel), (.serviceInvoice, service), (.vehicleDocument, document)]
        guard let best = scores.max(by: { $0.1 < $1.1 }), best.1 > 0,
              scores.filter({ $0.1 == best.1 }).count == 1
        else { return .unknown }
        return best.0
    }

    static func fuel(_ text: String) -> FuelScan {
        FuelScan(
            date: firstDate(in: text),
            odometer: number(after: ["odometer", "odo", "km reading", "kms", "meter reading"], in: text),
            quantity: number(after: ["volume", "qty", "quantity", "litres", "ltrs", "liters", "ltr", "kg"], in: text)
                ?? quantity(in: text),
            amount: number(after: ["total", "amount", "amt", "sale value", "rs.", "₹", "inr"], in: text, preferLargest: true),
            registration: registration(in: text)
        )
    }

    static func service(_ text: String) -> ServiceScan {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return ServiceScan(
            date: firstDate(in: text),
            odometer: number(after: ["odometer", "odo", "km reading", "kms", "mileage"], in: text),
            vendor: lines.first,
            work: nil,
            jobCardNumber: token(after: ["job card no", "job card", "jc no", "invoice no", "bill no"], in: text),
            technician: nil,
            totalCost: number(after: ["grand total", "net amount", "total amount", "total", "amount payable"], in: text, preferLargest: true),
            labourCost: number(after: ["labour", "labor"], in: text),
            partsCost: number(after: ["parts", "spares"], in: text),
            oilGrade: oilGrade(in: text),
            nextServiceDueKm: number(after: ["next service at", "next service due", "next due"], in: text),
            registration: registration(in: text)
        )
    }

    static func document(_ text: String) -> DocumentScan {
        let lower = text.lowercased()
        let kind: DocumentKind?
        if lower.contains("pollution") || lower.contains("puc") { kind = .pollution }
        else if lower.contains("insurance") || lower.contains("policy") { kind = .insurance }
        else if lower.contains("fitness") { kind = .fitness }
        else if lower.contains("permit") { kind = .permit }
        else if lower.contains("road tax") || lower.contains("motor vehicle tax") { kind = .roadTax }
        else if lower.contains("registration certificate") || lower.contains("chassis") { kind = .registrationCertificate }
        else if lower.contains("driving licence") || lower.contains("driving license") { kind = .drivingLicense }
        else { kind = nil }

        let expiry = date(after: ["valid upto", "valid up to", "valid till", "validity", "expiry", "expires", "to date", "period of insurance to", "valid to"], in: text)
            ?? allDates(in: text).max()
        return DocumentScan(
            kind: kind,
            number: token(after: ["policy no", "policy number", "certificate no", "certificate number", "permit no", "receipt no", "licence no", "license no", "dl no"], in: text),
            expiry: expiry,
            registration: registration(in: text),
            makeModel: VehicleCatalog.match(in: text)?.displayName
        )
    }

    // MARK: Helpers

    private static let dateFormats = [
        "dd/MM/yyyy", "dd-MM-yyyy", "dd.MM.yyyy", "dd/MM/yy", "dd-MM-yy",
        "dd MMM yyyy", "dd-MMM-yyyy", "dd MMM yy", "dd-MMM-yy", "yyyy-MM-dd", "d MMM yyyy", "MMM d, yyyy"
    ]

    private static let datePattern = #"\b(\d{1,2}[\/\-\.]\d{1,2}[\/\-\.]\d{2,4}|\d{1,2}[\s\-][A-Za-z]{3}[\s\-]\d{2,4}|\d{4}-\d{2}-\d{2}|[A-Za-z]{3}\s\d{1,2},\s\d{4})\b"#

    static func parseDate(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_IN")
        for format in dateFormats {
            formatter.dateFormat = format
            if let date = formatter.date(from: string.trimmingCharacters(in: .whitespaces)) { return date }
        }
        return nil
    }

    static func allDates(in text: String) -> [Date] {
        guard let regex = try? NSRegularExpression(pattern: datePattern) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).flatMap { parseDate(String(text[$0])) }
        }
    }

    static func firstDate(in text: String) -> Date? {
        allDates(in: text).first
    }

    /// The date on the same line as (or right after) one of the keywords.
    static func date(after keywords: [String], in text: String) -> Date? {
        for hit in hits(after: keywords, in: text) {
            if let date = allDates(in: hit.rest).first ?? allDates(in: hit.next).first { return date }
        }
        return nil
    }

    /// The first number on the same line as a keyword, or on the next line when the label's line has none.
    static func number(after keywords: [String], in text: String, preferLargest: Bool = false) -> Double? {
        var found: [Double] = []
        for hit in hits(after: keywords, in: text) {
            var values = numbers(in: hit.rest)
            if values.isEmpty { values = numbers(in: hit.next) }
            if preferLargest { found += values } else if let first = values.first { return first }
        }
        return preferLargest ? found.max() : nil
    }

    static func numbers(in text: String) -> [Double] {
        guard let regex = try? NSRegularExpression(pattern: #"\d+(?:,\d{2,3})+(?:\.\d+)?|\d+(?:\.\d+)?"#) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).flatMap { Double(text[$0].replacingOccurrences(of: ",", with: "")) }
        }
    }

    /// "35.20 L", "12.5 Ltr", "4.2 kg".
    static func quantity(in text: String) -> Double? {
        let pattern = #"(\d+(?:\.\d+)?)\s?(?:l|ltr|ltrs|litre|litres|liter|liters|kg)\b"#
        let lower = text.lowercased()
        guard let range = lower.range(of: pattern, options: .regularExpression) else { return nil }
        return numbers(in: String(lower[range])).first
    }

    static func oilGrade(in text: String) -> String? {
        let upper = text.uppercased()
        guard let range = upper.range(of: #"\b\d{1,2}W[\s\-]?\d{2}\b"#, options: .regularExpression) else { return nil }
        return String(upper[range]).replacingOccurrences(of: " ", with: "")
    }

    /// An ID-like token (letters, digits, slashes, dashes) after a keyword.
    static func token(after keywords: [String], in text: String) -> String? {
        for hit in hits(after: keywords, in: text) {
            for part in [hit.rest, hit.next] {
                let cleaned = part.trimmingCharacters(in: CharacterSet(charactersIn: " :.#-\t"))
                if let range = cleaned.range(of: #"[A-Za-z0-9][A-Za-z0-9\/\-]{3,}"#, options: .regularExpression) {
                    return String(cleaned[range])
                }
            }
        }
        return nil
    }

    /// For each keyword hit: the rest of that line, and the next line (receipts often split label and value).
    private static func hits(after keywords: [String], in text: String) -> [(rest: String, next: String)] {
        let lines = text.components(separatedBy: .newlines)
        var result: [(rest: String, next: String)] = []
        for (index, line) in lines.enumerated() {
            let lower = line.lowercased()
            for keyword in keywords {
                guard let range = lower.range(of: keyword) else { continue }
                // Map the offset back onto the original line (indices of `lower` don't belong to `line`).
                let offset = lower.distance(from: lower.startIndex, to: range.upperBound)
                let start = line.index(line.startIndex, offsetBy: min(offset, line.count))
                let rest = String(line[start...])
                let next = index + 1 < lines.count ? lines[index + 1] : ""
                result.append((rest, next))
            }
        }
        return result
    }
}
