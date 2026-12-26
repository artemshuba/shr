import SH1TestSupport
import SHCore
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// The antique shop, the town and the mall of MAP4 where they differed from the running original.
@Suite(.needsDisc)
struct OtherTownTests {
    private static let shop = Location(MapName(4, 1)), mall = Location(MapName(4, 3))
    private static let altar = SIMD2<Float>(182, -61), hall = SIMD2<Float>(119.5, -141.5),
        televisions = SIMD2<Float>(164.5, -60)

    /// The televisions of the mall show pictures, and one hears them.
    private static let televisionFlags: Set<Int> = [332, 333]
    /// The fence gives way, Harry fell on his back with it, and he lies below.
    private static let fenceFlag = 320, backwardFlag = 322, fallenFlag = 321

    // MARK: - Fire

    /// fire.c burns on the altar of MAP4_S01 and on the vines of MAP3_S05. Step 9 of func_800D3420 clears the first one.
    @Test func altarBurns() throws {
        var walker = try StoryWalker(Self.shop, at: Self.altar)
        // It leaves the camera and the bodies for the next one.
        try walker.start(slot: 4)
        walker.playScene { _, _ in }
        try walker.start(slot: 5)
        var most = 0, trails = Set<Afterimage>()
        walker.playScene { world, _ in
            most = max(most, world.particles?.flames.count ?? 0)
            world.afterimage.map { _ = trails.insert($0) }
        }
        #expect(most > 20, "\(most)")
        #expect(trails == [.records, .holds, .blends])
        #expect(walker.world.particles?.flames.isEmpty == true && walker.world.visit?.program.failures == 0)
    }

    /// The boiler room has its fire from SHR, which must not burn twice.
    @Test func onlyTwoMapsBurnInAScene() throws {
        func burns(_ chapter: Int, _ section: Int) throws -> Bool {
            try #require(try TestDisc.map(Location(MapName(chapter, section))).story).fireSprites != nil
        }
        #expect(try burns(4, 1) && burns(3, 5))
        #expect(try !burns(1, 5) && !burns(4, 3))
    }

    // MARK: - Mall

    /// func_800DA3E0 has the screens run after the first scene with them.
    @Test func televisionsRun() throws {
        var walker = try StoryWalker(Self.mall, at: Self.televisions, flags: Self.televisionFlags)
        walker.world.player.place(at: Self.televisions, facing: .pi / 2, collision: walker.world.collision)
        walker.wait(pictures: 50)
        let screens = walker.world.televisions
        #expect(!screens.isEmpty)
        for screen in screens {
            #expect(screen.corners.count == 4 && (1...255).contains(screen.light))
            #expect(
                screen.corners.allSatisfy {
                    (0...Float(TelevisionSheets.width)).contains($0.texel.x)
                        && (0...Float(TelevisionSheets.height)).contains($0.texel.y)
                })
        }

        walker = try StoryWalker(Self.mall, at: Self.televisions)
        walker.wait(pictures: 20)
        #expect(walker.world.televisions.isEmpty)
    }

    /// The scene before the fight breaks the floor, and the fight goes on with the same dust and holes.
    @Test func larvaBreaksTheFloorBeforeTheFight() throws {
        var walker = try StoryWalker(
            Self.mall, at: Self.hall, flags: [Self.fenceFlag, Self.fallenFlag, Self.backwardFlag])
        try walker.start(slot: 4)
        var hasDust = false, hasHole = false
        walker.playScene { world, _ in
            guard let ground = world.combat?.effects.ground else { return }

            hasDust = hasDust || ground.columns.contains { !$0.isFree }
            hasHole = hasHole || ground.holes.contains(where: \.isVisible)
        }
        #expect(hasDust && hasHole, "\(hasDust) \(hasHole)")
    }

    /// Map_WorldObjectsUpdate of MAP4_S03 looks at the way of the last fall.
    @Test(arguments: [PlayerFall.backward, .forward])
    func fenceRemembersTheFall(side: PlayerFall) throws {
        var walker = try StoryWalker(Self.mall, at: [130.5, 95], flags: [Self.fenceFlag])
        walker.wait(pictures: 2)
        walker.world.encounter?.scene.injury.fall(side)
        walker.wait(pictures: 100)
        #expect(walker.flags.contains(Self.fallenFlag))
        #expect(walker.flags.contains(Self.backwardFlag) == (side == .backward))
    }

    // MARK: - Scenes

    /// Player_ControlFreeze: Harry does not go on reeling from a blow while a scene moves him.
    @Test func sceneEndsABlow() throws {
        var walker = try StoryWalker(Self.shop, at: Self.altar)
        try walker.start(slot: 4)
        walker.world.encounter?.scene.injury.fall()
        #expect(walker.world.encounter?.scene.reacting == true)

        var directed = 0, reacting = 0
        walker.playScene { world, _ in
            guard case .program(let scene) = world.script, scene.figure != nil else { return }

            directed += 1
            reacting += world.combat?.reacting == true ? 1 : 0
        }
        #expect(directed > 0 && reacting == 0, "\(reacting) of \(directed)")
    }

    /// The first call of the functions of a map comes before the first picture, and so do the loops that it starts.
    @Test func soundsOfTheArrivalAreHeard() throws {
        /// Sfx_Unk1542, the fans of MAP4_S02, and the televisions of MAP4_S03.
        let fans = 1542, screens = [1563, 1564]
        func first(_ walker: StoryWalker) -> Set<Int> {
            var walker = walker
            walker.wait(pictures: 1)
            return Set(walker.world.sceneSounds.filter { $0.order == .plays }.map(\.cue.rawValue))
        }
        #expect(first(try StoryWalker(Location(MapName(4, 2)), at: [61, -22.5])).contains(fans))
        #expect(
            first(try StoryWalker(Self.mall, at: Self.televisions, flags: Self.televisionFlags))
                .isSuperset(of: screens))
    }
}
