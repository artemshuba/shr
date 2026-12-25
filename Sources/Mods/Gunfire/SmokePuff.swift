import Foundation
import SH1Assets
import SH1Game
import SH1Rendering
import simd

/// One small cloud. Its way out of the barrel, and along a wall that it meets, depends on the age alone. Only the wind
/// adds up from frame to frame.
struct SmokePuff {
    /// How a weapon smokes.
    private struct Style {
        let count: Int
        /// How far the blast throws the puffs, in metres, and how far they leave its line per metre.
        let reach: ClosedRange<Float>, spread: Float
        /// The radius of a puff once it has unfolded, in metres.
        let size: ClosedRange<Float>
        /// In seconds.
        let life: ClosedRange<Float>
        let opacity: Float
    }

    /// Seconds in which the air stops the blast, and in which a puff unfolds.
    private static let drag: Float = 0.09, unfolding: Float = 0.35
    /// The share of the radius at the muzzle, and the metres that it grows each second in the end.
    private static let firstSize: Float = 0.22, growth: Float = 0.07
    /// How much longer than wide the blast draws a puff at first, and the seconds in which it gets round.
    private static let stretch: Float = 1.6, rounding: Float = 0.22
    /// Seconds until a puff is thick.
    private static let onset: Float = 0.035
    /// Warm gas rises, in metres a second.
    private static let rise: ClosedRange<Float> = 0.05...0.2
    /// Seconds in which the wind takes a puff along.
    private static let inertia: Float = 0.6
    /// How far the middle stays from a wall, relative to the size. The shader softens the edge that reaches the wall.
    private static let clearance: Float = 0.4
    /// How much of the rest of its way a puff goes along the wall that stops it.
    private static let spill: Float = 0.4
    /// Metres between two looks at the walls ahead while the wind carries it.
    private static let lookout: Float = 0.25
    /// How much the wall throws a puff back into the room, relative to its way along the wall.
    private static let rebound: Float = 0.8
    /// Metres from the longest muzzle back to Harry. Close to a wall, the muzzle itself can be in it.
    private static let arm: Float = 1
    /// How far from that wall the smoke starts instead, in metres.
    private static let muzzleGap: Float = 0.12

    let time: Double
    let life: Float
    /// Which cut of the noise it shows, from 0.
    let seed: Int
    private let start, warmth: SIMD3<Float>
    /// The way of the blast as a unit vector, and how far it goes in free air.
    private let way: SIMD3<Float>, reach: Float
    /// How far the puff gets before a wall, and its way along that wall.
    private let stop: Float, slide: SIMD3<Float>
    /// How far it gets there before the next wall or the floor.
    private let slideReach: Float
    private let size, opacity: Float
    private var drift = SIMD3<Float>.zero, velocity = SIMD3<Float>.zero
    /// The wall that the wind drives it to, and where it last looked for one.
    private var wall: SmokeWall?, lookedFrom: SIMD3<Float>?

    /// The puffs of a shot or of a motor's stroke.
    /// - Parameter street: The surfaces that stop them.
    static func puffs(of discharge: Discharges.Discharge, in street: StreetRay) -> [SmokePuff] {
        var random = ParticleRandom(seed: discharge.serial)
        let style = style(of: discharge)
        let way: SIMD3<Float> = if case .shot(let way) = discharge.kind { way } else { [0, 1, 0] }
        var start = discharge.point
        if discharge.kind != .exhaust {
            let shoulder = start - way * arm
            if let wall = SmokeWall(ahead: way, from: shoulder, reach: arm, clearance: muzzleGap, in: street) {
                start = wall.point
            }
        }
        return (0..<style.count).map { index in
            // Spread evenly along the blast, so that no shot leaves a gap.
            let share = (Float(index) + random.next(0...1)) / Float(style.count)
            let reach = style.reach.lowerBound + (style.reach.upperBound - style.reach.lowerBound) * share
            return SmokePuff(
                at: start, time: discharge.time, blast: way * reach, share: share, style: style, street: street,
                random: &random)
        }
    }

    private init(
        at start: SIMD3<Float>, time: Double, blast: SIMD3<Float>, share: Float, style: Style, street: StreetRay,
        random: inout ParticleRandom
    ) {
        self.time = time
        self.start = start
        let side = SIMD3(random.next(-1...1), random.next(-1...1), random.next(-1...1))
        let blast = blast + side * style.spread * simd_length(blast)
        reach = simd_length(blast)
        way = simd_normalize(blast)
        warmth = [random.next(-0.06...0.06), random.next(Self.rise), random.next(-0.06...0.06)]
        life = random.next(style.life)
        // The front of the blast spreads the most.
        size = random.next(style.size) * (0.7 + 0.5 * share)
        opacity = style.opacity * random.next(0.7...1)
        seed = random.next(below: GunfireShader.Look.seeds)

        let clearance = size * Self.clearance
        guard let wall = SmokeWall(ahead: way, from: start, reach: reach, clearance: clearance, in: street) else {
            stop = .infinity
            slide = .zero
            slideReach = 0
            return
        }

        stop = simd_dot(wall.point - start, way)
        // Mostly along the wall to a side of its own, and a little back into the room.
        let along = way - wall.normal * simd_dot(way, wall.normal), across = simd_cross(wall.normal, side)
        let slide = simd_normalize(along + across + wall.normal * Self.rebound)
        self.slide = slide
        let rest = (reach - stop) * Self.spill
        let next = SmokeWall(ahead: slide, from: wall.point, reach: rest, clearance: clearance, in: street)
        slideReach = next.map { simd_dot($0.point - wall.point, slide) } ?? rest
    }

    /// Moves it with the air, along the walls in its way.
    /// - Parameters:
    ///   - wind: In metres a second.
    ///   - age: In this frame.
    ///   - seconds: Since the last frame.
    mutating func blow(_ wind: SIMD2<Float>, age: Float, seconds: Float, in street: StreetRay) {
        velocity += (SIMD3(wind.x, 0, wind.y) - velocity) * (1 - exp(-seconds / Self.inertia))
        let place = position(age: age)
        if lookedFrom.map({ simd_distance($0, place) > Self.lookout }) ?? true, simd_length(velocity) > 0 {
            lookedFrom = place
            wall = SmokeWall(
                ahead: simd_normalize(velocity), from: place, reach: 2 * Self.lookout,
                clearance: size * Self.clearance, in: street)
        }

        drift += velocity * seconds
        guard let wall else { return }

        let depth = min(0, simd_dot(position(age: age) - wall.point, wall.normal))
        drift -= wall.normal * depth
        velocity -= wall.normal * min(0, simd_dot(velocity, wall.normal))
    }

    /// The middle in the coordinates of the disc.
    func position(age: Float) -> SIMD3<Float> {
        let travel = reach * (1 - exp(-age / Self.drag))
        let beyond = min(max(0, travel - stop) * Self.spill, slideReach)
        return start + way * min(travel, stop) + slide * beyond + warmth * age + drift
    }

    /// From the middle to the end of the puff along the blast, longer than ``radius(age:)`` while it is young.
    func length(age: Float) -> SIMD3<Float> {
        way * radius(age: age) * (1 + (stop < reach ? 0 : Self.stretch * exp(-age / Self.rounding)))
    }

    func radius(age: Float) -> Float {
        size * (Self.firstSize + (1 - Self.firstSize) * (1 - exp(-age / Self.unfolding))) + Self.growth * age
    }

    /// From 0 to 1.
    func opacity(age: Float) -> Float {
        let left = max(0, 1 - age / life)
        return opacity * min(1, age / Self.onset) * left * left.squareRoot()
    }

    private static func style(of discharge: Discharges.Discharge) -> Style {
        guard discharge.kind != .exhaust else {
            return Style(count: 2, reach: 0.02...0.12, spread: 0.6, size: 0.12...0.22, life: 0.5...1.1, opacity: 0.5)
        }

        return switch discharge.weapon {
        case .shotgun:
            Style(count: 16, reach: 0.1...1.3, spread: 0.2, size: 0.26...0.48, life: 1.3...2.7, opacity: 0.42)
        case .rifle:
            Style(count: 12, reach: 0.1...1.2, spread: 0.1, size: 0.2...0.36, life: 1.2...2.3, opacity: 0.4)
        default:
            Style(count: 9, reach: 0.05...0.75, spread: 0.18, size: 0.17...0.31, life: 1...2.1, opacity: 0.36)
        }
    }
}
