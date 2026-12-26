import SH1TestSupport
import Testing
@testable import SH1Assets

/// What the main menu takes from SLES-01514.
@Suite(.needsDisc)
struct TitleAssetsTests {
    @Test func words() throws {
        let assets = try TitleAssets(TestDisc.library())
        let words = TitleWord.allCases.map { assets[$0] }
        #expect(words == ["LOAD", "CONTINUE", "START", "OPTION", "EASY", "NORMAL", "HARD"])
    }

    @Test func pictures() throws {
        let assets = try TitleAssets(TestDisc.library())
        let sizes = [assets.warning, assets.firstLogo, assets.secondLogo, assets.title].map { [$0.width, $0.height] }
        #expect(sizes == [[320, 240], [384, 384], [416, 160], [320, 96]])

        // The first and the last entries that differ, of D_800A96AC.
        let colors = assets.fogColors
        #expect(colors.count == 256 && colors[70] == .zero && colors[71] == [1, 1, 1] && colors[73] == [3, 4, 4])
        #expect(colors[255] == [176, 181, 194])
    }

    @Test func sounds() throws {
        let sounds = try TitleAssets(TestDisc.library()).sounds
        let buttons: [StorySounds.Cue] = [.choice, .declines, .accepts]
        #expect(buttons.allSatisfy { sounds.tones(of: $0).count == 1 && sounds[$0] != nil })

        // FIRST.VAB has a tone for each side.
        let start = sounds.tones(of: .startsGame)
        #expect(start.count == 2 && start[0].right == 0 && start[0].left > 0 && start[1].left < start[1].right)
        #expect(sounds.trim(of: .startsGame) == -30)
    }

    @Test func movies() throws {
        let assets = try TitleAssets(TestDisc.library()), opening = try assets.movie(.opening)
        #expect(opening.frames.count == 338 && opening.soundtrack != nil && opening.voices.isEmpty)
        let intro = try assets.movie(.intro)
        #expect(intro.frames.count == 2060 && intro.soundtrack != nil)
        #expect(throws: Never.self) { try MDEC.decode(#require(intro.frames.last)) }

        // The player who has seen the best ending gets another movie.
        let later = try assets.movie(.laterIntro)
        #expect(!later.frames.isEmpty && later.soundtrack != nil && later.frames != intro.frames)
    }
}
