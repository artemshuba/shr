import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The bosses of the story from the scene that brings them to the one that follows the fight.
@Suite(.needsDisc)
struct StoryBossTests {
    /// The flags that decide the ending: Kaufmann has the Aglaophotis, and Cybil lives.
    private static let bottle = 391, cybil = 449
    static let endings: [(flags: Set<Int>, ending: Int)] = [
        ([bottle, cybil], 1), ([bottle], 2), ([cybil], 3), ([], 4),
    ]

    @Test func splitHeadWaitsForItsSceneAndOpensTheWay() throws {
        var walker = try StoryWalker(.boilerRoom, at: [19.72, 23.1])
        #expect(walker.play(for: 120) { $0.flags.contains(130) && $0.world.script == nil })
        let isWaiting = (walker.boss as? SplitHead)?.isWaiting
        #expect(isWaiting == false)
        #expect(walker.play(for: 60, fights: true) { $0.flags.contains(131) })
        #expect(walker.play(for: 60) { $0.world.nextLocation != nil })
    }

    @Test func larvaComesFightsAndCreepsAway() throws {
        var walker = try StoryWalker(.mall, at: [130.8, 94], flags: [320, 321])
        #expect(walker.play(for: 20) { !$0.world.figures.isEmpty })
        #expect(walker.play(for: 90) { $0.flags.contains(324) && $0.boss is Twinfeeler })
        #expect(walker.world.figures.isEmpty)
        #expect(walker.play(for: 180, fights: true) { $0.flags.contains(326) })
        #expect(walker.play(for: 60) { $0.flags.contains(327) && $0.world.script == nil })
        #expect(walker.boss == nil && walker.world.figures.isEmpty)
        #expect(!walker.play(for: 5) { $0.boss != nil || !$0.world.figures.isEmpty })
    }

    /// EventFlag_335: a save from the middle of the fight begins it again.
    @Test func larvaComesBackAfterASave() throws {
        var walker = try StoryWalker(.mall, at: [120, -141.5], flags: [320, 321, 323, 324, 325])
        #expect(walker.play(for: 60) { $0.boss is Twinfeeler })
        #expect(!walker.flags.contains(335))
    }

    @Test func mothComesFightsAndFalls() throws {
        var walker = try StoryWalker(.roof, at: [-120, -104], flags: [346, 347])
        #expect(walker.play(for: 90) { $0.flags.contains(349) && $0.boss is Floatstinger })
        #expect(walker.play(for: 120, fights: true) { $0.flags.contains(350) })
        #expect(walker.world.figures.count == 1)
        #expect(walker.play(for: 60) { $0.world.nextLocation != nil })
    }

    @Test func cybilFightsThrowsThePistolAwayAndDies() throws {
        var walker = try StoryWalker(.carousel, at: [25, -100], flags: [440])
        #expect(walker.play(for: 240) { $0.boss is MonsterCybil })
        #expect(walker.flags.isSuperset(of: [441, 442, 443, 467]))
        #expect(!walker.world.movingParts.isEmpty)
        #expect(walker.play(for: 60, fights: true) { $0.flags.contains(444) })
        #expect(walker.play(for: 60) { $0.flags.contains(445) && $0.boss is MonsterCybil })
        #expect(walker.play(for: 60, fights: true) { $0.flags.contains(446) })
        #expect(walker.play(for: 240) { $0.flags.isSuperset(of: [447, 450, 470]) })
        #expect(walker.play(for: 400) { $0.world.nextLocation != nil })
    }

    /// func_800E2950: both halves of her body play the same motion, and the pistol leaves her hand at key 66.
    @Test func cybilThrowsThePistolWithBothHalvesOfHerBody() throws {
        var walker = try StoryWalker(.carousel, at: [25, -100], flags: [440])
        #expect(walker.play(for: 240) { $0.boss is MonsterCybil })
        #expect(walker.play(for: 60, fights: true) { $0.flags.contains(444) })

        var seen = [(key: Int, isArmed: Bool)]()
        _ = walker.play(for: 60) { walker in
            guard let cybil = walker.world.figures.first, let torso = cybil.torso else { return false }

            if (47...72).contains(torso.frame) {
                #expect(abs(torso.frame - cybil.sample.frame) <= 1)
                seen.append((torso.frame, cybil.hands?.contains(3) == true))
            }
            return walker.flags.contains(445)
        }
        #expect(seen.contains { $0.key < 60 && $0.isArmed } && seen.contains { $0.key > 67 && !$0.isArmed })
        #expect(!seen.contains { $0.key < 65 && !$0.isArmed })
    }

    /// The functions of the map show the rescue, and the fight does not begin again.
    @Test func aglaophotisSavesCybilInTheStory() throws {
        var walker = try StoryWalker(.carousel, at: [25, -100], flags: [440])
        walker.world.belongings.take(.unknownLiquid, count: 1)
        #expect(walker.play(for: 240) { $0.boss is MonsterCybil })
        CybilRescueTests.approach(&walker.world)
        try CybilRescueTests.treat(&walker.world)
        #expect(walker.play(for: 10) { $0.flags.contains(448) && $0.boss == nil })
        // The parasite is next to her.
        #expect(walker.play(for: 60) { $0.world.figures.count == 2 })
        #expect(walker.play(for: 120) { $0.boss != nil || $0.flags.isSuperset(of: [449, 450, 462]) })
        #expect(walker.boss == nil && walker.flags.isDisjoint(with: [444, 446, 447]))
        #expect(walker.play(for: 400) { $0.world.nextLocation != nil })
    }

    @Test func incubatorComesOutOfTheSceneAndDies() throws {
        var walker = try StoryWalker(.nowhere, at: [139.7, 101.1])
        #expect(walker.play(for: 240) { $0.flags.contains(577) && $0.boss is MonsterIncubator })
        #expect(walker.play(for: 120, fights: true) { $0.flags.contains(582) })
        #expect(walker.play(for: 240) { $0.flags.isSuperset(of: [586, 587]) })
    }
    /// Kaufmann throws the bottle, the light brings the Incubus out of the woman, and the fight takes over from there.
    @Test func incubusComesOutOfTheSceneAndDies() throws {
        var walker = try StoryWalker(.nowhere, at: [139.7, 101.1], flags: [Self.bottle])
        // She lets the light through and fades as he comes.
        #expect(walker.play(for: 240) { $0.figure("BAR")?.look == .glows && $0.figure("BAR")?.fade ?? 0 > 0.25 })
        #expect(walker.play(for: 60) { $0.figure("BOS")?.look == .solid })
        #expect(walker.play(for: 60) { $0.flags.contains(577) && $0.boss is Incubus })
        #expect(walker.figure("BOS") == nil)

        #expect(walker.play(for: 120, fights: true) { $0.flags.contains(578) })
        #expect(walker.boss == nil)
        #expect(walker.play(for: 60) { $0.figure("BOS")?.look == .glows && $0.figure("BOS")?.fade ?? 0 > 0.25 })
        #expect(walker.play(for: 60) { $0.figure("BAR")?.look == .solid })
        #expect(walker.play(for: 60) { $0.world.sceneItem?.name == "BABY" })
        #expect(walker.figure("BAR")?.look == .blends)
        #expect(walker.play(for: 120) { $0.flags.isSuperset(of: [579, 580, 585, 587]) })
    }

    /// The card remembers an ending by its number in `e_GameEnding`.
    @Test(arguments: endings) func fightLeadsToItsEnding(_ flags: Set<Int>, ending: Int) throws {
        var walker = try StoryWalker(.nowhere, at: [139.7, 101.1], flags: flags)
        #expect(walker.play(for: 1500, fights: true) { $0.world.resultsScreen != nil })
        #expect((1...5).filter { walker.world.saveCard.hasSeen(ending: $0) } == [ending])
        #expect(walker.world.resultsScreen?.result.ending?.rawValue == 1 << (ending - 1))

        // The results have the song of the menus, until the player begins anew.
        walker.play(for: 1) { _ in false }
        #expect(walker.world.storyMusic?.song == MenuMusic.song)
        #expect(walker.world.musicMix?.layers.dropFirst().allSatisfy { $0 > 0 } == true)
        walker.leaveResults()
        #expect(walker.world.end == .finished)
    }

    /// A small larva of the mall is as bright as the light at its place, func_800D3694 and func_80055D78.
    @Test func flashlightReachesALarva() throws {
        /// The larva lies in this direction from Harry.
        let ahead = Float.pi / 2
        var walker = try StoryWalker(.mall, at: [130.8, 94])
        func fade(facing yaw: Float) -> Float? {
            walker.world.player.place(at: [130.8, 94], facing: yaw, collision: walker.world.collision)
            walker.play(for: 1) { _ in false }
            return walker.figure("WRM")?.fade
        }

        let lit = try #require(fade(facing: ahead)), dark = try #require(fade(facing: -ahead))
        #expect(lit < 0.75 && dark > lit)
    }

    /// The small larvae of the mall crawl over a body on the floor. They do not hover above it.
    @Test func larvaeLieOnTheirPrey() throws {
        /// In meters above the floor.
        let prey: ClosedRange<Float> = -0.1...0.45
        var walker = try StoryWalker(.mall, at: [130.8, 94])
        walker.play(for: 1) { _ in false }
        let larvae = walker.world.figures.filter { $0.model.name == "WRM" }
        #expect(larvae.count == 2)
        for larva in larvae {
            #expect(larva.scales[0] != nil)
            // A place in the world of the original, with Y down in 256ths of a meter.
            let heights = larva.bones.map { -$0.position.y / 256 }
            #expect(heights.allSatisfy(prey.contains), "\(heights.min() ?? 0) \(heights.max() ?? 0)")
        }
    }
}

extension StoryWalker {
    /// Somebody whom a scene moves, by the name of the model.
    fileprivate func figure(_ name: String) -> StoryFigure? { world.figures.first { $0.model.name == name } }
}
