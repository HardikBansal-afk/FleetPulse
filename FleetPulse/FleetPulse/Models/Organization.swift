import Foundation
import SwiftData

// MARK: - Business type

/// What kind of fleet the owner runs. Drives which vehicle types are offered when adding vehicles
/// and booking trips.
nonisolated enum OrganizationType: String, Codable, CaseIterable, Identifiable {
    case truckRental
    case taxi
    case carRental
    case busOperator
    case lastMileDelivery
    case mixed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .truckRental: "Truck Rental / Logistics"
        case .taxi: "Taxi / Cab Service"
        case .carRental: "Car Rental (Self-drive)"
        case .busOperator: "Bus / Travel Operator"
        case .lastMileDelivery: "Last-mile Delivery"
        case .mixed: "Mixed Fleet"
        }
    }

    var subtitle: String {
        allowedVehicleTypes.prefix(4).map(\.rawValue).joined(separator: ", ")
            + (allowedVehicleTypes.count > 4 ? "…" : "")
    }

    var symbol: String {
        switch self {
        case .truckRental: "truck.box.fill"
        case .taxi: "car.fill"
        case .carRental: "key.fill"
        case .busOperator: "bus.fill"
        case .lastMileDelivery: "shippingbox.fill"
        case .mixed: "square.grid.2x2.fill"
        }
    }

    var allowedVehicleTypes: [VehicleType] {
        switch self {
        case .truckRental: [.miniTruck, .lcv, .hcv, .trailer, .reefer, .tanker]
        case .taxi: [.hatchback, .sedan, .suv, .muv, .luxury, .autoRickshaw]
        case .carRental: [.hatchback, .sedan, .suv, .muv, .luxury]
        case .busOperator: [.tempoTraveller, .miniBus, .seaterBus, .sleeperBus]
        case .lastMileDelivery: [.cargoTwoWheeler, .cargoThreeWheeler, .miniTruck, .lcv]
        case .mixed: VehicleType.allCases
        }
    }
}

extension VehicleType {
    /// Types to offer in a picker: the organisation's list, plus any type already in use, so a vehicle
    /// added before a business-type change never ends up with an unselectable type.
    static func options(for type: OrganizationType?, including extra: [VehicleType] = []) -> [VehicleType] {
        let base = type?.allowedVehicleTypes ?? VehicleType.allCases
        var seen = Set<VehicleType>()
        return (base + extra).filter { seen.insert($0).inserted }
    }
}

// MARK: - Organization

@Model
final class Organization {
    var id: UUID
    var name: String
    var businessType: OrganizationType
    var ownerName: String
    var email: String
    var phone: String
    var city: String
    /// State or union territory, picked from the bundled list. Defaults keep older stores migrating.
    var state: String = ""
    var createdAt: Date
    var hasCompletedOnboarding: Bool
    /// True while the fleet holds demo data the owner chose to explore after signing up.
    var isUsingDemoData: Bool = false

    init(
        id: UUID = UUID(),
        name: String,
        businessType: OrganizationType,
        ownerName: String,
        email: String,
        phone: String,
        city: String = "",
        createdAt: Date = .now,
        hasCompletedOnboarding: Bool = false
    ) {
        self.id = id
        self.name = name
        self.businessType = businessType
        self.ownerName = ownerName
        self.email = email
        self.phone = phone
        self.city = city
        self.createdAt = createdAt
        self.hasCompletedOnboarding = hasCompletedOnboarding
    }

    /// "Dehradun, Uttarakhand", or whichever part is known.
    var location: String {
        [city, state].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "FP" : letters.uppercased()
    }
}
