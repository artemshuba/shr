import SH1Assets

/// The drool that falls from the head and hangs in the open jaws, sharedFunc_800D4070.
struct SplitHeadDrool: Sendable {
    /// A drop at the moment that it comes loose. The point is Q8, the speed Q12.
    struct Drop: Equatable, Sendable {
        let point: SIMD3<Int>
        let speed, heading: Int
    }

    /// The joints of the right half of the head come first.
    private static let firstLeftJoint = 20
    /// The keys of the bite where the head snaps open and flings drops aside, and the ones where it stays shut to them.
    private static let flinging = 15...19, holding = 20...35
    private static let flingSpeed = 8192
    /// How many of the spots the head has while it is closed.
    private static let closedSpots = 22
    /// TIMESTEP_60_FPS
    private static let fadeStep = 68

    /// field_EA, how bright the strands are. They fade once it lies dead.
    private(set) var glow = 196

    /// One frame of chances for a drop.
    func drip(_ control: SplitHeadControl, pose: EnemyPose, spots: [SplitHeadAssets.Spot], random: inout CombatRandom)
        -> Drop?
    {
        let playback = control.playback, key = playback.frame, motion = playback.motion
        guard motion != .lie, motion != .lieOpen, !Self.holding.contains(key) else { return nil }

        let isFlung = Self.flinging.contains(key)
        guard
            isFlung || (motion == .roar || motion == .retreat) && random.rand16(.drop) & 3 == 0
                || random.rand16(.drop) & 31 == 0
        else { return nil }

        let count = motion == .headbutt && playback.active ? spots.count : Self.closedSpots
        let spot = spots[random.rand16(.drop) % count]
        let point = pose.joint(spot) &>> 4
        if isFlung {
            let side = spot.joint < Self.firstLeftJoint ? 1024 : -1024
            return Drop(point: point, speed: Self.flingSpeed, heading: (control.yaw + side) & 4095)
        }

        let turn = control.speed > 0 ? 0 : 2048
        return Drop(point: point, speed: abs(control.speed) >> 1, heading: (control.yaw + turn) & 4095)
    }

    /// Whether strands hang in the jaws. They lose their light on every frame of a death in a bite.
    mutating func hangs(_ playback: EnemyPlayback<SplitHeadMotion>, control: Int) -> Bool {
        switch playback.motion {
        case .dieOpen, .lieOpen:
            glow = max(0, glow - control / Self.fadeStep)
            return true
        case .swallow: return true
        case .roar, .bite: return playback.active
        case .headbutt, .stagger, .die, .retreat, .stand, .walk, .lie: return false
        }
    }
}
