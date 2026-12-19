import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple Intelligence (the on-device Foundation Models framework).
///
/// Used for two jobs:
///  1. Turning OCR text from receipts, invoices and papers into form fields.
///  2. Suggesting specs for a brand and model that isn't in the built-in catalog.
///
/// Everything runs on the device. Every function returns nil when Apple Intelligence is off,
/// unsupported or fails, and callers fall back to `Patterns`. Suggestions are always shown for the
/// owner to confirm; model output is never saved without review.
nonisolated enum FleetIntelligence {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    /// Why it can't be used right now, for a one-line hint in the UI.
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.deviceNotEligible): return "This device doesn't support Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled): return "Turn on Apple Intelligence in Settings to use this."
        case .unavailable(.modelNotReady): return "Apple Intelligence is still getting ready. Try again later."
        case .unavailable: return "Apple Intelligence isn't available right now."
        }
        #else
        return "Apple Intelligence isn't available on this version of iOS."
        #endif
    }

    private static let instructions = """
    You read text recognised from photos of Indian vehicle paperwork: fuel pump receipts, workshop \
    invoices, insurance policies, PUC certificates, permits and registration certificates. \
    Copy values exactly as printed. Never guess: leave a field empty, or 0 for numbers, when the \
    text doesn't show it. Amounts are in Indian rupees. Dates must be written as yyyy-MM-dd.
    """

    /// The on-device model has a small context window; long OCR dumps are trimmed.
    private static func trimmed(_ text: String) -> String {
        String(text.prefix(3_000))
    }

    // MARK: Classification

    static func classify(_ text: String) async -> (kind: ScanKind, registration: String?)? {
        #if canImport(FoundationModels)
        guard isAvailable else { return nil }
        do {
            let session = LanguageModelSession(instructions: instructions)
            let result = try await session.respond(
                to: "What kind of document is this, and which vehicle is it for?\n\n\(trimmed(text))",
                generating: AIClassification.self
            ).content
            let kind: ScanKind = switch result.kind.lowercased() {
            case "fuel": .fuelReceipt
            case "service": .serviceInvoice
            case "document": .vehicleDocument
            default: .unknown
            }
            return (kind, clean(result.registration).map(Patterns.normalizeRegistration))
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    // MARK: Fuel

    static func fuel(_ text: String) async -> FuelScan? {
        #if canImport(FoundationModels)
        guard isAvailable else { return nil }
        do {
            let session = LanguageModelSession(instructions: instructions)
            let result = try await session.respond(
                to: "Extract the fuel purchase from this receipt.\n\n\(trimmed(text))",
                generating: AIFuel.self
            ).content
            return FuelScan(
                date: clean(result.date).flatMap(Patterns.parseDate),
                odometer: positive(result.odometerKm),
                quantity: positive(result.quantity),
                amount: positive(result.totalAmount),
                registration: clean(result.registration).map(Patterns.normalizeRegistration)
            )
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    // MARK: Service invoice

    static func service(_ text: String) async -> ServiceScan? {
        #if canImport(FoundationModels)
        guard isAvailable else { return nil }
        do {
            let session = LanguageModelSession(instructions: instructions)
            let result = try await session.respond(
                to: "Extract the service or repair details from this workshop invoice or job card.\n\n\(trimmed(text))",
                generating: AIService.self
            ).content
            let items = result.lineItems.compactMap { item -> ServiceLineItem? in
                guard let name = clean(item.name) else { return nil }
                let kind = ServiceLineItem.Kind(rawValue: item.kind.lowercased()) ?? .part
                return ServiceLineItem(kind: kind, name: name, partNumber: clean(item.partNumber) ?? "",
                                       quantity: item.quantity > 0 ? item.quantity : 1, amount: max(item.amount, 0))
            }
            return ServiceScan(
                date: clean(result.date).flatMap(Patterns.parseDate),
                odometer: positive(result.odometerKm),
                vendor: clean(result.workshop),
                work: clean(result.workSummary),
                jobCardNumber: clean(result.jobCardNumber),
                technician: clean(result.technician),
                totalCost: positive(result.totalAmount),
                labourCost: positive(result.labourAmount),
                partsCost: positive(result.partsAmount),
                oilGrade: clean(result.oilGrade),
                nextServiceDueKm: positive(result.nextServiceDueKm),
                lineItems: items,
                registration: clean(result.registration).map(Patterns.normalizeRegistration)
            )
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    // MARK: Vehicle documents

    static func document(_ text: String) async -> DocumentScan? {
        #if canImport(FoundationModels)
        guard isAvailable else { return nil }
        do {
            let session = LanguageModelSession(instructions: instructions)
            let result = try await session.respond(
                to: "Extract the details of this vehicle document.\n\n\(trimmed(text))",
                generating: AIDocument.self
            ).content
            let kind: DocumentKind? = switch result.kind.lowercased() {
            case "rc": .registrationCertificate
            case "insurance": .insurance
            case "puc": .pollution
            case "fitness": .fitness
            case "permit": .permit
            case "roadtax": .roadTax
            case "licence": .drivingLicense
            default: nil
            }
            return DocumentScan(
                kind: kind,
                number: clean(result.number),
                expiry: clean(result.validUntil).flatMap(Patterns.parseDate),
                registration: clean(result.registration).map(Patterns.normalizeRegistration),
                makeModel: clean(result.makeModel)
            )
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    // MARK: Specs for models not in the catalog

    nonisolated struct SpecSuggestion: Sendable {
        var vehicleType: VehicleType?
        var fuel: FuelType?
        var specs: VehicleSpecs
    }

    static func suggestSpecs(brand: String, model: String) async -> SpecSuggestion? {
        #if canImport(FoundationModels)
        guard isAvailable else { return nil }
        do {
            let session = LanguageModelSession(instructions: """
            You help Indian fleet owners fill in vehicle details. Give typical published figures for the \
            Indian-market model named. If you are not confident about a figure, return 0 or an empty \
            string for it rather than guessing.
            """)
            let result = try await session.respond(
                to: "Typical specifications for the \(brand) \(model) sold in India.",
                generating: AISpecs.self
            ).content
            var specs = VehicleSpecs(origin: .appleIntelligence)
            specs.engine = clean(result.engine)
            specs.displacementCC = result.displacementCC > 0 ? result.displacementCC : nil
            specs.powerHP = positive(result.powerHP)
            specs.payloadKg = positive(result.payloadKg)
            specs.gvwKg = positive(result.gvwKg)
            specs.seats = result.passengerSeats > 0 ? result.passengerSeats : nil
            specs.fuelTankLitres = positive(result.fuelTankLitres)
            specs.serviceIntervalKm = positive(result.serviceIntervalKm)
            specs.serviceIntervalMonths = result.serviceIntervalMonths > 0 ? result.serviceIntervalMonths : nil
            specs.sourceTitle = "Apple Intelligence (on-device) — confirm against the RC and owner's manual"
            return SpecSuggestion(
                vehicleType: VehicleType.allCases.first { $0.rawValue.lowercased() == result.vehicleType.lowercased() },
                fuel: FuelType.allCases.first { $0.rawValue.lowercased() == result.fuel.lowercased() },
                specs: specs
            )
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    // MARK: Helpers

    private static func clean(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "0" ? nil : trimmed
    }

    private static func positive(_ value: Double) -> Double? {
        value.isFinite && value > 0 ? value : nil
    }
}

// MARK: - Generable shapes

#if canImport(FoundationModels)
@Generable
nonisolated struct AIClassification {
    @Guide(description: "One word: fuel (pump receipt), service (workshop invoice or job card), document (insurance, PUC, permit, fitness, RC, road tax), or unknown")
    var kind: String
    @Guide(description: "The Indian vehicle registration number exactly as printed, e.g. MH12AB1234. Empty if none is printed.")
    var registration: String
}

@Generable
nonisolated struct AIFuel {
    @Guide(description: "Date of the sale as yyyy-MM-dd, or empty")
    var date: String
    @Guide(description: "Fuel quantity in litres, kg or kWh as printed. 0 if not printed.")
    var quantity: Double
    @Guide(description: "Total amount paid in rupees. 0 if not printed.")
    var totalAmount: Double
    @Guide(description: "Odometer reading in km if the receipt shows one. 0 if not printed.")
    var odometerKm: Double
    @Guide(description: "Vehicle registration number if printed, else empty")
    var registration: String
}

@Generable
nonisolated struct AILineItem {
    @Guide(description: "One word: part, fluid or labour")
    var kind: String
    @Guide(description: "Item name as printed, e.g. Oil filter, Engine oil 15W-40, Brake pad set")
    var name: String
    @Guide(description: "Part number if printed, else empty")
    var partNumber: String
    @Guide(description: "Quantity. 1 if not printed.")
    var quantity: Double
    @Guide(description: "Line amount in rupees. 0 if not printed.")
    var amount: Double
}

@Generable
nonisolated struct AIService {
    @Guide(description: "Invoice or job-card date as yyyy-MM-dd, or empty")
    var date: String
    @Guide(description: "Workshop or dealer name, or empty")
    var workshop: String
    @Guide(description: "One short line describing the work done, or empty")
    var workSummary: String
    @Guide(description: "Job card or invoice number, or empty")
    var jobCardNumber: String
    @Guide(description: "Technician or advisor name, or empty")
    var technician: String
    @Guide(description: "Odometer reading in km at the service. 0 if not printed.")
    var odometerKm: Double
    @Guide(description: "Grand total in rupees. 0 if not printed.")
    var totalAmount: Double
    @Guide(description: "Labour total in rupees. 0 if not printed.")
    var labourAmount: Double
    @Guide(description: "Parts and spares total in rupees. 0 if not printed.")
    var partsAmount: Double
    @Guide(description: "Engine oil grade such as 15W-40, or empty")
    var oilGrade: String
    @Guide(description: "Next service due at this odometer reading in km. 0 if not printed.")
    var nextServiceDueKm: Double
    @Guide(description: "Vehicle registration number if printed, else empty")
    var registration: String
    @Guide(description: "Each billed line: parts, oils/fluids and labour")
    var lineItems: [AILineItem]
}

@Generable
nonisolated struct AIDocument {
    @Guide(description: "One word: rc, insurance, puc, fitness, permit, roadtax, licence, or other")
    var kind: String
    @Guide(description: "Policy, certificate, permit or receipt number, or empty")
    var number: String
    @Guide(description: "Valid until / expiry date as yyyy-MM-dd, or empty")
    var validUntil: String
    @Guide(description: "Vehicle registration number if printed, else empty")
    var registration: String
    @Guide(description: "Vehicle make and model if printed, else empty")
    var makeModel: String
}

@Generable
nonisolated struct AISpecs {
    @Guide(description: "Exactly one of: Mini Truck, LCV, HCV, Trailer, Reefer, Tanker, Cargo Two-Wheeler, Cargo Three-Wheeler, Auto Rickshaw, Hatchback, Sedan, SUV, MUV / MPV, Luxury, Tempo Traveller, Mini Bus, Seater Bus, Sleeper Bus")
    var vehicleType: String
    @Guide(description: "Exactly one of: Diesel, Petrol, CNG, Electric, Hybrid")
    var fuel: String
    @Guide(description: "Engine description, or empty")
    var engine: String
    @Guide(description: "Engine displacement in cc. 0 if electric or unknown.")
    var displacementCC: Int
    @Guide(description: "Maximum power in hp. 0 if unknown.")
    var powerHP: Double
    @Guide(description: "Payload in kg for goods vehicles. 0 for passenger vehicles or if unknown.")
    var payloadKg: Double
    @Guide(description: "Gross vehicle weight in kg. 0 if unknown.")
    var gvwKg: Double
    @Guide(description: "Passenger seats excluding the driver. 0 for goods vehicles or if unknown.")
    var passengerSeats: Int
    @Guide(description: "Fuel tank capacity in litres. 0 if unknown.")
    var fuelTankLitres: Double
    @Guide(description: "Manufacturer periodic service interval in km. 0 if unknown.")
    var serviceIntervalKm: Double
    @Guide(description: "Manufacturer periodic service interval in months. 0 if unknown.")
    var serviceIntervalMonths: Int
}
#endif
