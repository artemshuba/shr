import Foundation

/// The story of a map as far as its tables and functions tell it: doors, remarks, pictures, things and enemies.
///
/// ``OpeningTrack`` and ``CafeTrack`` have scenes that SHR has written out. In the other maps a scene of their own stays
/// away, and ``unportedRows`` names it. A class, for the same reason as ``CafeTrack``.
package final class MapStory: Sendable {
    package let code: MapCode
    package let events: [MapEvent]
    /// The rows of ``events`` whose function has a scene of its own.
    package let unportedRows: Set<Int>
    /// The song that the map starts with. Nil if ``MapCode/song(in:)`` picks it.
    package let song: Int?
    package let sounds: StorySounds
    package let subtitleFont: Atlas
    /// The words for yes and no, in this order.
    package let answers: [String]
    /// The hints after Harry's death, in the order of the files.
    package let tips: [DiscPicture]

    /// Whether the map consists of rooms. See ``MapArea/isInterior``.
    package let isInterior: Bool
    private let light: MapClimate.Light

    private let overlay: Data
    private let map: MapName
    private let library: Library

    private static let paperMaps = "TIM/MP_0TOWN.TIM"
    /// The movies count back from this file: SysState_Fmv_Update.
    private static let lastMovie = 2308

    init(_ map: MapName, overlay: Data, library: Library) throws {
        self.map = map
        self.overlay = overlay
        self.library = library
        let code = try MapCode(
            overlay: overlay, program: library.program, executable: library.executable, map: map)
        self.code = code
        let events = try MapEvent.decode(overlay)
        self.events = events
        unportedRows = Set(events.filter { Self.isUnported($0, code: code) }.map(\.row))

        isInterior = try MapArea(overlay: overlay, program: library.program).isInterior
        light = try MapClimate(overlay: overlay).light
        let header = try SoundCatalog.MapHeader(overlay: overlay)
        song = header.song
        sounds = try StorySounds(ambience: header.ambience, catalog: library.soundCatalog(), library: library)
        subtitleFont = try Atlas.subtitles(library.file("1ST/FONT16.TIM"))
        answers = try StoryPrompt.answers(in: overlay)
        tips = try library.tips()
    }

    /// The rows that the game can answer without a scene of the map's own.
    package var playableRows: [MapEvent] {
        let movie = Self.firstMovie(in: events)?.row
        return events.filter { event in
            switch event.target {
            case .save: false
            case .movie: event.row == movie
            default: !unportedRows.contains(event.row) && event.activation != .item
            }
        }
    }

    /// What the function of a row does. Nil for a scene that has no port.
    package func action(of row: MapEvent, in situation: MapSituation) -> EventAction? {
        guard case .function(let slot) = row.target else { return nil }

        return code.action(ofRow: row.row, slot: slot, in: situation)
    }

    /// WorldEnv_MapPresetSet: the light with the flashlight off and on, unless the functions of the map have changed it.
    package func lights(in surroundings: MapSurroundings) -> (off: LightPreset, on: LightPreset)? {
        let usual: SIMD2<Int> =
            switch light {
            case .day: SIMD2(repeating: isInterior ? LightPreset.dayIndoors : LightPreset.day)
            case .dark: isInterior ? LightPreset.darkIndoors : LightPreset.dark
            case .special: SIMD2(repeating: LightPreset.special)
            }
        let numbers = surroundings.lights ?? usual
        guard let off = try? LightPreset(numbers.x, in: library.program),
            let on = try? LightPreset(numbers.y, in: library.program)
        else { return nil }

        return (off, on)
    }

    /// The movie that a map begins with. All others belong to scenes.
    static func firstMovie(in events: [MapEvent]) -> (row: Int, parameter: Int)? {
        events.lazy.compactMap { event in
            guard case .movie(let parameter) = event.target, event.requiredFlag == 0 else { return nil }

            return (event.row, parameter)
        }.first
    }

    /// The flags that a row waits for can change what its function does.
    private static func isUnported(_ row: MapEvent, code: MapCode) -> Bool {
        guard case .function(let slot) = row.target else { return false }

        let flags: Set<Int> = row.requiredFlag == 0 ? [] : [row.requiredFlag]
        return code.action(ofRow: row.row, slot: slot, in: MapSituation(flags: flags)) == nil
    }
}

/// What the events show. The game reads it as it needs it, like the original.
extension MapStory {
    /// Empty for a message that is none.
    package func pages(from message: Int) -> [StoryPage] {
        (try? StoryPage.group(from: message, in: overlay)) ?? []
    }

    package func question(_ message: Int) -> StoryPrompt? { try? StoryPrompt(message, in: overlay) }

    package func item(_ item: StoryItem) -> ItemModel? { try? ItemModel(item, map: map, in: library) }

    /// The picture of a file, by its number.
    package func picture(_ file: Int) -> DiscPicture? {
        (try? library.path(ofFile: file)).flatMap { try? library.picture($0) }
    }

    package func paperMap(_ map: Int) -> DiscPicture? {
        guard let first = try? library.number(ofFile: Self.paperMaps),
            let offset = try? library.program.paperMapFile(map)
        else { return nil }

        return picture(first + offset)
    }

    /// The sounds of a door as Harry leaves and once he is there.
    package func sounds(of door: MapEvent.MapSound) -> (opens: StorySounds.Cue?, closes: StorySounds.Cue?) {
        guard let pair = try? library.program.doorSounds(door.rawValue) else { return (nil, nil) }

        func cue(_ id: Int) -> StorySounds.Cue? { id == 0 ? nil : StorySounds.Cue(rawValue: id) }
        return (cue(pair.opens), cue(pair.closes))
    }

    /// The path of a movie, by the parameter of its row.
    static func movie(_ parameter: Int, in library: Library) throws -> String {
        try library.path(ofFile: lastMovie - parameter)
    }
}
