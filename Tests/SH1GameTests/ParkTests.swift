import SH1TestSupport
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// The amusement park, MAP6_S04, where it differed from the running original.
@Suite(.needsDisc)
struct ParkTests {
    /// The functions of its scenes: func_800E3244, func_800E3EF4 and func_800E558C.
    private enum Scene {
        static let rescue = 8, flauros = 9, meeting = 10
    }

    private static let park = Location(MapName(6, 4)), place = SIMD2<Float>(-8, 25)
    /// Everything up to the end of the fight with Cybil.
    private static let afterFight: Set<Int> = [440, 441, 442, 443, 444, 445, 446, 447, 467, 470]
    /// She lives, and Harry goes on.
    private static let saved = 450

    /// The picture turns blue while the parasite dies. The brightness screen still adds its part to the shade.
    @Test func rescueTurnsThePictureBlue() throws {
        var walker = try StoryWalker(Self.park, at: Self.place, flags: Self.afterFight)
        try walker.start(slot: Scene.rescue)

        var steps = Set<Int>()
        walker.playScene { world, _ in
            guard case .program = world.script, let step = world.visit?.program.step, !world.screenShapes.isEmpty
            else { return }

            #expect(world.screenShapes.allSatisfy { $0.subtracts && !$0.isLast && $0.depth == 0 })
            steps.insert(step)
        }
        #expect(steps == Set(22...27))
        #expect(walker.world.visit?.program.failures == 0)
    }

    /// The darkness that falls together and the glow of the Flauros lie over the picture. Harry takes the thing with
    /// keys that this scene alone loads.
    @Test func flaurosDarkensThePictureAndGlows() throws {
        /// `sysStateSteps[0]` of the darkness, and of its first and of its last glow.
        let dark = Set(17...18), firstGlow = 20, lastGlow = 66
        var walker = try StoryWalker(Self.park, at: Self.place, flags: Self.afterFight.union([Self.saved]))
        try walker.start(slot: Scene.meeting)
        walker.playScene { _, _ in }
        try walker.start(slot: Scene.flauros)

        var takes = Set<Int>(), glows = Set<Int>(), grown = Set<Int>(), keyless = Set<Int>(), most = 0
        walker.playScene { world, _ in
            guard case .program = world.script, let step = world.visit?.program.step else { return }

            let shapes = world.screenShapes
            if shapes.contains(where: \.subtracts) {
                // It takes out what the brightness screen has added too.
                #expect(shapes.contains { $0.subtracts && $0.isLast })
                takes.insert(step)
            } else if !shapes.isEmpty {
                glows.insert(step)
            }
            if world.figures.contains(where: { !$0.scales.isEmpty }) { grown.insert(step) }
            if world.visit?.heroKeys == nil { keyless.insert(step) }
            most = max(most, shapes.count)
        }
        #expect(takes == dark && glows.min() == firstGlow && glows.max() == lastGlow)
        // Nothing of it is left for the talk between the two lights.
        #expect(glows.isDisjoint(with: 37...56) && most > 500)
        #expect(!grown.isEmpty && grown.isSubset(of: glows))
        #expect(keyless.isEmpty && walker.world.visit?.program.failures == 0)
    }

    /// Harry's keys belong to the map that he leaves.
    @Test func loadedKeysTakeThePlaceOfThoseOfTheMap() throws {
        var walker = try StoryWalker(Self.park, at: Self.place, flags: Self.afterFight.union([Self.saved]))
        let usual = try #require(walker.world.heroKeys)
        #expect(walker.world.visit?.heroKeys == nil)

        try walker.start(slot: Scene.meeting)
        walker.playScene { _, _ in }
        #expect(try #require(walker.world.heroKeys).bank != usual.bank)
        let assets = try TestDisc.map(Self.park)
        #expect(assets.story?.heroKeys(file: -1) == nil)
    }
}
