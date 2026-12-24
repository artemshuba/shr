import simd

/// Finds the pieces of litter under the feet of those who walk through it, and how they fly aside.
struct Footsteps {
    /// Someone who has moved since the last frame, in metres per second.
    private struct Step {
        let place, velocity: SIMD2<Float>
    }

    /// Metres around a walker.
    private static let reach: Float = 0.38
    /// Metres per second away from the walker: at the slowest walk, and what each metre per second of the walk adds.
    private static let aside: Float = 0.45, haste: Float = 0.22
    /// The share of the walker's velocity that a piece takes along.
    private static let along: Float = 0.12
    /// Metres per second upward, for a hop of a few centimetres.
    private static let hop: ClosedRange<Float> = 0.25...0.75
    /// Metres per second. Below this someone only shifts on the spot. Above it the game has moved them.
    private static let walking: ClosedRange<Float> = 0.3...12
    /// Metres per second. A faster walker moves the litter no more than this.
    private static let fastest: Float = 5
    /// Metres above the ground up to which a walker touches the litter. Some enemies fly.
    private static let height: Float = 0.4

    /// Where someone walks now, as x and z.
    var touched: [SIMD2<Float>] { steps.map(\.place) }
    private var steps = [Step]()
    private var places = [SIMD3<Float>]()
    private var random = LitterRandom(state: 76)

    /// - Parameter ground: The height at x and z.
    mutating func update(_ walkers: [SIMD3<Float>], elapsed: Float, ground: (SIMD2<Float>) -> Float?) {
        // An enemy that is gone shifts the others. For that frame they are taken for moved by the game.
        steps = zip(walkers, places).compactMap { now, before in
            let place = SIMD2(now.x, now.z), velocity = (place - SIMD2(before.x, before.z)) / elapsed
            guard Self.walking.contains(simd_length(velocity)), let floor = ground(place),
                abs(now.y - floor) < Self.height
            else { return nil }

            return Step(place: place, velocity: velocity)
        }
        places = walkers
    }

    /// The velocity that a piece gets from a foot, or `nil` if none touches it.
    /// - Parameter weight: 1 for a leaf, more for what is heavier.
    mutating func kick(at place: SIMD2<Float>, weight: Float) -> SIMD3<Float>? {
        guard let step = steps.first(where: { simd_distance($0.place, place) < Self.reach }) else { return nil }

        let way = place - step.place, distance = simd_length(way), speed = min(simd_length(step.velocity), Self.fastest)
        let out = distance > 1e-3 ? way / distance : SIMD2(1, 0)
        let flat = out * (Self.aside + Self.haste * speed) + step.velocity * Self.along
        let share = random.next(0.5...1.2) / weight
        return SIMD3(flat.x * share, random.next(Self.hop) / weight, flat.y * share)
    }
}
