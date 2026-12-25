import SH1Assets

/// What a map does that SHR has no answer for yet, read from its own tables and functions.
package struct MapGaps: Sendable {
    /// Rows of the event table by the slot of the function that they call. Its scene belongs to the map alone.
    package private(set) var scenes = [Int: [Int]]()
    /// The functions of the main program that keep the scenes of ``scenes`` from playing, by the same slots.
    package private(set) var sceneCalls = [Int: Set<UInt32>]()
    /// Calls that scenes make without SHR showing what they draw, by the slots of their functions.
    package private(set) var hiddenCalls = [Int: Set<UInt32>]()
    package private(set) var movies = [Int]()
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
            case .function(let slot):
                scenes[slot, default: []].append(event.row)
                sceneCalls[slot, default: []].formUnion(story.missingCalls[slot] ?? [])
            default: break
            }
        }

        for slot in Set(story.events.filter { story.sceneRows.contains($0.row) }.compactMap(\.slot)) {
            let calls = story.code.hiddenCalls(ofSlot: slot)
            if !calls.isEmpty { hiddenCalls[slot] = calls }
        }

        let spawns = story.code.enemies(in: situation).rows
        let unknown = spawns.filter { !StoryEnemyFactory.canMake($0) && !story.code.actors.contains($0.character) }
        enemies = Set(unknown.map { SIMD2($0.character, $0.start) })
        roads = map.cameraZones.filter { if case .shoulder = $0.view { true } else { false } }.map(\.id)
        calls = story.code.missingWorldCalls
        // It snows in the last room only while Harry runs away, and the code of the map asks for that itself.
        weather = map.location.hasWeather || map.location == .nowhere ? .none : map.climate.weather
        effects = map.effects
    }
}

extension MapGaps {
    /// One line for each kind of gap. Empty for a map without any.
    package var lines: [String] {
        func list(_ rows: [Int]) -> String { rows.map(String.init).joined(separator: ", ") }
        func addresses(_ calls: Set<UInt32>) -> String {
            calls.sorted().map { "0x" + String($0, radix: 16) }.joined(separator: ", ")
        }

        var lines = scenes.sorted { $0.key < $1.key }.map { slot, rows in
            let calls = sceneCalls[slot] ?? [], reason = calls.isEmpty ? "" : ", for its calls of \(addresses(calls))"
            return "Scene of function \(slot): rows \(list(rows))\(reason)"
        }
        lines += hiddenCalls.sorted { $0.key < $1.key }.map { slot, calls in
            "Scene of function \(slot) plays without what it draws with \(addresses(calls))"
        }
        if !movies.isEmpty { lines.append("Movies: rows \(list(movies))") }
        for enemy in enemies.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) {
            lines.append("Enemy: character \(enemy.x), first step \(enemy.y)")
        }
        if weather != .none { lines.append("Weather: \(weather)") }
        if !effects.isEmpty { lines.append("Surfaces with an effect: \(effects.sorted().joined(separator: ", "))") }
        if !roads.isEmpty { lines.append("Camera over the shoulder: roads \(list(roads))") }
        if !calls.isEmpty { lines.append("Calls from the function of the world: \(addresses(calls))") }
        return lines
    }
}
