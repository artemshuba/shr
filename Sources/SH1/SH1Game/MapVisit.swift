import SH1Assets
import simd

/// What the story of a map keeps while Harry is there, for the maps whose tables and functions tell it.
struct MapVisit: Sendable {
    /// What the functions have told the camera last. It holds until they release the camera or Harry leaves the room.
    struct Shot: Sendable {
        var eye, target: SIMD3<Float>?
        var limits = CameraLimits()

        /// Nil until the functions have given both.
        func command(cuts: CameraCut) -> CameraCommand? {
            guard let eye, let target else { return nil }

            return .slowShot(eye: eye, target: target, cuts: cuts, limits: limits)
        }

        /// - Returns: What cuts. Nil for a request that has nothing for the shot.
        mutating func take(_ request: ProgramRequest) -> CameraCut? {
            switch request {
            case .eye(let place, let limits, let cut):
                eye = place
                self.limits.move = limits
                return cut ? .eye : []
            case .target(let place, let limits, let cut):
                target = place
                self.limits.turn = limits
                return cut ? .view : []
            case .lookFromBone(let place, let axes):
                eye = place
                target = place - axes.columns.2
                return .all
            default: return nil
            }
        }
    }

    /// The pictures of the original in a second. Its maps look at the world once for each. Without the world the game
    /// is done within one blank of the television instead of two.
    private static let frameRate = 25, worldlessRate = 50
    /// Q12 seconds of such a picture, as the chip counts its lines. The functions round with every picture, so that a
    /// length that changes by a tick would add up to other times.
    private static let pictureLength = 162, worldlessLength = 81

    /// Player_PositionUpdate. This room of the school is flat for Harry, whatever is in its map.
    private static let flatRoom = (map: MapName(1, 0), room: 13)

    let story: MapStory
    /// The functions of the map at work.
    var program: MapProgram
    /// `mapEnemyStates`: one bit for each enemy that has not died for good, for all maps.
    var enemies: [UInt32]
    /// Whether no new enemy may come: SysFlag_NoEnemySpawn.
    var bansEnemies = false
    /// Whether a scene has Harry: g_Player_DisableControl.
    var isHarryDirected = false
    /// How far the light has gone over to another one, from 0 to 1.
    var lightShare: Float?
    var shot = Shot()
    /// What the camera shows for a moment as Harry arrives, before the road takes over.
    var arrivalShot: Shot?
    /// Whether the player holds the view button in this tick.
    var holdsViewButton = false
    /// The same as the functions see it, once for each picture.
    private(set) var viewButton = ViewButton()
    /// The movie of the last row that has shown one.
    var movie: StoryMedia?
    /// The seconds that are left of a voice.
    var voiceTime = 0.0
    /// `g_EndingIdx`: the ending whose song the staff roll has.
    var ending: Int?
    /// The distance to the picture that a scene has chosen. Nil for the usual one.
    var projection: Float?
    /// The number of what Harry holds in a scene instead of his weapon, and its model if it is no weapon.
    private(set) var heldItem: Int?
    private(set) var heldModel: CharacterModel?
    /// Whether the lamp does not shine into the camera. The picture does not have that flare yet.
    var hidesFlare = false
    /// The Q12 seconds of a picture of the original. Nil for a tick without a picture.
    private(set) var frame: Int?
    /// `mapRoomIdx`
    private(set) var room = 0
    /// The light without and with the flashlight.
    private(set) var lights: (off: LightPreset, on: LightPreset)?
    var spawner = StorySpawner()
    /// Those whom the functions of the map move for a row of ``spawner``: the slot there and the one in ``program``.
    var brought = [Int: Int]()
    /// The boss of a fight that a scene divides.
    var restingBoss: (any SceneBoss)?
    var radio = StoryRadio()
    var padlock = PadlockWatch()
    /// `s_MapOverlayHdr.bgmCmd`: the song that rooms ask for. Nil if a function of the map picks it.
    private var song: Int?
    /// The light of a map that is not dark.
    var light: LightPreset? { lights.flatMap { $0.on.hasLamp ? nil : $0.on } }
    /// The numbers behind ``lights`` and how far they have changed.
    private var shownLights: (numbers: SIMD2<Int>?, next: SIMD2<Int>?, share: Float?)?
    /// Starts full, so that the first tick is a frame.
    private var phase = World.hz - frameRate

    /// What the functions of the map have made of it.
    var surroundings: MapSurroundings { program.surroundings }
    /// The enemies of this map in ``enemies``.
    var livingEnemies: UInt32 {
        get { enemies[number] }
        set { enemies[number] = newValue }
    }

    private let number: Int

    /// - Parameter enemies: The maps without an entry still have all of theirs.
    init(_ story: MapStory, map: MapName, enemies: [MapName: UInt32] = [:]) {
        self.story = story
        program = story.program()
        self.enemies = MapName.all.map { enemies[$0] ?? .max }
        number = MapName.all.firstIndex(of: map) ?? 0
        song = story.song
    }

    /// Counts one simulation tick. ``frame`` is there for those on which the original draws a picture.
    ///
    /// - Parameter hidesWorld: Whether a scene shows something else than the world.
    mutating func tick(hidesWorld: Bool) {
        phase += hidesWorld ? Self.worldlessRate : Self.frameRate
        guard phase >= World.hz else {
            frame = nil
            return
        }

        phase -= World.hz
        frame = hidesWorld ? Self.worldlessLength : Self.pictureLength
    }

    /// The same for a demo, which has a picture in every tick.
    mutating func tick(length: Int) { frame = length }

    /// vcPreSetDataInVC_WORK
    mutating func updateViewButton() { viewButton.update(isHeld: holdsViewButton) }

    /// vcSetFirstCamWork. The camera of a room knows nothing of the one before.
    mutating func resetCamera() {
        shot = Shot()
        viewButton = ViewButton()
        updateViewButton()
    }

    /// WorldEnv_Update: the light that the functions of the map have chosen.
    ///
    /// - Returns: Nil as long as it stays the same.
    mutating func updateLights() -> (off: LightPreset, on: LightPreset)? {
        let numbers = surroundings.lights, next = lightShare == nil ? nil : surroundings.nextLights
        if let shownLights, shownLights == (numbers, next, lightShare) { return nil }

        shownLights = (numbers, next, lightShare)
        lights = story.lights(numbers)
        if let last = lights, let next, let share = lightShare, let target = story.lights(next) {
            lights = (last.off.blended(with: target.off, share: share), last.on.blended(with: target.on, share: share))
        }
        return lights
    }

    /// WorldGfx_PlayerHeldItemSet. Nil brings his weapon back.
    mutating func hold(item: Int?) {
        heldItem = item
        heldModel = item.flatMap(HeldThing.init).flatMap(story.model)
    }

    /// The floor that the room has everywhere, native Q12. Nil for one with the floor of its map.
    func levelFloor(in map: MapName) -> Int? { map == Self.flatRoom.map && room == Self.flatRoom.room ? 0 : nil }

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
    mutating func enter() {
        spawner = StorySpawner(program.enemies)
        brought = [:]
        restingBoss = nil
        radio = StoryRadio()
        shownLights = nil
    }

    /// SHR runs a boss from now on that the functions of the map have moved.
    ///
    /// - Parameter row: Its row if a scene has brought it.
    /// - Returns: The slot of the enemy.
    mutating func takeBack(_ actor: ProgramActor, row: Int) -> Int? {
        let known = brought.first { $0.value == actor.slot }?.key
        guard let slot = known ?? spawner.occupy(row: row) else { return nil }

        brought[slot] = nil
        program.remove(actor: actor.slot)
        return slot
    }

    /// The functions of the map can bring other enemies while Harry is there.
    mutating func updateEnemies() {
        let table = program.enemies
        if table != spawner.table { spawner.change(to: table) }
    }
}
