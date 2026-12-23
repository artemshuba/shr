import AtomicBase
import Foundation
import SH1Assets
import SH1Game
import simd

/// The dust, chips and sparks of one bullet. Every particle is a function of the age alone, so the picture does not
/// depend on the frame rate and stands still while the game is paused.
struct ImpactBurst {
    /// Faces the camera.
    struct View {
        let eye, right, up: SIMD3<Float>
    }

    private struct Style {
        var dust, chips, sparks: Int
        /// Of dust and chips.
        var size: Float
    }

    private struct Particle {
        let velocity: SIMD3<Float>
        let life, size: Float
    }

    private typealias V = SIMD3<Float>

    private static let gravity = V(0, -9.8, 0)
    private static let sparkColor = V(1, 0.9, 0.62)
    /// Seconds in which dust loses most of its speed.
    private static let drag: Float = 0.2
    /// Seconds of flight that a spark's streak covers.
    private static let sparkTrail: Float = 0.018
    /// Seconds. The longest life of any particle below.
    static let duration = 1.1

    let time: Double
    private let point, dustColor, chipColor: SIMD3<Float>
    private let dust, chips, sparks: [Particle]

    init(_ hit: StreetRay.Hit, shot: StrayShots.Shot) {
        time = shot.time
        point = hit.point
        // Fresh material is paler than the weathered face it comes from.
        let palest = V(repeating: 0.8)
        let fresh: V = hit.surface == .wood ? [0.14, 0.12, 0.08] : [0.1, 0.1, 0.1]
        dustColor = simd_min(hit.color + V(repeating: 0.34), palest)
        chipColor = simd_min(hit.color * 1.2 + fresh, palest)

        var random = Generator(seed: shot.serial)
        let normal = hit.normal
        // Glancing shots throw their debris onward.
        let along = simd_normalize(shot.delta), glance = (along - normal * simd_dot(along, normal)) * 0.5
        func spray(_ count: Int, speed: ClosedRange<Float>, spread: Float, life: ClosedRange<Float>, size: Float)
            -> [Particle]
        {
            (0..<count).map { _ in
                let side = V(random.next(-1...1), random.next(-1...1), random.next(-1...1)) * spread
                return Particle(
                    velocity: simd_normalize(normal + glance + side) * random.next(speed), life: random.next(life),
                    size: size * random.next(0.6...1.3))
            }
        }

        let style = Self.style(hit.surface, weapon: shot.weapon)
        dust = spray(style.dust, speed: 0.3...2.4, spread: 0.9, life: 0.5...1.1, size: 0.24 * style.size)
        chips = spray(style.chips, speed: 1.2...3.6, spread: 0.8, life: 0.35...0.7, size: 0.014 * style.size)
        sparks = spray(style.sparks, speed: 3...7.5, spread: 0.9, life: 0.1...0.28, size: 0.004)
    }

    /// Adds the particles alive at `clock`, in the coordinates of a scene around `origin`.
    func append(to vertices: inout [Vertex], clock: Double, view: View, origin: SIMD3<Float>) {
        let age = Float(clock - time), start = point - origin
        for particle in dust where age < particle.life {
            // Air soon stops the dust, then it hangs and thins out.
            let progress = age / particle.life
            let radius = particle.size * (0.3 + 0.7 * sqrt(progress))
            var center = start + particle.velocity * (Self.drag * (1 - exp(-age / Self.drag))) + V(0, 0.12, 0) * age
            // In front of the surface, which would otherwise cut the puff along a straight line.
            let toEye = view.eye - center
            center += toEye * min(0.5, radius / max(0.01, simd_length(toEye)))
            Self.quad(
                center, view.right * radius, view.up * radius, color: dustColor,
                alpha: 0.45 * (1 - progress) * (1 - progress), look: .dust, to: &vertices)
        }

        for particle in chips where age < particle.life {
            let center = start + particle.velocity * age + Self.gravity * (age * age / 2)
            // Tumbling shows as a changing width.
            let turn = 0.35 + 0.65 * abs(sin(age * 26 + particle.life * 40))
            Self.quad(
                center, view.right * (particle.size * turn), view.up * particle.size, color: chipColor,
                alpha: 1, look: .chip, to: &vertices)
        }

        for particle in sparks where age < particle.life {
            let head = start + particle.velocity * age + Self.gravity * (age * age / 2)
            let trail = (particle.velocity + Self.gravity * age) * min(age, Self.sparkTrail)
            let across = simd_cross(trail, view.eye - head)
            guard simd_length(across) > 1e-6 else { continue }

            Self.quad(
                head - trail / 2, simd_normalize(across) * particle.size, trail / 2, color: Self.sparkColor,
                alpha: 1 - age / particle.life, look: .spark, to: &vertices)
        }
    }

    private static func style(_ surface: MapSurface, weapon: Weapon) -> Style {
        var style =
            switch surface {
            case .masonry: Style(dust: 9, chips: 10, sparks: 0, size: 1)
            case .metal: Style(dust: 2, chips: 0, sparks: 14, size: 0.6)
            case .wood: Style(dust: 3, chips: 12, sparks: 0, size: 0.85)
            }
        if weapon == .shotgun {
            // Twelve pellets share the work of one bullet.
            style.dust = 2
            style.chips = min(style.chips, 3)
            style.sparks = min(style.sparks, 4)
        } else if weapon == .rifle {
            style.size *= 1.4
        }
        return style
    }

    private static func quad(
        _ center: V, _ x: V, _ y: V, color: V, alpha: Float, look: ImpactShader.Look, to vertices: inout [Vertex]
    ) {
        for (u, v) in [(0, 0), (1, 0), (0, 1), (0, 1), (1, 0), (1, 1)] as [(Float, Float)] {
            let p = center + x * (u * 2 - 1) + y * (v * 2 - 1)
            vertices.append(
                Vertex(
                    position: Vector3(p.x, p.y, p.z), color: Vector3(color.x, color.y, color.z),
                    uv: Vector2(u, v), uv1: Vector2(alpha, look.rawValue)))
        }
    }

    /// Separate from the game's generator, whose order of draws the combat depends on.
    private struct Generator {
        private var state: UInt32

        init(seed: Int) { state = UInt32(truncatingIfNeeded: seed) &* 2_654_435_761 &+ 1514 }

        mutating func next(_ range: ClosedRange<Float>) -> Float {
            state = state &* 1_664_525 &+ 1_013_904_223
            return range.lowerBound + (range.upperBound - range.lowerBound) * Float(state >> 8) / 16_777_216
        }
    }
}
