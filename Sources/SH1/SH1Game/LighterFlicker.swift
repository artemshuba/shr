import Foundation

/// How far the light of the lighter falls back towards the darkness. func_800DD0CC, from flag 17 on.
struct LighterFlicker: Sendable {
    /// Q12 percent of the way that count as all of it.
    private static let full = 100 << 12
    /// The middle of the flicker, its least swing, and how much one unit of the slow wave adds, in Q12 percent.
    private static let middle = 4 << 12
    private static let swing = 10_240
    private static let gain = 18_432
    /// Cycles per second in 1/64, and the height of the slow wave.
    private static let rates = 32...95
    private static let heights = 32...63

    /// Q12 seconds since the start of either wave.
    private var slowTime = 0
    private var fastTime = 0
    /// D_800DFB48 in the overlay.
    private var slowRate = 64
    private var height = 48
    private var fastRate = 64
    private var progress = 0

    var share: Float { Float(progress) / Float(Self.full) }

    mutating func update(raw: Int, random: inout CombatRandom) {
        slowTime += raw
        if (slowTime * slowRate) >> 6 >= 4096 {
            slowTime = 0
            slowRate = Self.pick(Self.rates, from: &random)
            height = Self.pick(Self.heights, from: &random)
        }

        // The original reads the time of the fast wave as the angle of the slow one.
        let wave = (height * Self.sine(fastTime)) >> 12
        fastTime += raw
        var angle = (fastTime * fastRate) >> 6
        if angle >= 4096 {
            fastTime = 0
            fastRate = Self.pick(Self.rates, from: &random)
            angle &= 4095
        }

        let reach = ((wave * Self.gain) >> 6) + Self.swing
        progress = max(0, ((reach * Self.sine(angle)) >> 12) + Self.middle)
    }

    private static func pick(_ range: ClosedRange<Int>, from random: inout CombatRandom) -> Int {
        range.lowerBound + random.rand16() % range.count
    }

    private static func sine(_ angle: Int) -> Int {
        Int((sin(Double(angle & 4095) * .pi / 2048) * 4096).rounded())
    }
}
