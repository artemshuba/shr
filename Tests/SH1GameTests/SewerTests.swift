import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// The sewer of MAP5_S00 where it differed from the running original.
@Suite(.needsDisc)
struct SewerTests {
    private static let sewer = Location(MapName(5, 0))
    /// In front of the water with the exit key.
    private static let water = SIMD2<Float>(-92, -6)
    private static let entrance = SIMD2<Float>(49.5, -44)
    /// Harry has come down the ladder, and he has the exit key.
    private static let arrived = 355, keyTaken = 354
    /// func_800D6B00
    private static let keyScene = 5
    /// The row of the Hanged Scratcher that func_800D6B00 adds.
    private static let waitingRow = 14
    /// The steps in which func_800D6490 and func_800D6414 throw up the water.
    private static let spraySteps: Set<Int> = [13, 14]

    /// func_800CB25C: a red light on the water where the key lies, with dark stains in it. It stays when Harry has the
    /// key, and shows only near its room.
    @Test func keyGlimmersInTheWater() throws {
        func sheets(at place: SIMD2<Float>, _ flags: Set<Int>) throws -> Set<ParticleSheets.Sheet> {
            var walker = try StoryWalker(Self.sewer, at: place, flags: flags)
            var sheets = Set<ParticleSheets.Sheet>()
            for _ in 0..<50 {
                walker.wait(pictures: 1)
                for packet in walker.world.particles?.packets ?? [] {
                    #expect(packet.subtracts == (packet.sheet == .stains))
                    sheets.insert(packet.sheet)
                }
            }
            return sheets
        }

        #expect(try sheets(at: Self.water, [Self.arrived]) == [.puddle, .stains])
        #expect(try sheets(at: Self.water, [Self.arrived, Self.keyTaken]) == [.puddle, .stains])
        #expect(try sheets(at: Self.entrance, [Self.arrived]).isEmpty)
    }

    /// Three Hanged Scratchers come out of the wall, out of the water and down from the ceiling as the scene lets them,
    /// and the water splashes.
    @Test func scratchersComeForTheKey() throws {
        var walker = try StoryWalker(Self.sewer, at: Self.water, flags: [Self.arrived])
        try walker.start(slot: Self.keyScene)

        var entering = 0, sprayed = Set<Int>()
        walker.playScene { world, _ in
            let step = world.visit?.program.step ?? 0
            let actors = world.encounter?.scene.enemies.compactMap { $0 as? HangedScratcher } ?? []
            entering = max(entering, actors.count { $0.control == .triggeredEntry })
            if world.particles?.spray.isEmpty == false { sprayed.insert(step) }
        }
        #expect(entering >= 3 && !sprayed.isEmpty && sprayed.isSubset(of: Self.spraySteps), "\(entering) \(sprayed)")
        #expect(walker.flags.contains(Self.keyTaken) && walker.world.visit?.program.failures == 0)

        // They fight on from where they have landed.
        walker.wait(pictures: 100)
        let left = walker.world.encounter?.scene.enemies.compactMap { $0 as? HangedScratcher } ?? []
        #expect(left.count >= 3 && left.allSatisfy { $0.control != .triggeredEntry && $0.healthQ12 > 0 })
        #expect(walker.world.particles?.spray.isEmpty == true)
    }

    /// Another one waits by the way out, but not on EASY. Then its row, which nothing else brings, stays empty.
    @Test(arguments: [CombatDifficulty.easy, .normal, .hard])
    func oneMoreScratcherWaits(on difficulty: CombatDifficulty) throws {
        var walker = try StoryWalker(Self.sewer, at: Self.water, flags: [Self.arrived], difficulty: difficulty)
        try walker.start(slot: Self.keyScene)

        var waits = false
        walker.playScene { world, _ in
            let slots = world.encounter?.scene.enemies.indices ?? 0..<0
            waits = waits || slots.contains { world.visit?.spawner.row(in: $0) == Self.waitingRow }
        }
        #expect(walker.flags.contains(Self.keyTaken) && waits == (difficulty != .easy))
    }

    /// The scene on the ladder of row 11 sets the height itself. The floor may not pull Harry down.
    @Test func ladderHoldsHarry() throws {
        var walker = try StoryWalker(Self.sewer, at: [40, -50])
        var highest: Float = 0
        walker.playScene { world, _ in highest = max(highest, world.player.position.y) }
        #expect(highest > 1.5, "\(highest)")

        let player = walker.world.player
        #expect(walker.flags.contains(Self.arrived))
        #expect(player.position.y == walker.world.collision.ground(player.groundPosition))
    }
}
