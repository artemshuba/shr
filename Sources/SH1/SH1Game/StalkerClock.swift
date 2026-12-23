import SH1Assets

typealias StalkerPlayback = EnemyPlayback<StalkerMotion>

/// Animation half of sharedFunc_800D6970. The controller picks a motion
/// together with the key it leaves and the key it enters. Some links aim
/// at the middle of their row, so that a swipe can start on either foot.
struct StalkerClock: Sendable {
    /// Origins that tell the walk link which pose it leaves.
    static let afterSwipe = 15, afterStand = 55
    /// Origin of a swipe that waits for the end of a stride.
    static let afterStride = 29

    /// Speed of the walk row, in keys per metre walked. Q12.
    private static let stride = 125_624
    /// The stride keeps moving at this pace when the Stalker stands. Q12.
    private static let slowest = 409
    /// The last stride before a swipe never runs slower than this. Q12.
    private static let hurried = 6144

    private(set) var playback: StalkerPlayback
    /// keyframeIdx_FC. Which row this counts from depends on the motion.
    var origin = 0
    /// relKeyframeIdx_FE, usually counted from the first key of the new row.
    var entry = 0

    /// Blend weight during a link, otherwise the position between two keys.
    var fraction: Int { playback.active ? playback.time & 4095 : playback.alpha }

    /// Stalker_Init starts every fighting Stalker on the first walk key.
    init(_ assets: StalkerAssets) {
        playback = StalkerPlayback(.walk, tracks: assets.tracks)
    }

    init(_ playback: StalkerPlayback, origin: Int = 0, entry: Int = 0) {
        self.playback = playback
        self.origin = origin
        self.entry = entry
    }

    mutating func link(_ motion: StalkerMotion) {
        playback.link(motion)
    }

    /// Another row over the same keys takes over where this one stands.
    mutating func redirect(_ motion: StalkerMotion) {
        playback.redirect(motion)
    }

    mutating func advance(delta: Int, speed: Int, assets: StalkerAssets) {
        let motion = playback.motion
        let track = assets.tracks[motion]
        let first = track.keys.lowerBound + (motion.entersMidway ? entry : 0)
        let rate = playback.active ? rate(track.rate, speed: speed) : track.link
        playback.tick(delta: delta, rate: rate, keys: first...track.keys.upperBound, following: track.next)

        // Stalker_CollisionUpdate leaves this mark on every active update.
        if playback.motion == .swipe, playback.active { origin = Self.afterSwipe }
    }

    /// Rows 7, 30 and 37 have no rate of their own.
    private func rate(_ constant: Int, speed: Int) -> Int {
        func paced(_ minimum: Int) -> Int { (max(speed, minimum) * Self.stride) >> 12 }
        switch playback.motion {
        case .swipe:
            switch playback.frame {
            case 50...58: return 24 * 4096
            case 59...65: return 32 * 4096
            default: return paced(Self.slowest)
            }
        case .walk: return paced(Self.slowest)
        case .finishStride: return paced(Self.hurried)
        default: return constant
        }
    }
}
