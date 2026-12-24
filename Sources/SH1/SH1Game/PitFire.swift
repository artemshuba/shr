import simd

/// The particles of fire.c with the settings that MAP1_S05 gives them in Map_WorldObjectsInit.
///
/// Every flame starts on a random spot of the pit, circles around it while it rises and draws closer to the middle at
/// first. One in sixteen leaves a spark. Lengths are Q12 metres on the disc's axes, with Y down.
///
/// The game rounds every change down once in a picture, which slows the fire a little. Shorter steps keep that speed.
struct PitFire: Sendable {
    /// One entry of the particle buffer.
    private struct Particle {
        var isSpark = false
        /// The age that colors the flame and ends it, and the one that narrows it. Both run to 4096.
        var age = 0, growth = 0
        var x = 0, y = 0, z = 0
        /// How fast it circles and how far, Q8. At least one half.
        var speed = 0, reach = 0
        /// Its place on the circle, in 1/4096 of a turn, and how much of the next one it has already gone.
        var swirl = 0, swirlRest = 0
        /// The lowest bit turns it the other way, the rest selects the picture.
        var kind = 0
        /// How long it stays away after a new start, Q12 seconds.
        var delay = 0
    }

    static let count = 300
    /// `g_DeltaTime` of a PAL picture, Q12 seconds. A particle that starts anew stays away for one.
    static let picture = 163
    /// `field_1C`, the radius of the fire.
    private static let radius = 2560
    /// `field_14` and `field_12`: where a flame starts, and where it ends.
    private static let start = -2048, end = -11468
    /// `field_E`, metres per second.
    private static let rise = -4096
    /// `field_3`, by how much a flame at the rim is older.
    private static let rimAge = 64 << 4
    /// `field_8`, the radius of the circles, and `field_A`, their speed in 1/4096 of a turn a second.
    private static let circle = 512, turnRate = 1024
    /// `field_4`, the growth until which flames keep together. `field_5` gives the share of their way from the middle
    /// that this takes away at first.
    private static let gathering = 128 << 4, narrowing = 196 << 4, narrowest = (256 - 196) << 4
    /// Until this age a flame turns redder, and then fades.
    private static let fading = 0xe00
    private static let full = 4096
    /// A flame ages as it rises, so that it is gone at the top. This much in a picture.
    private static let aging = picture * rise / (end - start)
    /// D_800AE520, the angle whose sine falls evenly.
    private static let evenAngles = [
        0x3f6, 0x3e1, 0x3cd, 0x3b8, 0x3a4, 0x38f, 0x37b, 0x366, 0x351, 0x33b, 0x326, 0x310, 0x2fa, 0x2e4, 0x2cd, 0x2b6,
        0x29e, 0x286, 0x26e, 0x254, 0x23a, 0x21f, 0x203, 0x1e6, 0x1c7, 0x1a6, 0x183, 0x15d, 0x133, 0x102, 0xc5, 0x57,
        0, 0,
    ]

    private var particles: [Particle] = []
    /// How much of the next unit of age has gone.
    private var agingRest = 0
    private var random = CombatRandom()

    init() {
        // The game fills its buffer from the end.
        particles = (0..<Self.count).map { _ in spawn(isRenewed: false) }.reversed()
        for index in particles.indices {
            // They rise once before the first picture.
            particles[index].y += (Self.picture * Self.rise) >> 12
            renew(index)
        }
    }

    /// - Parameter center: The middle of the pit in the scene.
    func shown(around center: SIMD3<Float>) -> [FireParticle] {
        particles.compactMap { particle in
            guard particle.delay <= 0 else { return nil }

            return FireParticle(
                shape: particle.isSpark ? .spark : .flame(Self.picture(of: particle)),
                position: center + SIMD3<Float>(Self.place(of: particle)) / 4096 * [1, -1, -1],
                tint: Self.tint(of: particle))
        }
    }

    /// - Parameter raw: Elapsed Q12 seconds.
    mutating func update(raw: Int) {
        let aging = Self.share(of: Self.aging, raw: raw, rest: &agingRest)
        for index in particles.indices {
            advance(index, raw: raw, aging: aging)
            renew(index)
        }
    }

    private mutating func advance(_ index: Int, raw: Int, aging: Int) {
        particles[index].y += (raw * Self.rise) >> 12
        guard particles[index].delay <= 0 else {
            particles[index].delay -= raw
            return
        }

        let turn = Self.turn(of: particles[index])
        particles[index].swirl += Self.share(of: turn, raw: raw, rest: &particles[index].swirlRest)
        particles[index].age += aging
        particles[index].growth += aging
    }

    /// Ends a particle that would be too old in the next picture. One in sixteen flames flies on as a spark.
    private mutating func renew(_ index: Int) {
        let particle = particles[index]
        guard particle.delay <= 0, particle.age + Self.aging >= Self.full + (particle.isSpark ? 1 : 0) else { return }
        guard !particle.isSpark, draw(16) == 0 else {
            particles[index] = spawn(isRenewed: true)
            return
        }

        particles[index].isSpark = true
        particles[index].swirl += Self.turn(of: particle)
        particles[index].age = Self.full / 2 + draw(Self.full / 2)
        particles[index].delay = Self.picture
    }

    /// - Parameter isRenewed: Whether it starts at the ground. At first the flames are everywhere on their way.
    private mutating func spawn(isRenewed: Bool) -> Particle {
        var particle = Particle()
        let distance = draw(Self.radius), angle = draw(Self.full)
        particle.growth = draw(isRenewed ? 16 : Self.full)
        particle.age = min(Self.rimAge * distance / Self.radius + particle.growth, Self.full - 1)
        particle.speed = random.rand16(.fire) & 0xff | 0x80
        particle.reach = random.rand16(.fire) & 0xff | 0x80
        particle.swirl = draw(Self.full)
        particle.x = (distance * CombatAngles.sine(angle + 1024)) >> 12
        particle.z = (distance * CombatAngles.sine(angle)) >> 12
        particle.y = Self.start + (particle.growth * (Self.end - Self.start)) >> 12
        particle.kind = draw(2) + draw(3) * 2
        particle.delay = isRenewed ? Self.picture : 0
        return particle
    }

    private mutating func draw(_ count: Int) -> Int { random.rand16(.fire) % count }

    /// How far a particle circles in a picture.
    private static func turn(of particle: Particle) -> Int {
        let rate = ((particle.isSpark ? turnRate >> 2 : turnRate) * particle.speed) >> 8
        let turn = (picture * rate) >> 12
        return particle.kind & 1 == 0 ? -turn : turn
    }

    /// The part of a change per picture that falls into a step.
    private static func share(of change: Int, raw: Int, rest: inout Int) -> Int {
        rest += change * raw
        defer { rest %= picture }
        return rest / picture
    }

    private static func picture(of particle: Particle) -> Int { min(2, max(0, particle.kind - 1)) }

    private static func place(of particle: Particle) -> SIMD3<Int> {
        let angle = particle.swirl, reach = (circle * particle.reach) >> 8
        var x = particle.x + (CombatAngles.sine(angle) * reach) >> 12
        var z = particle.z + (CombatAngles.sine(angle + 1024) * reach) >> 12
        if !particle.isSpark, particle.growth < gathering {
            let entry = (1024 - (particle.growth << 6) / (gathering >> 4)) >> 5
            let share = (narrowing * CombatAngles.sine(evenAngles[entry])) >> 12 + narrowest
            x = (x * share) >> 12
            z = (z * share) >> 12
        }
        return [x, particle.y, z]
    }

    private static func tint(of particle: Particle) -> SIMD3<Int> {
        let age = particle.age
        if particle.isSpark { return [255, max(0, 192 - age >> 6), 128] }
        if age < fading { return [180 - age >> 7, 196 - age >> 5, max(0, 196 - age >> 4)] }
        return [max(0, 1048 - age >> 2), max(0, 980 - age >> 2), 0]
    }
}
