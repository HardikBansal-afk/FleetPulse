import Foundation
import SwiftData

// MARK: - Kinds

nonisolated enum DocumentKind: String, Codable, CaseIterable, Identifiable {
    // Vehicle
    case registrationCertificate
    case insurance
    case pollution
    case fitness
    case permit
    case roadTax
    // Crew
    case drivingLicense
    case aadhaar
    // Either
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .registrationCertificate: "Registration Certificate (RC)"
        case .insurance: "Insurance Policy"
        case .pollution: "Pollution Certificate (PUC)"
        case .fitness: "Fitness Certificate"
        case .permit: "Permit"
        case .roadTax: "Road Tax Receipt"
        case .drivingLicense: "Driving Licence"
        case .aadhaar: "Aadhaar Card"
        case .other: "Other Document"
        }
    }

    var shortTitle: String {
        switch self {
        case .registrationCertificate: "RC"
        case .insurance: "Insurance"
        case .pollution: "PUC"
        case .fitness: "Fitness"
        case .permit: "Permit"
        case .roadTax: "Road Tax"
        case .drivingLicense: "Licence"
        case .aadhaar: "Aadhaar"
        case .other: "Document"
        }
    }

    var symbol: String {
        switch self {
        case .registrationCertificate: "doc.text.fill"
        case .insurance: "shield.lefthalf.filled"
        case .pollution: "aqi.medium"
        case .fitness: "checkmark.seal.fill"
        case .permit: "signature"
        case .roadTax: "indianrupeesign.circle.fill"
        case .drivingLicense: "person.text.rectangle.fill"
        case .aadhaar: "person.crop.rectangle.fill"
        case .other: "doc.fill"
        }
    }

    var tracksExpiry: Bool {
        switch self {
        case .insurance, .pollution, .fitness, .permit, .roadTax, .drivingLicense: true
        case .registrationCertificate, .aadhaar, .other: false
        }
    }

    var numberPlaceholder: String {
        switch self {
        case .registrationCertificate: "RC number (optional)"
        case .insurance: "Policy number (optional)"
        case .pollution: "PUC certificate number (optional)"
        case .fitness: "Certificate number (optional)"
        case .permit: "Permit number (optional)"
        case .roadTax: "Receipt number (optional)"
        case .drivingLicense: "Licence number"
        case .aadhaar: "Last 4 digits"
        case .other: "Title or reference"
        }
    }

    /// Kinds shown in the vault's "Add Document" picker.
    static let vehicleKinds: [DocumentKind] = [
        .registrationCertificate, .insurance, .pollution, .fitness, .permit, .roadTax, .other
    ]

    /// Kinds collected by the add/edit vehicle form (one each).
    static let vehicleFormKinds: [DocumentKind] = [
        .registrationCertificate, .insurance, .pollution, .fitness, .permit, .roadTax
    ]

    /// Kinds collected by the add/edit crew form (one each).
    static let crewFormKinds: [DocumentKind] = [.drivingLicense, .aadhaar]

    /// Documents a new vehicle cannot be saved without. Electric vehicles don't need a PUC.
    static func requiredVehicleKinds(fuel: FuelType) -> [DocumentKind] {
        fuel == .electric
            ? [.registrationCertificate, .insurance]
            : [.registrationCertificate, .insurance, .pollution]
    }
}

nonisolated enum DocumentFileType: String, Codable {
    case image
    case pdf

    var fileExtension: String {
        switch self {
        case .image: "jpg"
        case .pdf: "pdf"
        }
    }
}

// MARK: - Model

@Model
final class FleetDocument {
    var id: UUID
    var kind: DocumentKind
    var documentNumber: String?
    var expiryDate: Date?
    var fileType: DocumentFileType

    @Attribute(.externalStorage)
    var fileData: Data

    var addedAt: Date

    var vehicle: Vehicle?
    var crewMember: CrewMember?

    init(
        id: UUID = UUID(),
        kind: DocumentKind,
        documentNumber: String? = nil,
        expiryDate: Date? = nil,
        fileType: DocumentFileType,
        fileData: Data,
        addedAt: Date = .now
    ) {
        self.id = id
        self.kind = kind
        self.documentNumber = documentNumber
        self.expiryDate = expiryDate
        self.fileType = fileType
        self.fileData = fileData
        self.addedAt = addedAt
    }

    var file: PickedFile {
        PickedFile(data: fileData, type: fileType)
    }
}

// MARK: - Form drafts

/// A file chosen by the user, already compressed (images) or size-checked (PDFs).
struct PickedFile: Equatable {
    let data: Data
    let type: DocumentFileType
}

/// Unsaved document state held by a form until the user taps Save.
struct DocumentDraft: Equatable {
    var kind: DocumentKind
    var file: PickedFile
    var documentNumber: String = ""
    var expiryDate: Date?
    /// False when the draft was loaded from an existing document and the file hasn't been replaced.
    var isNewFile: Bool = true

    init(kind: DocumentKind, file: PickedFile, expiryDate: Date? = nil) {
        self.kind = kind
        self.file = file
        self.expiryDate = expiryDate
    }

    init(document: FleetDocument) {
        kind = document.kind
        file = document.file
        documentNumber = document.documentNumber ?? ""
        expiryDate = document.expiryDate
        isNewFile = false
    }
}

enum DocumentSync {
    /// Creates, updates or deletes documents so that, for each of `kinds`, the owner's latest
    /// document matches `drafts`. Documents of other kinds (e.g. "Other" added from the vault) are left alone.
    static func apply(
        _ drafts: [DocumentKind: DocumentDraft],
        kinds: [DocumentKind],
        existing: [FleetDocument],
        context: ModelContext,
        attach: (FleetDocument) -> Void
    ) {
        for kind in kinds {
            let current = existing.filter { $0.kind == kind }.max { $0.addedAt < $1.addedAt }
            let number = drafts[kind]?.documentNumber.trimmed ?? ""

            switch (drafts[kind], current) {
            case (nil, nil):
                continue
            case (nil, let current?):
                context.delete(current)
            case (let draft?, let current?):
                if draft.isNewFile {
                    current.fileData = draft.file.data
                    current.fileType = draft.file.type
                    current.addedAt = .now
                }
                current.documentNumber = number.isEmpty ? nil : number
                current.expiryDate = kind.tracksExpiry ? draft.expiryDate : nil
            case (let draft?, nil):
                let document = FleetDocument(
                    kind: kind,
                    documentNumber: number.isEmpty ? nil : number,
                    expiryDate: kind.tracksExpiry ? draft.expiryDate : nil,
                    fileType: draft.file.type,
                    fileData: draft.file.data
                )
                context.insert(document)
                attach(document)
            }
        }
    }
}
