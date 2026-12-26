import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// The resort area and its bar, MAP5_S01 and MAP5_S02, where they differed from the running original.
@Suite(.needsDisc)
struct ResortTests {
    private static let resort = Location(MapName(5, 1)), bar = Location(MapName(5, 2))
    /// Harry has opened the way out of the sewer, and the bar.
    private static let arrived = 355, barOpen = 378

    // MARK: - Bar

    /// `Chara_Mumbler`
    private static let mumbler = 9
    private static let bag = "06LBAG_H"
    /// MapEvent_KaufmannBarFightCutscene, and the step in which Harry stands alone again.
    private static let fight = (slot: 10, end: 27)

    /// The Stalker_Update of the overlay moves the Mumbler of the bar. Kaufmann's bag is an object of the scene alone.
    @Test func mumblerFightsKaufmann() throws {
        var walker = try StoryWalker(Self.bar, at: [134.6, -18.3], flags: [Self.barOpen])
        try walker.start(slot: Self.fight.slot)

        var keys = Set<Int>(), bagSteps = Set<Int>(), bloody = 0
        walker.playScene { world, _ in
            guard let program = world.visit?.program else { return }

            if let actor = program.actors.first(where: { $0.character == Self.mumbler && $0.isVisible }) {
                keys.insert(actor.pose.from)
            }
            if world.objects.contains(where: { $0.model == Self.bag }) { bagSteps.insert(program.step) }
            if world.combat?.effects.stains.isEmpty == false { bloody += 1 }
        }
        #expect(keys.count > 10, "\(keys.count)")
        #expect(!bagSteps.isEmpty && !bagSteps.contains(Self.fight.end), "\(bagSteps)")
        #expect(bloody > 0 && walker.world.visit?.program.failures == 0)

        // The dead one stays.
        walker.wait(pictures: 25)
        #expect(!walker.world.objects.contains { $0.model == Self.bag })
        #expect(walker.world.visit?.program.actors.contains { $0.character == Self.mumbler } == true)
    }

    /// Everywhere else SHR moves the Mumblers itself.
    @Test func onlyTheBarHasItsOwnMumbler() throws {
        let library = try TestDisc.library()
        for name in MapName.all {
            let code = try MapCode(
                overlay: library.file(name.file), program: library.program, executable: library.executable, map: name)
            #expect(code.actors.contains(Self.mumbler) == (Location(name) == Self.bar), "\(name.file)")
        }
    }

    // MARK: - Resort

    /// GameState_InGame_Update leaves the world out while a riddle covers it, so neither the enemies nor the snow move.
    @Test func worldStandsStillBehindARiddle() throws {
        /// func_800EBA40, the lock with the numbers.
        let keypad = 3
        var walker = try StoryWalker(Self.resort, at: [32.1, 141.75], flags: [Self.arrived])
        let row = try #require(walker.world.visit?.story.events.first { $0.row == 13 })
        #expect(row.slot == keypad)
        try walker.start(slot: keypad)

        var last: [SIMD3<Float>]?, covered = 0, moved = 0
        for _ in 0..<150 {
            walker.wait(pictures: 1)
            let world = walker.world
            guard world.hidesWorld else {
                last = nil
                continue
            }

            let places = (world.encounter?.scene.enemies.map(\.position) ?? []) + world.snowflakes.map(\.point)
            if let last {
                covered += 1
                moved += places == last ? 0 : 1
            }
            last = places
        }
        #expect(covered > 50 && moved == 0 && last?.isEmpty == false, "\(moved) of \(covered)")
    }

    /// WeatherParticle_SystemUpdate has no snow in front of the light in the sky, func_800EC42C at step 8.
    @Test func noSnowInFrontOfTheLight() throws {
        /// `sysStateSteps[0]` with the light.
        let light = (slot: 7, step: 8)
        var walker = try StoryWalker(Self.resort, at: [-160, 16], flags: [Self.arrived])
        try walker.start(slot: light.slot)

        var clear = Set<Int>(), snowy = Set<Int>()
        walker.playScene { world, _ in
            guard case .program = world.script, let step = world.visit?.program.step else { return }

            if world.snowflakes.isEmpty { clear.insert(step) } else { snowy.insert(step) }
        }
        #expect(clear == [light.step] && snowy.count > 3, "\(clear) \(snowy)")
        #expect(!walker.world.snowflakes.isEmpty)
    }
}
