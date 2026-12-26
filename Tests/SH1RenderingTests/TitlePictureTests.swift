import SH1Assets
import SH1TestSupport
import Testing
@testable import SH1Game
@testable import SH1Rendering

/// Pixels of PAL SLES-01514 as it starts, at the edges of letters and lines, where a shift by one pixel would show.
///
/// The fog in the main menu is random and adds a little light to the words. The name of the game is above it.
@Suite(.needsDisc) @MainActor
struct TitlePictureTests {
    private struct Checkpoint {
        let x, y: Int
        let color: SIMD3<Int>

        init(_ x: Int, _ y: Int, _ color: SIMD3<Int>) {
            self.x = x
            self.y = y
            self.color = color
        }
    }

    /// The original has 32 levels of every color. The fog over the words comes and goes by about four of them, which is
    /// little beside the 120 between a checkpoint and its neighbours.
    private static let tolerance = 8, fogTolerance = 32
    /// Pictures until the fog is as dense as in the running original.
    private static let settling = 260

    private let painter: TitlePainter

    init() throws { painter = TitlePainter(try TitleAssets(TestDisc.library())) }

    private func compare(
        _ page: FrontEnd.Page, _ checkpoints: [Checkpoint], _ name: String, tolerance: Int = tolerance
    ) throws {
        let picture = try #require(painter.picture(of: page, isFine: false))
        for point in checkpoints {
            let place = (point.y * picture.width + point.x) * 4
            let color = SIMD3((0..<3).map { Int(picture.rgba[place + $0]) }), difference = color &- point.color
            let isClose = max(difference.max(), -difference.min()) <= tolerance
            #expect(isClose, "\(name) at \(point.x), \(point.y): \(color) for \(point.color)")
        }
    }

    @Test func start() throws {
        try compare(
            .boot(.warning),
            [
                .init(133, 100, [0, 8, 41]), .init(227, 101, [238, 238, 238]), .init(203, 101, [172, 172, 172]),
                .init(106, 123, [189, 189, 189]), .init(204, 115, [189, 189, 189]), .init(196, 94, [156, 156, 156]),
            ], "warning")
        try compare(
            .boot(.firstLogo),
            [
                .init(352, 256, [255, 41, 57]), .init(425, 231, [255, 41, 57]), .init(322, 391, [65, 65, 65]),
                .init(447, 201, [255, 148, 98]), .init(212, 180, [255, 222, 205]), .init(429, 228, [255, 82, 98]),
            ], "first logo")
        try compare(
            .boot(.secondLogo),
            [
                .init(206, 195, [123, 123, 123]), .init(196, 181, [238, 238, 238]), .init(171, 246, [123, 123, 123]),
                .init(178, 199, [238, 238, 238]), .init(252, 199, [41, 41, 41]), .init(207, 194, [90, 90, 90]),
            ], "second logo")
    }

    @Test func mainMenu() throws {
        var screen = TitleScreen(TitleChoices(), saves: 0, hasAutosave: false)
        for _ in 0..<Self.settling { screen.tick(MenuPad(), screen: .clear) }
        try compare(
            .title(screen),
            [
                .init(130, 148, [98, 98, 98]), .init(240, 150, [57, 57, 57]), .init(107, 136, [172, 172, 172]),
                .init(257, 167, [230, 230, 230]), .init(67, 177, [230, 230, 230]), .init(241, 138, [115, 115, 115]),
                .init(178, 353, [197, 197, 197]), .init(143, 353, [197, 197, 197]), .init(130, 352, [230, 230, 230]),
                .init(148, 363, [180, 180, 180]), .init(192, 372, [197, 197, 197]), .init(156, 357, [255, 255, 255]),
            ], "menu", tolerance: Self.fogTolerance)

        var pad = MenuPad()
        pad.update([.enter])
        screen.tick(pad, screen: .clear)
        try compare(
            .title(screen),
            [
                .init(147, 381, [222, 230, 230]), .init(149, 377, [255, 255, 255]), .init(165, 342, [197, 197, 197]),
                .init(168, 352, [189, 189, 189]), .init(123, 363, [180, 180, 180]), .init(130, 363, [172, 180, 180]),
            ], "difficulties", tolerance: Self.fogTolerance)
    }

    /// The menu waits for its fog, and a movie has pictures of its own.
    @Test func pictureChangesWithTheFog() throws {
        var screen = TitleScreen(TitleChoices(), saves: 0, hasAutosave: false)
        var changes = [Bool]()
        for _ in 0..<7 {
            screen.tick(MenuPad(), screen: .clear)
            changes.append(painter.picture(of: .title(screen), isFine: false) != nil)
        }
        #expect(changes == [true, false, false, false, false, true, false])
        #expect(painter.picture(of: .movie(.intro), isFine: false) == nil)
    }
}
