import SH1Assets
import simd

/// smoke.c with the settings that `func_800E7944` gives it in MAP6_S04. It rises from Cybil while the parasite leaves
/// her, and then from the parasite.
///
/// It runs once in a frame of the original, whose rounding decides how fast it spreads. The pictures in between share
/// the way of a puff. Lengths are Q12 metres on the disc's axes, with Y down.
package struct ParasiteFumes: Sendable {
    /// One puff as the picture shows it.
    package struct Puff: Sendable, Equatable {
        package let point: SIMD3<Float>
        /// Half of its side, in metres.
        package let radius: Float
        /// The row of BLD.TIM, of three.
        package let picture: Int
        /// The color of its corners, of 128.
        package let intensity: Int
        /// How much farther than it is the ordering table takes it, in metres.
        package let recess: Float
    }

    /// Where the smoke rises from: a point of the joint that all the others of the upper half hang on, in Q8.
    enum Source: Sendable {
        case cybil, parasite

        /// The joint has the same number in both models.
        static let joint = 1

        var point: SIMD3<Int> {
            switch self {
            case .cybil: [0, -41, -21]
            case .parasite: [0, -14, 20]
            }
        }
        /// field_A: how far from the source a puff starts at most, along each axis.
        fileprivate var spread: Int { self == .cybil ? 614 : 286 }
        /// field_1, half of a puff's side in Q8 metres.
        fileprivate var size: Int { self == .cybil ? 28 : 16 }
        /// field_12 in Q8 metres. The body of Cybil hides what is close behind its surface.
        fileprivate var recess: Int { self == .cybil ? 128 : 0 }
    }

    /// field_A of a particle.
    enum Phase: Sendable {
        case empty
        /// 13, it has not risen yet.
        case waits
        /// 14
        case rises
    }

    struct Particle: Sendable {
        var phase = Phase.empty
        /// From the source.
        var x = 0, z = 0
        /// On the map.
        var y = 0
        var age = 0
        var picture = 0
        /// Whether the last frame has drawn it.
        var isShown = false
        var intensity = 0, radius: Float = 0
        /// Where the last frame but one has drawn it, on the map. Nil for a puff that has just begun.
        var last: SIMD3<Int>?
    }

    /// The puffs come up one after another. field_4
    static let count = 28
    /// field_C, how fast they rise, and how far they get before they are gone: field_6 from field_8.
    private static let speed = -409, rise = -819
    /// field_1C, how long the smoke stays as thick as it is, and field_E, by how much it thins out after that.
    private static let thickTime = 8 * 4096, thinning = 81
    /// The last value of field_10, a quarter of a turn.
    private static let thinnest = 0x400
    private static let full = 4096
    /// How old a puff is when it has its whole size.
    private static let growth = 0x200

    private(set) var isOn = false
    private(set) var source = Source.cybil
    /// What the smoke rises from as soon as the next frame has followed ``source`` for the last time.
    private var nextSource: Source?
    private(set) var particles = [Particle]()
    /// field_14, field_8 and field_18.
    private(set) var origin = SIMD3<Int>.zero
    private var thickTime = Self.thickTime, thinness = 0
    /// Q12 seconds since the last frame of the original, and how long it has taken.
    private var elapsed = 0, span = 0

    // MARK: - The scene

    /// `func_800E7944(0)` and `sharedFunc_800CB7F4_1_s01`
    mutating func start(at point: SIMD3<Int>) {
        isOn = true
        source = .cybil
        nextSource = nil
        origin = point
        thickTime = Self.thickTime
        thinness = 0
        particles = (0..<Self.count).map { index in
            Particle(phase: .waits, age: Self.wait * (Self.count - index) / Self.count)
        }
    }

    /// `func_800E7944(1)`. The puffs of Cybil stay in the air, but follow the parasite from the next frame on.
    mutating func move(to source: Source) { nextSource = source }

    /// `func_800E7944(3)`
    mutating func stop() {
        isOn = false
        particles = []
    }

    /// How old a puff is when it begins to rise.
    private static let wait = (rise << 12) / speed

    // MARK: - Frames

    /// `func_800E7944(2)`, and later in the same frame env_effects.c.
    ///
    /// - Parameter point: Where the source is. Nil while the scene leaves the smoke to itself.
    mutating func update(_ step: CombatStep, at point: SIMD3<Int>?, random: inout CombatRandom) {
        guard isOn else { return }

        elapsed += step.delta
        guard step.control > 0 else { return }

        elapsed = 0
        span = step.control
        point.map { follow($0) }
        if let next = nextSource {
            // The parasite has only just been spawned, and Parasite_Update has not placed its joints yet. They are
            // still empty, so for this frame the smoke is at the origin of the map, where nobody sees it.
            source = next
            nextSource = nil
            follow(.zero)
        }
        if thickTime > 0 {
            thickTime = max(0, thickTime - step.control)
        } else {
            thinness = min(thinness + (step.control * Self.thinning) >> 12, Self.thinnest)
        }
        for index in particles.indices {
            particles[index].last = particles[index].isShown ? place(of: particles[index]) : nil
            particles[index].isShown = false
            switch particles[index].phase {
            case .empty: break
            case .waits: wait(index, delta: step.control, random: &random)
            case .rises: rise(index, delta: step.control, random: &random)
            }
        }
    }

    /// A puff goes with the source, but only half as far up or down.
    private mutating func follow(_ point: SIMD3<Int>) {
        let drop = (origin.y - point.y) >> 1
        for index in particles.indices where particles[index].phase == .rises { particles[index].y -= drop }
        origin = point
    }

    /// `sharedFunc_800CBA38_1_s01`
    private mutating func wait(_ index: Int, delta: Int, random: inout CombatRandom) {
        particles[index].age += (delta * (random.rand16(.fume) % 1638 + 3276)) >> 12
        if particles[index].age > Self.wait { spawn(index, random: &random) }
    }

    /// `sharedFunc_800CB8A0_1_s01`
    private mutating func spawn(_ index: Int, random: inout CombatRandom) {
        let spread = source.spread
        let x = random.rand16(.fume) % (spread * 2) - spread
        let z = random.rand16(.fume) % (spread * 2) - spread
        particles[index] = Particle(
            phase: .rises, x: x, z: z, y: origin.y, picture: random.rand16(.fume) % 3)
    }

    /// `sharedFunc_800CBB30_1_s01`
    private mutating func rise(_ index: Int, delta: Int, random: inout CombatRandom) {
        var puff = particles[index]
        let brightness = max(0, 64 - puff.age >> 6)
        puff.intensity = (brightness * (Self.thinnest - min(thinness * 2, Self.thinnest)) * 4) >> 12
        puff.y += (delta * Self.speed) >> 12

        // It spreads more the farther it is from the middle, and gets older by that.
        let x = puff.x >> 6, z = puff.z >> 6
        let reach = (CombatRoot.whole(x * x + z * z) << 10 * source.spread) >> 12
        let value = random.rand16(.fume)
        // The original divides by zero in the very middle, which leaves the number as it is.
        let push = (reach == 0 ? value : value % reach) - reach >> 2
        let way = ((delta * push) >> 12) >> 1, angle = CombatAngles.angle(puff.x, puff.z)
        puff.x += (way * CombatAngles.sine(angle + 1024)) >> 12
        puff.z += (way * CombatAngles.sine(angle)) >> 12
        puff.age += max(way, 0)

        let share = CombatAngles.sine(thinness + 1024)
        let height = (share * (origin.y + Self.rise)) >> 12 - origin.y
        puff.age += height == 0 ? 0 : max(((delta * Self.speed) >> 12) << 12 / height, 0)
        particles[index] = puff
        guard puff.age <= Self.full, thinness < Self.thinnest else {
            if thickTime == 0, share < random.rand16(.fume) & 4095 {
                particles[index] = Particle()
            } else {
                spawn(index, random: &random)
            }
            return
        }

        let growth = puff.age < Self.growth ? puff.age * 4 + Self.full / 2 : Self.full
        particles[index].radius = Float(source.size * growth) / Float(Self.full) / 256
        particles[index].isShown = true
    }

    // MARK: - The picture

    /// A puff that has just begun stands still until the next frame.
    var puffs: [Puff] {
        guard isOn else { return [] }

        let share = span == 0 ? 1 : min(1, Float(elapsed) / Float(span))
        return particles.compactMap { particle in
            guard particle.isShown, particle.intensity > 0 else { return nil }

            let now = place(of: particle).rendered
            return Puff(
                point: particle.last.map { simd_mix($0.rendered, now, SIMD3(repeating: share)) } ?? now,
                radius: particle.radius, picture: particle.picture, intensity: particle.intensity,
                recess: Float(source.recess) / 256)
        }
    }

    private func place(of particle: Particle) -> SIMD3<Int> {
        [particle.x + origin.x, particle.y, particle.z + origin.z]
    }
}
