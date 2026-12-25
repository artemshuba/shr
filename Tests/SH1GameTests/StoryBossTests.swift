import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The bosses of the story from the scene that brings them to the one that follows the fight.
@Suite(.needsDisc)
struct StoryBossTests {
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
}
