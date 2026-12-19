import Foundation
import CoreLocation

/// States, union territories and cities of India, bundled offline in `IndiaLocations.json`.
///
/// Source: countries-states-cities-database (github.com/dr5hn/countries-states-cities-database),
/// licensed under the Open Database License (ODbL 1.0); retrieved 10 Dec 2026.
/// Each city carries its map coordinates, used as a fallback when a road route can't be found.
nonisolated struct IndianCity: Hashable, Sendable, Identifiable {
    let name: String
    let latitude: Double
    let longitude: Double

    var id: String { name }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

nonisolated struct IndianState: Hashable, Sendable, Identifiable, Decodable {
    let name: String
    let code: String
    let type: String
    let cities: [IndianCity]

    var id: String { code }
    var isUnionTerritory: Bool { type == "union territory" }

    enum CodingKeys: String, CodingKey { case name, code, type, cities }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        code = try container.decode(String.self, forKey: .code)
        type = try container.decode(String.self, forKey: .type)
        // Cities are stored compactly as [name, latitude, longitude].
        var list = try container.nestedUnkeyedContainer(forKey: .cities)
        var cities: [IndianCity] = []
        while !list.isAtEnd {
            var entry = try list.nestedUnkeyedContainer()
            let cityName = try entry.decode(String.self)
            let latitude = try entry.decode(Double.self)
            let longitude = try entry.decode(Double.self)
            cities.append(IndianCity(name: cityName, latitude: latitude, longitude: longitude))
        }
        self.cities = cities
    }
}

nonisolated enum IndiaLocations {
    private struct File: Decodable { let states: [IndianState] }

    /// Loaded once, on first use.
    static let states: [IndianState] = {
        guard let url = Bundle.main.url(forResource: "IndiaLocations", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data)
        else { return [] }
        return file.states
    }()

    static func state(named name: String) -> IndianState? {
        states.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Finds a city in free text such as "Dehradun", "Dehradun, Uttarakhand" or "Agra UP".
    /// Prefers a match inside the named state when the text includes one.
    static func city(matching text: String) -> IndianCity? {
        let parts = text.split(whereSeparator: { $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            .filter { !$0.isEmpty }
        guard let cityPart = parts.first else { return nil }
        let statePart = parts.dropFirst().first

        let candidateStates = statePart.flatMap { part in
            states.filter { $0.name.lowercased() == part || $0.code.lowercased() == part }
        }.flatMap { $0.isEmpty ? nil : $0 } ?? states

        for state in candidateStates {
            if let city = state.cities.first(where: { $0.name.lowercased() == cityPart }) { return city }
        }
        return nil
    }
}
