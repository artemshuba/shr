/// Separate from the game's generator, whose order of draws the combat depends on.
struct ParticleRandom {
    private var state: UInt32

    init(seed: Int) { state = UInt32(truncatingIfNeeded: seed) &* 2_654_435_761 &+ 1514 }

    mutating func next(_ range: ClosedRange<Float>) -> Float {
        state = state &* 1_664_525 &+ 1_013_904_223
        return range.lowerBound + (range.upperBound - range.lowerBound) * Float(state >> 8) / 16_777_216
    }

    mutating func next(below count: Int) -> Int { min(count - 1, Int(next(0...Float(count)))) }
}
