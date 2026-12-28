import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Right and wrong answers, against what PAL SLES-01514 does with them.
@Suite(.needsDisc)
struct RiddleAnswerTests {
    private static let hospital = Location(MapName(3, 1)), generatorRow = 20, generatorFlag = 211
    private static let mall = Location(MapName(4, 1)), cabinetRow = 7

    @Test(arguments: RiddleAnswer.all) func riddleTakesOnlyItsAnswer(_ answer: RiddleAnswer) throws {
        var player = try RiddlePlayer(answer.location, row: answer.row, flags: answer.flags, using: answer.item)
        if answer.asks { player.answer(0) }
        for place in answer.presses { player.press(at: place) }
        player.leave()

        #expect(player.isOver)
        #expect(player.world.events.flags.intersection(answer.watched) == answer.result)
    }

    /// The generator has a page before its question. SHR used to start it without asking.
    @Test(arguments: [(0, true), (1, false), (nil, false)] as [(Int?, Bool)])
    func generatorAsksAfterItsPage(_ place: Int?, _ starts: Bool) throws {
        var player = try RiddlePlayer(Self.hospital, row: Self.generatorRow)
        player.wait { $0.world.page != nil }
        #expect(player.world.question == nil)
        player.answer(place)
        player.wait()

        #expect(player.isOver && player.changes.set.contains(Self.generatorFlag) == starts)
    }

    @Test func cabinetAsksAfterItsPage() throws {
        var player = try RiddlePlayer(Self.mall, row: Self.cabinetRow)
        player.wait { $0.world.page != nil }
        #expect(player.world.question == nil)
        let place = player.world.player.position
        player.answer(1)
        player.wait()

        #expect(player.isOver && player.changes.set.isEmpty && player.world.player.position == place)
    }

    /// The next message of the table can be a question that has nothing to do with this one.
    @Test func endedMessageAsksNothing() throws {
        let story = try #require(try TestDisc.map(Location(MapName(5, 2))).story)
        /// "Used the Safe key." and "There is a Safe key. Take it?"
        let used = 47, found = 48
        #expect(story.pages(from: used).count == 1 && story.question(used) == nil)
        #expect(story.pages(from: found).isEmpty && story.question(found) != nil)
    }

    /// Gfx_MapMsg_Draw: START turns the pages as long as it is down, but only a new press answers.
    @Test func heldSkipTurnsPagesButAnswersNothing() throws {
        var player = try RiddlePlayer(Self.hospital, row: Self.generatorRow)
        player.wait { $0.world.page != nil }
        player.holdSkip(pictures: 3)
        #expect(player.world.question != nil)
        player.holdSkip(pictures: 50)
        #expect(player.world.question?.rollout?.isComplete == true && !player.isOver)

        player.world.interact()
        player.world.skipCutscene()
        player.wait()
        #expect(player.isOver && player.changes.set.contains(Self.generatorFlag))
    }

    /// The button that cancels turns a page like the one that enters.
    @Test func cancelTurnsAPage() throws {
        var player = try RiddlePlayer(Self.hospital, row: Self.generatorRow)
        player.wait { $0.world.page != nil }
        player.decline()
        #expect(player.world.question == nil)
        player.decline()
        // The picture that turns the page draws no text.
        player.advance()
        #expect(player.world.question != nil)
    }

    /// The console reads the picture while the screen goes black, func_800D9C9C. SHR used to show it at once.
    @Test func panelOpensFromABlackScreen() throws {
        var player = try RiddlePlayer(Location(MapName(7, 1)), row: 57, flags: [487, 500])
        var wasBlack = false
        player.wait { player in
            wasBlack = wasBlack || player.world.blackOpacity == 1
            return player.world.picture != nil
        }
        #expect(wasBlack && player.world.picture != nil)
    }
}
