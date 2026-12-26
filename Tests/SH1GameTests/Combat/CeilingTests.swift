import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Collision_TriggerCeilingHeightGet with one rectangle of 0.5 by 0.25 m, one metre above the floor. Q12, +Y down.
struct CeilingTests {
    private static let ceiling = AirFrames.Ceiling(x: -1024...1024, z: 1024...2048, height: -4096)
    /// A head above the ceiling, and one below it.
    private static let above = -5000, below = -4000

    private func street() throws -> TownCollision {
        var street = try combatStreet()
        street.nearbyCeilings = [Self.ceiling]
        return street
    }

    /// The step ends 324 units before the edge. The body keeps its radius of 512 from it, to the precision of the root.
    @Test func ceilingHoldsWhoeverIsTaller() throws {
        let street = try street(), step: SIMD3<Int> = [0, 0, 700]
        let held = street.deflected(step, center: .zero, top: Self.above, radius: 512)
        #expect(held.x == 0 && (505...520).contains(held.z))
        #expect(street.deflected(step, center: .zero, top: Self.below, radius: 512) == step)
    }

    /// One step pushes a body no farther out than 0.1 m, and leaves one alone that is all the way in.
    @Test func ceilingPushesInSteps() throws {
        let street = try street()
        let pushed = street.deflected(.zero, center: [0, 1000], top: Self.above, radius: 1024)
        #expect(pushed.x == 0 && (-409...(-400)).contains(pushed.z))
        #expect(street.deflected(.zero, center: [0, 1500], top: Self.above, radius: 1024) == .zero)
    }
}
