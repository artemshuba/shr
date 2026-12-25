import SH1Assets

/// The body of the boss in the scene after the fight, Incubator_Update.
struct IncubatorFall: Sendable {
    var playback: EnemyPlayback<IncubatorMotion>
    var yaw = 0
    /// Q12
    var fade = 0

    /// Whether it has come to rest on the last key. CharaAnimCmd_AwaitAnimEnd
    var isOver: Bool { playback.active && !isMoving }
    private let last: Int
    private var isMoving: Bool { playback.key < last }

    /// IncubatorControl_3. The body goes on from its pose in the fight.
    init(from fight: EnemyPlayback<MonsterIncubatorMotion>, tracks: EnemyTracks<IncubatorMotion>) {
        let track = tracks[.falls]
        last = track.keys.upperBound
        playback = EnemyPlayback(.falls, tracks: tracks, key: fight.key)
        playback.link(.falls)
    }
}
