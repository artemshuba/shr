import Foundation
import SH1Assets
import SH1Game
import simd

/// One small cloud. Its way out of the barrel depends on the age alone. Only the wind adds up from frame to frame.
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

    let time: Double
    let life: Float
    /// Which cut of the noise it shows, from 0.
    let seed: Int
    private let start, blast, warmth: SIMD3<Float>
    private let size, opacity: Float
    private var drift = SIMD3<Float>.zero, velocity = SIMD3<Float>.zero

    /// The puffs of a shot or of a motor's stroke.
    static func puffs(of discharge: Discharges.Discharge) -> [SmokePuff] {
        var random = GunfireRandom(seed: discharge.serial)
        let style = style(of: discharge)
        let way: SIMD3<Float> = if case .shot(let way) = discharge.kind { way } else { [0, 1, 0] }
        return (0..<style.count).map { index in
            // Spread evenly along the blast, so that no shot leaves a gap.
            let share = (Float(index) + random.next(0...1)) / Float(style.count)
            let reach = style.reach.lowerBound + (style.reach.upperBound - style.reach.lowerBound) * share
            return SmokePuff(at: discharge, blast: way * reach, share: share, style: style, random: &random)
        }
    }

    private init(
        at discharge: Discharges.Discharge, blast: SIMD3<Float>, share: Float, style: Style,
        random: inout GunfireRandom
    ) {
        time = discharge.time
        start = discharge.point
        let side = SIMD3(random.next(-1...1), random.next(-1...1), random.next(-1...1))
        self.blast = blast + side * style.spread * simd_length(blast)
        warmth = [random.next(-0.06...0.06), random.next(Self.rise), random.next(-0.06...0.06)]
        life = random.next(style.life)
        // The front of the blast spreads the most.
        size = random.next(style.size) * (0.7 + 0.5 * share)
        opacity = style.opacity * random.next(0.7...1)
        seed = random.next(below: GunfireShader.Look.seeds)
    }

    /// Moves it with the air.
    /// - Parameters:
    ///   - wind: In metres a second.
    ///   - seconds: Since the last frame.
    mutating func blow(_ wind: SIMD2<Float>, seconds: Float) {
        velocity += (SIMD3(wind.x, 0, wind.y) - velocity) * (1 - exp(-seconds / Self.inertia))
        drift += velocity * seconds
    }

    /// The middle in the coordinates of the disc.
    func position(age: Float) -> SIMD3<Float> {
        start + blast * (1 - exp(-age / Self.drag)) + warmth * age + drift
    }

    /// From the middle to the end of the puff along the blast, longer than ``radius(age:)`` while it is young.
    func length(age: Float) -> SIMD3<Float> {
        guard simd_length(blast) > 0 else { return .zero }

        return simd_normalize(blast) * radius(age: age) * (1 + Self.stretch * exp(-age / Self.rounding))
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
