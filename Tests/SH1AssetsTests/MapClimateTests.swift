import SH1TestSupport
import Testing
@testable import SH1Assets

// field_16 and field_17 of src/maps/*/header.c, ae9ba34 EUR, in the order of the story.
private let climates: [(light: Int, weather: Int)] = [
    (1, 2), (1, 2), (1, 2),
    (2, 0), (2, 0), (2, 0), (2, 0), (2, 0), (3, 0), (1, 2),
    (1, 2), (1, 0), (1, 2), (1, 2), (1, 0),
    (1, 1), (1, 1), (1, 0), (2, 0), (2, 0), (2, 0), (1, 1),
    (1, 2), (2, 0), (2, 6), (2, 6), (2, 0), (2, 0), (1, 2),
    (2, 5), (2, 2), (2, 0), (2, 1),
    (2, 6), (2, 0), (2, 0), (2, 5), (2, 0), (2, 0),
    (2, 6), (2, 6), (2, 6), (3, 2),
]

@Test(.needsDisc) func everyMapNamesItsClimate() throws {
    let library = try TestDisc.library()
    #expect(climates.count == MapName.all.count)
    for (name, expected) in zip(MapName.all, climates) {
        let climate = try MapClimate(overlay: library.file(name.file))
        #expect(
            climate.light.rawValue == expected.light && climate.weather.rawValue == expected.weather, "\(name.file)")
    }
}

@Test(.needsDisc) func locationsShareTheFoggyDay() throws {
    for location in Location.allCases {
        #expect(try TestDisc.map(location).climate == MapClimate(light: .day, weather: .heavySnow))
    }
    #expect(Location.allCases.filter(\.isOutdoors) == [.opening, .town])
}
