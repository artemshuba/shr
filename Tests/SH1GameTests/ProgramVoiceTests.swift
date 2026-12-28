import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The voices of the scenes that run the code of their map, in the order in which they reach the disc.
@Suite(.needsDisc)
struct ProgramVoiceTests {
    private static let otherSchool = Location(MapName(1, 6)), sewer = Location(MapName(3, 3))

    /// Gfx_MapMsg_WidthsCompute: a page marked with {J2} keeps the voice that is on, whether it is the only page with
    /// words or one of many. Every other page asks for the next voice of its scene.
    @Test(arguments: [(otherSchool, 2, [4165, 4168]), (sewer, 21, [4659])])
    func pagesKeepTheirVoice(_ location: Location, row: Int, voices: [Int]) throws {
        var player = try RiddlePlayer(location, row: row), heard = [Int]()
        player.wait { player in
            if let voice = player.world.voiceCommand { heard.append(voice) }
            return player.isOver
        }
        #expect(player.isOver)
        #expect(heard == voices)
    }
}
