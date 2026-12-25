import SH1Assets

/// What the story of a map keeps while Harry is there, for the maps whose tables and functions tell it.
struct MapVisit: Sendable {
    /// The pictures of the original in a second. Its maps look at the world once for each.
    private static let frameRate = 25

    let story: MapStory
    /// One bit for each enemy of the map that has not died for good.
    var livingEnemies: UInt32
    /// What the functions of the map have made of it.
    private(set) var surroundings = MapSurroundings()
    /// `mapRoomIdx`
    private(set) var room = 0
    /// The light without and with the flashlight.
    private(set) var lights: (off: LightPreset, on: LightPreset)?
    var spawner = StorySpawner()
    var radio = StoryRadio()
    /// `s_MapOverlayHdr.bgmCmd`: the song that rooms ask for. Nil if a function of the map picks it.
    private var song: Int?
    /// The light of a map that is not dark.
    var light: LightPreset? { lights.flatMap { $0.on.hasLamp ? nil : $0.on } }
    /// What ``surroundings`` belongs to.
    private var situation: MapSituation?
    /// Starts full, so that the first tick is a frame.
    private var phase = World.hz - frameRate

    init(_ story: MapStory, livingEnemies: UInt32 = .max) {
        self.story = story
        self.livingEnemies = livingEnemies
        song = story.song
    }

    /// Counts one simulation tick. Returns true for those on which the original draws a picture.
    mutating func isFrame() -> Bool {
        phase += Self.frameRate
        guard phase >= World.hz else { return false }

        phase -= World.hz
        return true
    }

    /// Map_WorldObjectsUpdate. Returns the new surroundings, or nil as long as nothing has changed.
    mutating func look(at situation: MapSituation) -> MapSurroundings? {
        guard situation != self.situation else { return nil }

        self.situation = situation
        surroundings = story.code.surroundings(in: situation)
        lights = story.lights(in: surroundings)
        return surroundings
    }

    /// Game_MapRoomIdxUpdate
    mutating func findRoom(at position: SIMD2<Float>) { room = story.code.room(at: position) }

    /// Bgm_SongChange and Sd_BgmUpdate as a room loads.
    ///
    /// - Parameter door: The song of the row that Harry has used, or zero for none.
    /// - Returns: The song that plays there. Nil if nothing changes.
    mutating func pickSong(behind door: Int, in situation: MapSituation) -> Int? {
        if door != 0 { song = SoundCatalog.songs.contains(door) ? door : nil }
        return song ?? story.code.song(in: situation)
    }

    /// The enemies of a room. All slots are free again.
    mutating func enter(in situation: MapSituation) {
        spawner = StorySpawner(story.code.enemies(in: situation))
        radio = StoryRadio()
        self.situation = nil
    }
}
