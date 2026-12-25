import SH1TestSupport
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// How the birds of the maps begin.
struct AirSpawnTests {
    /// Native Q12.
    private static let metre = 4096
    private static let frame = 34

    private func hatch(_ spawn: AirSpawn, at point: SIMD3<Int>, in field: AirField) throws -> AirScreamer {
        var random = CombatRandom()
        return AirScreamer(
            spawn, row: 0, species: .airScreamer, at: point, yaw: 0, field: field, assets: try TestDisc.combatAssets(),
            random: &random)
    }

    private func field(harry: SIMD3<Int>) throws -> AirField {
        AirField(
            player: harry, yaw: 2048, collision: try combatStreet(),
            ceilings: AirCeilings([], around: .zero))
    }

    /// Outside the crossing it comes over it to Harry, or from behind him. In the crossing his view chooses the street.
    @Test(arguments: [
        (SIMD3(4, 0, 40), 0, SIMD2(4, 60), 2048), (SIMD3(4, 0, -40), 0, SIMD2(4, -60), 0),
        (SIMD3(60, 0, 0), 0, SIMD2(80, 0), 3072), (SIMD3(-60, 0, 0), 0, SIMD2(-80, 0), 1024),
        (SIMD3(4, 0, 0), 0, SIMD2(24, 0), 3072), (SIMD3(4, 0, 0), 1024, SIMD2(4, -20), 0),
        (SIMD3(4, 0, 0), 2048, SIMD2(-16, 0), 1024), (SIMD3(4, 0, 0), 3072, SIMD2(4, 20), 2048),
        (SIMD3(4, 0, 0), 3500, SIMD2(4, 20), 2048), (SIMD3(4, 0, 0), 3700, SIMD2(24, 0), 3072),
    ]) func streetArrival(harry: SIMD3<Int>, facing: Int, place: SIMD2<Int>, yaw: Int) {
        let point = harry &* Self.metre
        let arrival = AirStreetArrival(harry: point, facing: facing, spot: point)
        #expect(arrival.position == [place.x * Self.metre, -2 * Self.metre, place.y * Self.metre])
        #expect(arrival.yaw == yaw)
    }

    /// A Harry far off the street is met along the other one.
    @Test func streetArrivalFromAside() {
        let harry = SIMD3(60, 0, 50) &* Self.metre
        let arrival = AirStreetArrival(harry: harry, facing: 0, spot: harry)
        #expect(arrival.position == [16 * Self.metre, -2 * Self.metre, harry.z] && arrival.yaw == 3072)
    }

    /// Unseen, a bird bites again and again, and leaves its meal within a minute.
    @Test(.needsDisc) func eatsAndLeaves() throws {
        let far = try field(harry: [0, 0, 60 * Self.metre])
        var bird = try hatch(.feeding, at: .zero, in: far), random = CombatRandom()
        #expect(bird.control == .feeding && bird.clock.motion == .biteEnd)

        var bites = 0, seconds = 0.0, wasBiting = false
        while bird.control == .feeding && seconds < 80 {
            _ = bird.advance(far, delta: Self.frame, random: &random)
            let isBiting = bird.clock.motion == .biteStart
            if isBiting && !wasBiting { bites += 1 }
            wasBiting = isBiting
            seconds += Double(Self.frame) / Double(Self.metre)
        }
        #expect(bird.control == .groundDisengage)
        #expect((1...7).contains(bites) && seconds < 70)
        #expect(bird.isCrossedOff)
    }

    /// It takes on a Harry that it sees.
    @Test(.needsDisc) func leavesItsMealForHarry() throws {
        let near = try field(harry: [0, 0, 4 * Self.metre])
        var bird = try hatch(.feeding, at: .zero, in: near), random = CombatRandom()
        for _ in 0..<240 where bird.control == .feeding { _ = bird.advance(near, delta: Self.frame, random: &random) }
        #expect(bird.control == .groundPursue && bird.mode == 3 && bird.hasDetectedPlayer)
        #expect(!bird.isCrossedOff)
    }

    /// The first tick puts it 20 m away and lets it glide on from there.
    @Test(.needsDisc) func glidesAlongTheStreet() throws {
        let harry = SIMD3(4, 0, 40) &* Self.metre, street = try field(harry: harry)
        var bird = try hatch(.glidingAlongStreet, at: harry, in: street), random = CombatRandom()
        _ = bird.advance(street, delta: Self.frame, random: &random)
        // It sees Harry at once.
        #expect(bird.control == AirAttack.scratch.watch && bird.sense.detected)
        #expect(abs(bird.positionQ12.z - 60 * Self.metre) < Self.metre / 4 && bird.movement.forward > 0)
    }
}
