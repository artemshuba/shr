import SH1Assets

/// What a map does that SHR has no answer for yet, read from its own tables and functions.
package struct MapGaps: Sendable {
    /// Rows of the event table by the slot of the function that they call. Its scene belongs to the map alone.
    package private(set) var scenes = [Int: [Int]]()
    package private(set) var movies = [Int]()
    package private(set) var saveRows = [Int]()
    /// Rows that wait for Harry to use a thing.
    package private(set) var itemRows = [Int]()
    /// `e_CharaId` and the first step of enemies that SHR cannot make.
    package private(set) var enemies = Set<SIMD2<Int>>()
    /// Roads that look over Harry's shoulder.
    package private(set) var roads = [Int]()
    /// Functions of the main program that the world of the map calls, by their addresses.
    package private(set) var calls = Set<UInt32>()
    package private(set) var weather = MapClimate.Weather.none
    package private(set) var effects = Set<String>()

    /// - Parameter map: Read with its story.
    package init?(_ map: MapScene) {
        guard let story = map.story else { return nil }

        let playable = Set(story.playableRows.map(\.row)), situation = MapSituation()
        for event in story.events where !playable.contains(event.row) {
            switch event.target {
            case .movie: movies.append(event.row)
            case .save: saveRows.append(event.row)
            case .function(let slot) where story.unportedRows.contains(event.row):
                scenes[slot, default: []].append(event.row)
            default: itemRows.append(event.row)
            }
        }

        let spawns = story.code.enemies(in: situation).rows
        enemies = Set(spawns.filter { !StoryEnemyFactory.canMake($0) }.map { SIMD2($0.character, $0.start) })
        roads = map.cameraZones.filter { if case .shoulder = $0.view { true } else { false } }.map(\.id)
        calls = story.code.surroundings(in: situation).unknownCalls
        weather = map.location.hasWeather ? .none : map.climate.weather
        effects = map.effects
    }
}

extension MapGaps {
    /// One line for each kind of gap. Empty for a map without any.
    package var lines: [String] {
        func list(_ rows: [Int]) -> String { rows.map(String.init).joined(separator: ", ") }

        var lines = scenes.sorted { $0.key < $1.key }.map { "Scene of function \($0.key): rows \(list($0.value))" }
        if !movies.isEmpty { lines.append("Movies: rows \(list(movies))") }
        if !itemRows.isEmpty { lines.append("Things to use: rows \(list(itemRows))") }
        if !saveRows.isEmpty { lines.append("Places to save: rows \(list(saveRows))") }
        for enemy in enemies.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) {
            lines.append("Enemy: character \(enemy.x), first step \(enemy.y)")
        }
        if weather != .none { lines.append("Weather: \(weather)") }
        if !effects.isEmpty { lines.append("Surfaces with an effect: \(effects.sorted().joined(separator: ", "))") }
        if !roads.isEmpty { lines.append("Camera over the shoulder: roads \(list(roads))") }
        if !calls.isEmpty {
            let addresses = calls.sorted().map { "0x" + String($0, radix: 16) }
            lines.append("Calls from the function of the world: \(addresses.joined(separator: ", "))")
        }
        return lines
    }
}
