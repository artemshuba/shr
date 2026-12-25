import SH1Assets

/// The embers that burst out of the ground at the end of MAP7_S03, `s_func_800D71B0`. They leave their light on a coarse
/// grid over the screen, where it spreads and fades. It runs on the frames of the original.
struct Embers: Sendable {
    typealias Vector = SIMD3<Int>

    /// The first corner of the grid is so far from the middle of the screen, pixels. func_800D77E4 draws the grid one
    /// cell to the right and down.
    static let corner = SIMD2(-156, -92)
    /// What the first loudness of a burst is, Q8.
    static let fullVolume = 255

    private struct Particle: Sendable {
        /// From the place, native Q12.
        var position: Vector
        /// Q12 metres a second.
        let velocity: Vector
        /// Q12
        var light = 4095
        /// Q12 seconds
        var life = 4096
        /// It appears on the second frame.
        var isNew = true
    }

    private static let count = 200, burstCount = 30
    /// How much of its way from the middle an ember flies in a second, and its own speed, Q12 metres a second.
    private static let blast = 4, speed = 2457

    /// Native Q8. The embers fly around it.
    private(set) var place: Vector
    private(set) var grid = LightGrid(rows: 25, edge: [164, 100])
    /// Q8
    var volume = Self.fullVolume
    private var particles = [Particle?](repeating: nil, count: Self.count)

    /// How many there are, for tests.
    var livingCount: Int { particles.lazy.compactMap { $0 }.count }

    /// func_800D7E50
    ///
    /// - Parameter place: Native Q12.
    init(around place: Vector) { self.place = place &>> 4 }

    /// func_800D7D74
    ///
    /// - Returns: Where the burst makes a sound, native Q12. Nil if there are too many sounds already.
    mutating func burst(_ assets: EmberAssets, voices: inout FireVoices, random: inout CombatRandom) -> Vector? {
        let x = random.rand16(.fire) - 0x3fff, y = random.rand16(.fire) >> 2 + 0x4801
        let middle = Vector(x, y, random.rand16(.fire) * 2 - 0x7fff)
        let isHeard = voices.take(&random)

        // func_800D71B0
        for index in particles.indices.filter({ particles[$0] == nil }).prefix(Self.burstCount) {
            let start = (Self.way(&random) &* assets.reach) &>> 12
            let way = Self.way(&random)
            // The original draws two more numbers and does not use them.
            _ = random.rand16(.fire)
            _ = random.rand16(.fire)
            particles[index] = Particle(
                position: middle &+ start, velocity: start &* Self.blast &+ (way &* Self.speed) &>> 12)
        }
        return isHeard ? middle &+ place &<< 4 : nil
    }

    /// func_800D7D08
    ///
    /// - Parameter project: RotTransPers. Where a point is on the screen, in pixels from its middle. Native Q8
    mutating func advance(_ delta: Int, project: (Vector) -> SIMD2<Int>) {
        // func_800D75D0
        for index in particles.indices {
            guard var ember = particles[index] else { continue }

            if ember.isNew {
                ember.isNew = false
            } else {
                grid.stamp(min(ember.light >> 4, 255), at: project(place &+ ember.position &>> 4))
                ember.position &+= (ember.velocity &* delta) &>> 12
                ember.light = max(0, ember.light - delta)
                ember.life -= delta
            }
            particles[index] = ember.life < 0 ? nil : ember
        }
        grid.spread()
    }

    /// A way in any direction, Q12.
    private static func way(_ random: inout CombatRandom) -> Vector {
        let pitch = random.rand16(.fire), yaw = random.rand16(.fire)
        let across = CombatAngles.sine(pitch + 1024)
        return [
            (across * CombatAngles.sine(yaw)) >> 12, CombatAngles.sine(pitch),
            (across * CombatAngles.sine(yaw + 1024)) >> 12,
        ]
    }
}
