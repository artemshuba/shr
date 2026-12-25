import SH1Assets

/// func_800D2B90. How a hit bends the moth and how it straightens up again.
struct FloatstingerFlinch: Sendable {
    /// How long it bends and how long it takes to straighten up, seconds in Q12. The second pair follows many hits.
    private static let bending = 1638, straightening = 2867
    private static let longBending = 2457, longStraightening = 4096
    private static let quarter = 1024
    private static let one = 4096

    /// The joints of ``FloatstingerAssets/bends``, 4096 units a turn.
    private(set) var angles: [Int]
    /// FloatstingerFlag_1. It gets angry at the end.
    var angers = false
    private var time = 0

    private var rise: Int { angers ? Self.longBending : Self.bending }
    private var fall: Int { angers ? Self.longStraightening : Self.straightening }
    var isDone: Bool { time > rise + fall }

    init(_ bends: [FloatstingerAssets.Bend]) { angles = bends.map { _ in 0 } }

    mutating func reset() {
        time = 0
        angers = false
        angles = angles.map { _ in 0 }
    }

    mutating func advance(_ delta: Int, bends: [FloatstingerAssets.Bend]) {
        time += delta
        angles = bends.map { bend in
            time < rise
                ? Self.eased(bend.angle, time, of: rise) : bend.angle - Self.eased(bend.angle, time - rise, of: fall)
        }
    }

    /// Halfway between a line and a quarter of a wave.
    private static func eased(_ angle: Int, _ time: Int, of length: Int) -> Int {
        let wave = one - CombatAngles.sine(time * quarter / length + quarter)
        return (angle * time / length + (angle * wave) >> 12) >> 1
    }
}
