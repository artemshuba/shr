import Foundation

/// The story of a map as its tables and functions tell it: doors, remarks, pictures, things, enemies and scenes.
///
/// ``OpeningTrack`` and ``CafeTrack`` have scenes that SHR has written out. In the other maps ``MapProgram`` runs them. A
/// scene that calls something SHR does not know stays away, and ``missingCalls`` names it. A class, for the same reason as
/// ``CafeTrack``.
package final class MapStory: Sendable {
    package let code: MapCode
    package let events: [MapEvent]
    /// The rows of ``events`` that ``MapProgram`` has to run, because nothing simpler says what they do.
    package let sceneRows: Set<Int>
    /// What the scenes call that SHR does not know, by the slots of their functions.
    package let missingCalls: [Int: Set<UInt32>]
    /// The song that the map starts with. Nil if ``MapCode/song(in:)`` picks it.
    package let song: Int?
    package let sounds: StorySounds
    package let subtitleFont: Atlas
    /// The cursor of the riddles, which is drawn at half of its size.
    package let cursor: DiscPicture
    /// The words for yes and no, in this order.
    package let answers: [String]
    /// The hints after Harry's death, in the order of the files.
    package let tips: [DiscPicture]
    /// What Harry does in the scenes of the map. Nil if he does nothing of his own.
    package let heroKeys: HeroKeys?

    /// The models of ``actor(_:)``.
    private let actors: [Int: CharacterModel]

    /// Nil for a map without rain.
    let rainSprites: RainSprites?
    /// Nil for a map that draws no particles of its own.
    package let particleSheets: ParticleSheets?
    /// Nil for a map without televisions.
    package let televisionSheets: TelevisionSheets?
    /// Nil for a map that does not draw its ground itself.
    package let groundSheet: PaintedGroundSheet?
    /// Whether functions of the map draw light over the picture: ``ScreenShape``.
    package var drawsShapes: Bool { code.drawsShapes }
    /// Nil where no scene lights a fire.
    package let fireSprites: FireSprites?
    /// Whether the map consists of rooms. See ``MapArea/isInterior``.
    package let isInterior: Bool
    private let light: MapClimate.Light

    private let texts: MapMessages
    private let map: MapName
    private let library: Library

    /// The movies count back from this file: SysState_Fmv_Update.
    private static let lastMovie = 2308

    init(
        _ map: MapName, overlay: Data, texts: MapMessages, language: TextLanguage, library: Library
    ) throws {
        self.map = map
        self.texts = texts
        self.library = library
        let code = try MapCode(
            overlay: overlay, program: library.program, executable: library.executable, map: map)
        self.code = code
        let events = try MapEvent.decode(overlay)
        self.events = events
        let scenes = events.filter { Self.isScene($0, code: code) }
        sceneRows = Set(scenes.map(\.row))
        missingCalls = Dictionary(
            Set(scenes.compactMap(\.slot)).map { ($0, code.missingCalls(ofSlot: $0)) }, uniquingKeysWith: { $1 }
        ).filter { !$0.value.isEmpty }

        isInterior = try MapArea(overlay: overlay, program: library.program).isInterior
        light = try MapClimate(overlay: overlay).light
        let header = try SoundCatalog.MapHeader(overlay: overlay)
        song = header.song
        sounds = try StorySounds(ambience: header.ambience, catalog: library.soundCatalog(), library: library)
        subtitleFont = try Atlas.subtitles(library.file("1ST/FONT16.TIM"))
        cursor = try library.picture("TIM/BG_ETC.TIM", origin: [0, 64], size: [32, 32])
        rainSprites = Location(map).hasRain ? try RainSprites(library.file("TIM/BG_ETC.TIM")) : nil
        particleSheets = code.drawsParticles ? try ParticleSheets(library) : nil
        televisionSheets = code.isMall ? try TelevisionSheets(library) : nil
        groundSheet = try PaintedGroundSheet(code.ground, library: library)
        fireSprites = code.drawsFire ? try FireSprites(library.file("TIM/FIRE.TIM")) : nil
        answers = try StoryPrompt.answers(in: texts)
        tips = try library.tips(in: language)
        heroKeys = try library.heroKeys(of: map)
        actors = try code.actors.reduce(into: [:]) { actors, character in
            actors[character] = try library.storyCharacter(character)
        }
    }

    /// The rows that the game can answer without a scene of the map's own.
    package var playableRows: [MapEvent] {
        events.filter { event in
            event.slot.flatMap { missingCalls[$0] } == nil || !sceneRows.contains(event.row)
        }
    }

    /// What the function of a row does. Nil for a scene of its own.
    package func action(of row: MapEvent, in situation: MapSituation) -> EventAction? {
        guard let slot = row.slot else { return nil }

        return code.action(ofRow: row.row, slot: slot, in: situation)
    }

    /// WorldEnv_MapPresetSet: the light with the flashlight off and on, unless the functions of the map have changed it.
    ///
    /// - Parameter numbers: What the functions have chosen. Nil for the light of the map.
    package func lights(_ numbers: SIMD2<Int>?) -> (off: LightPreset, on: LightPreset)? {
        let usual: SIMD2<Int> =
            switch light {
            case .day: SIMD2(repeating: isInterior ? LightPreset.dayIndoors : LightPreset.day)
            case .dark: isInterior ? LightPreset.darkIndoors : LightPreset.dark
            case .special: SIMD2(repeating: LightPreset.special)
            }
        let numbers = numbers ?? usual
        guard let off = try? LightPreset(numbers.x, in: library.program),
            let on = try? LightPreset(numbers.y, in: library.program)
        else { return nil }

        return (off, on)
    }

    /// The flags that a row waits for can change what its function does.
    private static func isScene(_ row: MapEvent, code: MapCode) -> Bool {
        guard let slot = row.slot else { return false }

        let flags: Set<Int> = row.requiredFlag == 0 ? [] : [row.requiredFlag]
        return code.action(ofRow: row.row, slot: slot, in: MapSituation(flags: flags)) == nil
    }
}

/// What the events show. The game reads it as it needs it, like the original.
extension MapStory {
    /// Empty for a message that is none, or for one that only asks.
    package func pages(from message: Int) -> [StoryPage] {
        (try? StoryPage.group(from: message, in: texts)) ?? []
    }

    /// The functions of the map, ready to run.
    package func program() -> MapProgram {
        MapProgram(code, skeletons: actors.mapValues(\.motion.restingPlaces)) { [library] number in
            (try? library.path(ofFile: number)).flatMap { try? library.file($0) }
        }
    }

    /// Somebody whom the map itself moves. Nil for one whom SHR cannot show.
    ///
    /// - Parameter character: `e_CharaId`
    package func actor(_ character: Int) -> CharacterModel? { actors[character] }

    package func model(of thing: HeldThing) -> CharacterModel? { try? library.model(of: thing) }

    package func staffRoll() -> StaffRoll? { try? library.staffRoll() }

    /// What a message asks after its pages, if it has any.
    package func question(_ message: Int) -> StoryPrompt? {
        let pages = pages(from: message)
        guard pages.last?.endsGroup != true else { return nil }

        return try? StoryPrompt(message, after: pages.count, in: texts)
    }

    package func item(_ item: StoryItem) -> ItemModel? { try? ItemModel(item, map: map, in: library) }

    package func model(of thing: ThingPicture.Thing) -> ItemModel? { try? ItemModel(thing, in: library) }

    /// The picture of a file, by its number. It may be wider than the screen and have more there: ``screen(_:)``.
    package func picture(_ file: Int, palette: Int = 0) -> DiscPicture? {
        (try? library.path(ofFile: file)).flatMap { try? library.picture($0, palette: palette) }
    }

    /// What Screen_BackgroundImgDraw shows of a picture.
    package func screen(_ file: Int) -> DiscPicture? { picture(file)?.leading(columns: 320) }

    /// The keys that a scene loads for Harry in the place of ``heroKeys``.
    package func heroKeys(file: Int) -> HeroKeys? {
        (try? library.path(ofFile: file)).flatMap { try? library.file($0) }.flatMap { HeroKeys(bank: $0) }
    }

    /// The seconds of a line that SD_Call plays.
    package func voiceLength(_ command: Int) -> Double {
        // The header of a WAVE file ends with the number of its bytes.
        (try? library.voice(command: command)).map { Double($0.u32(40)) / Double($0.u32(28)) } ?? 0
    }

    package func paperMap(_ map: Int) -> DiscPicture? { library.paperMap(map) }

    /// The sounds of a door as Harry leaves and once he is there.
    package func sounds(of door: MapEvent.MapSound) -> (opens: StorySounds.Cue?, closes: StorySounds.Cue?) {
        guard let pair = try? library.program.doorSounds(door.rawValue) else { return (nil, nil) }

        /// Sfx_Base, the first entry of the table, is silence: Sd_SfxPlay returns at once.
        func cue(_ id: Int) -> StorySounds.Cue? {
            id == 0 || id == SoundCatalog.firstEffect ? nil : StorySounds.Cue(rawValue: id)
        }
        return (cue(pair.opens), cue(pair.closes))
    }

    /// A movie by the parameter of its row. It has no voices, which belong to the scenes.
    static func movie(_ parameter: Int, in library: Library) throws -> String {
        try library.path(ofFile: lastMovie - parameter)
    }

    package func movie(_ parameter: Int) -> StoryMedia? {
        try? library.storyMedia(movie: Self.movie(parameter, in: library), commands: [])
    }
}
