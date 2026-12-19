import Foundation
import MapKit
import CoreLocation

/// Works out the distance between a trip's origin and destination.
///
/// 1. Finds each place with Apple Maps search (biased to India), or the bundled city list.
/// 2. Asks Apple Maps for a driving route and uses its road distance.
/// 3. If no road route is available (offline, or an unusual place), returns the straight-line
///    distance, clearly labelled, so the owner can correct it.
nonisolated enum RouteDistance {
    struct Result: Equatable, Sendable {
        enum Method: Sendable { case road, straightLine }

        let kilometres: Double
        let travelMinutes: Int?
        let method: Method

        var summary: String {
            let km = kilometres.formatted(.number.precision(.fractionLength(0)))
            switch method {
            case .road:
                let time = travelMinutes.map { minutes in
                    minutes >= 60 ? " · about \(minutes / 60) h \(minutes % 60) min drive" : " · about \(minutes) min drive"
                } ?? ""
                return "\(km) km by road (Apple Maps)\(time)"
            case .straightLine:
                return "\(km) km in a straight line — road route unavailable, please check"
            }
        }
    }

    /// India-wide search bias.
    private static let indiaRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 22.5, longitude: 79.0),
        span: MKCoordinateSpan(latitudeDelta: 30, longitudeDelta: 30)
    )

    static func calculate(from origin: String, to destination: String) async -> Result? {
        async let start = place(origin)
        async let end = place(destination)
        guard let start = await start, let end = await end else { return nil }

        let request = MKDirections.Request()
        request.source = start
        request.destination = end
        request.transportType = .automobile
        if let route = try? await MKDirections(request: request).calculate().routes.first, route.distance > 0 {
            return Result(kilometres: route.distance / 1000,
                          travelMinutes: Int((route.expectedTravelTime / 60).rounded()),
                          method: .road)
        }

        let a = CLLocation(latitude: start.placemark.coordinate.latitude, longitude: start.placemark.coordinate.longitude)
        let b = CLLocation(latitude: end.placemark.coordinate.latitude, longitude: end.placemark.coordinate.longitude)
        let metres = a.distance(from: b)
        guard metres > 0 else { return nil }
        return Result(kilometres: metres / 1000, travelMinutes: nil, method: .straightLine)
    }

    private static func place(_ text: String) async -> MKMapItem? {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2 else { return nil }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query.lowercased().contains("india") ? query : "\(query), India"
        request.region = indiaRegion
        if let item = try? await MKLocalSearch(request: request).start().mapItems.first {
            return item
        }
        // Offline or not found: fall back to the bundled city list.
        if let city = IndiaLocations.city(matching: query) {
            return MKMapItem(placemark: MKPlacemark(coordinate: city.coordinate))
        }
        return nil
    }
}
