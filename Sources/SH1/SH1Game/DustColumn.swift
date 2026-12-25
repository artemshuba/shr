import SH1Assets

/// A puff of dust over the broken floor, `s_800DF580` in twinfeeler.c.
///
/// It is a small picture whose density rises from the bottom line and thins out on the way. All lengths are native Q8,
/// times Q12 seconds.
package struct DustColumn: Equatable, Sendable {
    /// Where it goes on its own.
    enum Drift: Equatable, Sendable {
        /// Aside from the way that the larva looks, and into the floor.
        case right, left
        /// Along a velocity, a second.
        case free(SIMD3<Int>)
    }

    /// The cells of a line and the lines, from the top. The outer cells of a line are never drawn.
    package static let width = 12, height = 11
    /// How long an ordinary puff lasts, and until when it is young: the bottom line still feeds it, and it moves fast.
    private static let usualLife = 4096, youth = 3072
    static let full = 4096
    /// func_800D1478. The speeds aside and down while it is young and after that.
    private static let youngDrift = SIMD2(128, 0x59), oldDrift = SIMD2(76, 0x80)
    /// func_800D19F0. A slow puff gets denser up to a limit until this much of its life is left, and thinner then.
    private static let peakLife = 2457, peak = 2662, rise = 1392, fall = 1024
    /// How often the bottom line tries for a full cell, which cells it can fill, and the bits of a draw that allow it.
    private static let feeds = 3, feedCells = 3, feedStart = 4, feedMask = 0x70

    private var life = 0
    /// Q12. The original never resets it for a single puff, which so has the strength of the last one in its slot.
    package private(set) var strength = 0
    private var drift = Drift.right
    /// Whether the strength changes. Such a puff first waits.
    private var isSlow = false, isWaiting = false
    private var delay = 0
    private var position = SIMD3<Int>.zero
    /// The density by line, with one cell more in front. The original reads across the ends of the lines.
    private var cells = [UInt8](repeating: 0, count: Self.width * Self.height + 1)
    /// Whether the last update draws it.
    package private(set) var isVisible = false
    /// Changes with every update of the picture, for the flicker of its colors.
    package private(set) var seed: Int

    var isFree: Bool { life <= 0 }
    /// The middle of the bottom line, metres in world space.
    package var point: SIMD3<Float> { (position &<< 4).rendered }

    /// - Parameter slot: Keeps the flicker of two puffs apart.
    init(slot: Int) { seed = slot << 32 }

    /// The density of a cell, from the top left. 0 to 255
    package func density(line: Int, cell: Int) -> Int { Int(cells[line * Self.width + cell + 1]) }

    /// func_800D1900
    /// - Parameter place: Native Q12.
    mutating func start(at place: SIMD3<Int>, drift: Drift) {
        life = Self.usualLife
        self.drift = drift
        isSlow = false
        position = place &>> 4
        for index in cells.indices { cells[index] = 0 }
    }

    /// func_800D185C, over a leg that goes through the floor.
    mutating func startOverLeg(at place: SIMD3<Int>, drift: Drift) {
        start(at: place, drift: drift)
        strength = Self.full
    }

    /// The slow kind of func_800D1AFC.
    mutating func startSlow(at place: SIMD3<Int>, velocity: SIMD3<Int>, life: Int, delay: Int, strength: Int) {
        start(at: place, drift: .free(velocity))
        self.life = life
        self.delay = delay
        self.strength = strength
        isSlow = true
        isWaiting = true
    }

    /// One turn of the loop in func_800D1604.
    /// - Parameter yaw: Of the larva.
    mutating func advance(_ delta: Int, yaw: Int, random: inout CombatRandom) {
        isVisible = false
        guard !isFree else { return }

        if isSlow && isWaiting {
            isWaiting = delay >= 0
            delay -= delta
            return
        }

        if isSlow { fade(delta) }
        move(delta, yaw: yaw)
        feed(random: &random)
        spread()
        seed += 1
        isVisible = true
        life -= delta
    }

    private mutating func fade(_ delta: Int) {
        if life > Self.peakLife {
            strength = strength < Self.peak ? strength + (delta * Self.rise) >> 12 : Self.peak
        } else {
            strength = strength > 0 ? strength - (delta * Self.fall) >> 12 : 0
        }
    }

    private mutating func move(_ delta: Int, yaw: Int) {
        let velocity: SIMD3<Int>
        switch drift {
        case .free(let own): velocity = own
        case .right, .left:
            let speed = life > Self.youth ? Self.youngDrift : Self.oldDrift
            let way = GroanerMovement.offset(speed.x, along: yaw + (drift == .right ? 1024 : -1024))
            velocity = [way.x, speed.y, way.y]
        }
        position &+= (velocity &* delta) &>> 12
    }

    /// func_800D13B4
    private mutating func feed(random: inout CombatRandom) {
        let bottom = Self.width * (Self.height - 1) + 1
        for cell in 0..<Self.width { cells[bottom + cell] = 0 }
        guard life > Self.youth else { return }

        for _ in 0..<Self.feeds where random.rand16(.dust) & Self.feedMask != 0 {
            cells[bottom + (random.rand16(.dust) >> 2) % Self.feedCells + Self.feedStart] = .max
        }
    }

    /// func_800D0EC0. Every cell takes a quarter of itself, its two neighbours and the one below, in place.
    private mutating func spread() {
        for index in 1...Self.width * (Self.height - 1) {
            let sum = Int(cells[index + Self.width]) + Int(cells[index - 1]) + Int(cells[index]) + Int(cells[index + 1])
            cells[index] = UInt8(sum >> 2)
        }
    }
}
