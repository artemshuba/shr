import SH1Assets
import SHCore
import simd

/// What Map_WorldObjectsUpdate of MAP0_S01 keeps between two updates.
struct CafeStory: Sendable {
    /// The Air Screamer passes the window while Harry looks at the map, or as soon as he moves.
    enum FlightCue: Sendable { case none, starts, ends }

    /// Where Harry stands once he has the map, and how he faces.
    static let mapPlace = SIMD2<Float>(4.585938, -267.285156), mapYaw = Float.pi / 2
    /// He counts as moved this close to nothing, in metres and radians.
    private static let stillness: Float = 0.001
    /// The camera lets go of the window once Harry is this far away along an axis.
    private static let leash: Float = 0.7
    /// Q12 seconds that the bird waits for him to move.
    private static let patience = 30720
    private static let lastPicture = 25
    /// Where the radio lies, a little beside its model, and how far it reaches.
    private static let radioSource = SIMD3<Float>(2.3, 0.6, -273.9), radioRange: Float = 16

    var belongings = Belongings()
    var shards = GlassShards()
    /// Q8, D_800E23A1.
    var radioVolume = 224
    /// Whether the camera still looks at the window from the map scene.
    private(set) var watchesWindow = false
    private var idleTime = 0
    /// Q12 pictures of CAFE2.DMS.
    private(set) var flightTime = 0

    /// The bird waits outside until Harry moves.
    mutating func watchWindow() {
        watchesWindow = true
        idleTime = 0
        flightTime = 0
    }

    mutating func leaveWindow() { watchesWindow = false }

    /// The flight past the window, between flags 38 and 42.
    ///
    /// - Parameter rate: Q12 keys a second of the bird's own animation, which also drives the track.
    mutating func advanceFlight(raw: Int, rate: Int, player: TownPlayer, hasStarted: Bool) -> FlightCue {
        let offset = simd_abs(player.groundPosition - Self.mapPlace)
        guard hasStarted else {
            guard offset.max() < Self.stillness, abs((player.yaw - Self.mapYaw).wrapped) < Self.stillness,
                idleTime <= Self.patience
            else { return .starts }

            idleTime += raw
            return .none
        }

        let end = SceneTimer.pictures(Self.lastPicture)
        flightTime = min(end, flightTime + raw * rate / 4096)
        return flightTime == end || offset.max() > Self.leash ? .ends : .none
    }

    /// The two loops of the radio, each as loud as its own entry of the table lets it be.
    func radio(player: SIMD3<Float>, camera: CameraPose) -> [StorySound] {
        [.radioInterference, .radioStatic].map { cue in
            StorySound(
                cue: cue,
                mix: CombatMix(
                    loopAt: Self.radioSource, volume: radioVolume, range: Self.radioRange, trim: cue.trim,
                    player: player, camera: camera))
        }
    }
}
