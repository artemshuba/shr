import SH1Game
import SH1Rendering
import SHCore
import simd

/// The blood of one hit. Every part is a function of the age alone, so the picture does not depend on the frame rate
/// and stands still while the game is paused.
struct BloodSpray {
    /// How much a hit throws.
    private struct Style {
        var drops, splashes, mists: Int
        /// Of the speed.
        var power: Float
        /// Of the splash and the mist.
        var size: Float
    }

    /// Something that flies.
    private struct Part {
        let start, velocity, color: SIMD3<Float>
        let life, size: Float
        let seed: Int
    }

    private static let gravity = SIMD3<Float>(0, -9.8, 0)
    /// Seconds in which the air stops a drop, and the finer blood of the splash and the mist.
    private static let dropDrag: Float = 0.7, splashDrag: Float = 0.09
    /// How much of the gravity the splash feels. The mist hangs in the air.
    private static let splashFall: Float = 0.55
    /// Seconds of flight that a drop covers, and how many times longer than wide it is at most.
    private static let trail: Float = 0.022, longest: Float = 9
    /// How much longer than wide the first moment draws a splash, and the seconds in which it gets round.
    private static let stretch: Float = 1.3, rounding: Float = 0.12
    /// The share of its size that a splash starts with, and the seconds in which it unfolds.
    private static let firstSize: Float = 0.3, unfolding: Float = 0.09
    /// The thinnest drop that the picture can show, as a share of the distance. A thinner one gets paler instead.
    private static let thinnest: Float = 0.0006
    /// How much of a bullet's blood leaves the body behind it. The rest splashes back.
    private static let exitShare: Float = 0.5
    /// Metres. The parts of a body that a bullet passes through are no thicker.
    private static let thickest: Float = 0.45
    /// How bright the haze is relative to the drops, since much light passes through it.
    private static let mistOpacity: Float = 0.3

    let time: Double
    let life: Float
    private let drops, splashes, mists: [Part]

    /// - Parameter isPart: Whether others share the work of the hit, like the pellets of a shell or the teeth of a saw.
    init(_ wound: Wounds.Wound, isPart: Bool = false) {
        time = wound.time
        var random = ParticleRandom(seed: wound.serial)
        let style = Self.style(of: wound, isPart: isPart), color = BloodColor(wound.blood)
        let outward = Self.unit(wound.point - wound.body) ?? [0, 1, 0]
        let way = wound.bullet?.way ?? Self.unit(outward + [0, 0.35, 0]) ?? [0, 1, 0]
        let depth = wound.bullet == nil ? 0 : min(Self.thickest, max(0, 2 * simd_dot(wound.body - wound.point, way)))
        let exit = wound.point + way * depth

        func parts(
            _ count: Int, speed: ClosedRange<Float>, spread: Float, lift: Float, life: ClosedRange<Float>,
            size: ClosedRange<Float>, accentShare: Float = 0
        ) -> [Part] {
            (0..<count).map { index in
                // Shared out by number, so that even a small hit bleeds to both sides.
                let isExit = wound.bullet == nil || (Float(index) + 0.5) / Float(count) < Self.exitShare
                let side = SIMD3(random.next(-1...1), random.next(-1...1), random.next(-1...1)) * spread
                let aim = Self.unit((isExit ? way : -way) + side + [0, lift, 0]) ?? way
                let pace = random.next(speed) * style.power * (isExit ? 1 : 0.6)
                return Part(
                    start: isExit ? exit : wound.point, velocity: aim * pace,
                    color: random.next(0...1) < accentShare ? color.accent : color.main,
                    life: random.next(life), size: random.next(size), seed: random.next(below: BloodShader.Look.seeds))
            }
        }

        let grown = style.size
        drops = parts(
            style.drops, speed: 0.8...4.4, spread: 0.75, lift: 0.4, life: 0.55...1.1, size: 0.004...0.014,
            accentShare: color.accentShare)
        splashes = parts(
            style.splashes, speed: 1.5...4.5, spread: 0.6, lift: 0.3, life: 0.26...0.48,
            size: 0.16 * grown...0.3 * grown)
        mists = parts(
            style.mists, speed: 1...3.5, spread: 0.5, lift: 0.1, life: 0.35...0.7, size: 0.16 * grown...0.3 * grown)
        life = (drops + splashes + mists).map(\.life).max() ?? 0
    }

    /// What is in the air at `clock`.
    /// - Parameters:
    ///   - origin: The point of the disc's coordinates that is drawn at zero.
    ///   - light: Tells the light at a point of the renderer's space.
    func append(
        to quads: inout [ParticleQuad], clock: Double, view: CameraView, origin: SIMD3<Float>,
        light: (SIMD3<Float>) -> SIMD3<Float>
    ) {
        let age = Float(clock - time)
        for part in mists where age < part.life {
            quads.append(
                Self.cloud(
                    part, age: age, fall: 0, opacity: Self.mistOpacity, look: BloodShader.Look.mist, view: view,
                    origin: origin, light: light))
        }
        for part in splashes where age < part.life {
            quads.append(
                Self.cloud(
                    part, age: age, fall: Self.splashFall, opacity: 1, look: BloodShader.Look.splash, view: view,
                    origin: origin, light: light))
        }
        for part in drops where age < part.life {
            let slowed = exp(-age / Self.dropDrag)
            let head =
                part.start - origin + part.velocity * (Self.dropDrag * (1 - slowed)) + Self.gravity * (age * age / 2)
            let velocity = part.velocity * slowed + Self.gravity * age
            // A drop dries up at its end, if it has not met the ground before.
            let size = part.size * min(1, 4 * (1 - age / part.life))
            let shown = max(size, simd_distance(head, view.eye) * Self.thinnest)
            let speed = max(simd_length(velocity), 0.01)
            let length = min(max(speed * Self.trail, 2 * shown), 2 * shown * Self.longest)
            let way = velocity / speed * length
            quads.append(
                ParticleQuad(
                    from: head - way, along: way, halfWidth: shown, view: view, color: part.color * light(head),
                    strength: size / shown, look: BloodShader.Look.drop + Float(part.seed)))
        }
    }

    private static func cloud(
        _ part: Part, age: Float, fall: Float, opacity: Float, look: Float, view: CameraView, origin: SIMD3<Float>,
        light: (SIMD3<Float>) -> SIMD3<Float>
    ) -> ParticleQuad {
        let middle =
            part.start - origin + part.velocity * (splashDrag * (1 - exp(-age / splashDrag)))
            + gravity * (fall * age * age / 2)
        let radius = part.size * (firstSize + (1 - firstSize) * (1 - exp(-age / unfolding)))
        let length = (unit(part.velocity) ?? .zero) * radius * (1 + stretch * exp(-age / rounding))
        // The fraction must stay below 1, where the next seed begins.
        let decay = min(age / part.life, 0.99)
        return ParticleQuad(
            facing: view, at: middle, radius: radius, length: length, opacity: opacity,
            look: look + Float(part.seed) + decay
        ) { part.color * light($0) }
    }

    private static func style(of wound: Wounds.Wound, isPart: Bool) -> Style {
        let size = min(5, max(1, wound.size))
        var style = Style(
            drops: 5 + 6 * size, splashes: 1 + size / 2, mists: 1 + size / 2, power: 0.75 + 0.1 * Float(size),
            size: 0.75 + 0.12 * Float(size))
        if isPart || wound.bullet?.weapon == .shotgun {
            style.drops = 7
            style.splashes = 1
            style.mists = 1
        } else if wound.bullet?.weapon == .rifle {
            style.drops += 12
            style.splashes += 1
            style.power *= 1.45
            style.size *= 1.25
        }
        return style
    }

    private static func unit(_ vector: SIMD3<Float>) -> SIMD3<Float>? {
        simd_length(vector) > 1e-4 ? simd_normalize(vector) : nil
    }
}
