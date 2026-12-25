import Foundation
import simd

/// A glowing spark over the burning pit in Enhanced.
///
/// Its whole way follows from the time, so nothing has to be kept between two pictures. Most embers float up in the hot
/// air and circle in it. The others are thrown out of the fire and fall back in an arc.
struct PitEmber {
    /// What chance decides at the start of an ember.
    private struct Start {
        /// In metres from the middle of the pit.
        var position: SIMD3<Float>
        /// Metres per second.
        var velocity: SIMD3<Float>
        /// Radians, for the circles.
        var turn: Float
        var size: Float
        var isThrown: Bool
    }

    static let count = 150
    /// One in so many is thrown.
    private static let throwing = 4
    /// Seconds between two pictures of the streak that a moving ember leaves.
    private static let exposure = 1.0 / 40
    /// Metres per second squared.
    private static let gravity: Float = 5
    /// The radii in metres. Most embers are close to the smallest.
    private static let sizes: ClosedRange<Float> = 0.002...0.008

    /// In metres from the middle of the pit on the floor.
    let position: SIMD3<Float>
    /// Where it was a moment ago.
    let tail: SIMD3<Float>
    /// From 1 for a white one to 0 for a dead one.
    let heat: Float
    /// The radius in metres.
    let size: Float

    /// The embers that glow at a time of the scene, in seconds.
    static func shown(at time: Double) -> [PitEmber] {
        (0..<count).compactMap { index in
            var chance = Chance(seed: UInt64(index))
            let life = Double(index % throwing == 0 ? chance.next(0.7, 1.3) : chance.next(1.6, 3.4))
            let clock = time + Double(chance.next(0, 1)) * life
            let cycle = (clock / life).rounded(.down)
            let age = clock - cycle * life

            var renewed = Chance(seed: UInt64(index) &+ UInt64(bitPattern: Int64(cycle)) &* 0x1_0001)
            let start = start(isThrown: index % throwing == 0, chance: &renewed)
            let position = place(start, age: Float(age))
            guard position.y > 0 else { return nil }

            // It cools down on the way, and flickers in the air.
            let left = 1 - Float(age / life)
            let flicker = 0.8 + 0.2 * sin(Float(age) * 23 + start.turn * 5)
            return PitEmber(
                position: position, tail: place(start, age: Float(max(0, age - exposure))),
                heat: min(1, left * 1.25) * flicker, size: start.size)
        }
    }

    private static func start(isThrown: Bool, chance: inout Chance) -> Start {
        let share = chance.next(0, 1)
        let size = sizes.lowerBound + (sizes.upperBound - sizes.lowerBound) * share * share * share
        let angle = chance.next(0, 2 * .pi)
        let outward = SIMD3<Float>(cos(angle), 0, sin(angle))
        if isThrown {
            return Start(
                position: outward * 0.3 + [0, chance.next(0.7, 1.5), 0],
                velocity: outward * chance.next(0.5, 1.7) + [0, chance.next(1.4, 2.8), 0],
                turn: angle, size: size, isThrown: true)
        }

        return Start(
            position: outward * chance.next(0.1, 0.5) + [0, chance.next(0.6, 1.8), 0],
            velocity: outward * chance.next(0.02, 0.25) + [0, chance.next(0.8, 1.9), 0],
            turn: angle, size: size, isThrown: false)
    }

    private static func place(_ start: Start, age: Float) -> SIMD3<Float> {
        var place = start.position + start.velocity * age
        if start.isThrown {
            place.y -= gravity * age * age / 2
            return place
        }

        // The circles widen with the height, and a slower wave carries neighbours the same way.
        let reach = 0.05 + 0.16 * age
        let turn = start.turn + age * (2.4 + start.velocity.y)
        place.x += reach * sin(turn) + 0.12 * age * sin(place.y * 1.7 + start.turn * 0.3)
        place.z += reach * cos(turn * 0.83) + 0.12 * age * cos(place.y * 1.4 + start.turn * 0.3)
        return place
    }

    /// Even numbers that follow from a seed (SplitMix64).
    private struct Chance {
        private var state: UInt64

        init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }

        mutating func next(_ low: Float, _ high: Float) -> Float {
            state &+= 0x9E37_79B9_7F4A_7C15
            var bits = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
            bits = (bits ^ (bits >> 27)) &* 0x94D0_49BB_1331_11EB
            return low + (high - low) * Float((bits ^ (bits >> 31)) >> 40) / Float(1 << 24)
        }
    }
}
