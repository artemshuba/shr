/// How the lamp of the boiler room burns during a fight, Map_WorldObjectsUpdate of MAP1_S05 with event flag 129 set.
struct LampFlicker: Sendable {
    /// Rates and the depth of the slow wave until the first draw.
    private static let firstRate = 64, firstDepth = 48
    /// What the game draws them from.
    private static let rates = 32...95, depths = 32...63
    /// Q12(1.35), Q12(0.9) and Q12(0.6).
    private static let middle = 5529, swing = 3686, share = 2457
    /// Rates count in 1/64 of a turn a second.
    private static let rateShift = 6

    /// `g_SysWork.lightIntensity`, Q12.
    private(set) var intensity = Self.middle
    /// Time since the last draw of the slow and of the quick wave, Q12 seconds.
    private var slowTime = 0, quickTime = 0
    private var slowRate = Self.firstRate, quickRate = Self.firstRate
    private var depth = Self.firstDepth
    private var random = CombatRandom()

    /// - Parameter raw: Elapsed Q12 seconds.
    mutating func advance(_ raw: Int) {
        slowTime += raw
        if slowTime * slowRate >= 64 * 4096 {
            slowTime = 0
            slowRate = draw(Self.rates)
            depth = draw(Self.depths)
        }

        // The slow wave takes the phase of the quick one, as in the original.
        let wave = (depth * CombatAngles.sine(quickTime)) >> 12
        quickTime += raw
        var phase = (quickTime * quickRate) >> Self.rateShift
        if phase >= 4096 {
            quickTime = 0
            quickRate = draw(Self.rates)
            phase &= 4095
        }
        intensity = Self.middle + ((Self.swing + (wave * Self.share) >> 12) * CombatAngles.sine(phase)) >> 15
    }

    /// Rng_GenerateUInt.
    private mutating func draw(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + random.rand16(.flicker) % range.count
    }
}
