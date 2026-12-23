import simd

/// The flame at Harry's right hand as func_8003E740 draws it. It jumps to a new shape in every picture.
package struct LighterFlame: Equatable, Sendable {
    /// Half of the sprite's side, in 1/256 m.
    private static let halfSide = 51
    /// The sprite's place in the space of the hand, in 1/256 m along the disc's axes.
    private static let place = SIMD3(1, -7, 33)
    /// ``offset`` without its jumps.
    package static let rest = SIMD3<Float>(place)
    /// The sprite's lowest color, and how it rises in each picture. Past the limit it starts over.
    private static let base = 48
    private static let rise = 8
    private static let limit = 32
    /// One picture in seven loses some light, out of 4096.
    private static let dimmed = 3482
    private static let framesPerSecond = 30

    /// In 1/256 m along the disc's axes of the hand.
    package private(set) var offset = SIMD3<Float>(place)
    /// Metres to the right and up from ``offset``: the top left corner, the top right, then the bottom ones.
    package private(set) var corners = [SIMD2<Float>](repeating: .zero, count: 4)
    /// The strength of the sprite, where 1 keeps its color.
    package private(set) var shade = Float(base) / 128

    private var level = 0
    private var remainder = 0

    init() {
        setCorners([0, 0, 0, 0])
    }

    mutating func update(raw: Int, random: inout CombatRandom) {
        remainder += raw * Self.framesPerSecond
        while remainder >= 4096 {
            remainder -= 4096
            jump(&random)
        }
    }

    private mutating func jump(_ random: inout CombatRandom) {
        let draws = (0..<7).map { _ in random.rand16() }
        func shift(_ draw: Int) -> Int { (((draw & 4095) - 2048) * 5) >> 12 }
        offset = SIMD3<Float>(Self.place &+ SIMD3(shift(draws[0]), 0, shift(draws[1])))

        level += Self.rise
        if draws[2] & 4095 >= Self.dimmed { level -= 16 + (draws[2] & 15) }
        if !(0...Self.limit).contains(level) { level = 0 }
        shade = Float(Self.base + level) / 128
        setCorners(draws[3...].map { ($0 & 15) - 8 })
    }

    private mutating func setCorners(_ jitter: [Int]) {
        let side = Self.halfSide
        // The PS1 counts rows downwards.
        let points = [
            SIMD2(jitter[0] - side, jitter[2] - side), SIMD2(jitter[1] + side, jitter[3] - side),
            SIMD2(-jitter[1] - side, side - jitter[3]), SIMD2(side - jitter[0], side - jitter[2]),
        ]
        corners = points.map { SIMD2(Float($0.x), -Float($0.y)) / 256 }
    }
}
