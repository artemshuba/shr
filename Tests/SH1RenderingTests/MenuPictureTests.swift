import SH1Assets
import SH1TestSupport
import Testing
@testable import SH1Game
@testable import SH1Rendering

/// Pixels of PAL SLES-01514 with the same screens open, Harry in the café and 0:00:33 on the clock. The checkpoints lie
/// at the edges of letters and lines, where a shift by one pixel would show.
@Suite(.needsDisc) @MainActor
struct MenuPictureTests {
    private struct Checkpoint {
        let x, y: Int
        let color: SIMD3<Int>

        init(_ x: Int, _ y: Int, _ color: SIMD3<Int>) {
            self.x = x
            self.y = y
            self.color = color
        }
    }

    /// The original has 32 levels of every color. A mix of two colors is off by one of them, or by two in a glow.
    private static let tolerance = 20

    private static func compare(
        _ checkpoints: [Checkpoint], rows: Int, _ name: String, paint: (inout ScreenCanvas) -> Void
    ) {
        var canvas = ScreenCanvas(rows: rows, scale: .one)
        paint(&canvas)
        for point in checkpoints {
            let pixel = canvas.pixels[point.y * canvas.width + point.x]
            let color = SIMD3(Int(pixel.x), Int(pixel.y), Int(pixel.z)), difference = color &- point.color
            let isClose = max(difference.max(), -difference.min()) <= tolerance
            #expect(isClose, "\(name) at \(point.x), \(point.y): \(color) for \(point.color)")
        }
    }

    /// The sign before a number is one picture of the font, and the number stands beside it.
    @Test func signBeforeANumberIsOneLetter() throws {
        let font = MenuFont(try TitleAssets(TestDisc.library()).font), place = SIMD2(200, 100)
        var canvas = ScreenCanvas(rows: 224, scale: .one)
        font.drawTimes(at: place, on: &canvas)
        let columns = canvas.pixels.indices.filter { canvas.pixels[$0].x > 0 }.map { $0 % canvas.width }
        let first = try #require(columns.min()), last = try #require(columns.max())
        #expect(first >= place.x && last < place.x + GlyphMetrics.width, "\(first)...\(last)")
    }

    /// The chip leaves out the last column and the last row of every mark, which ends a word too early.
    @Test func finePaperMapShowsWholeMarks() throws {
        let assets = try #require(try TestDisc.map(.cafe).menus), page = PaperMap.oldTown.rawValue
        let sheet = ScreenCanvas.Texture(try #require(assets.marks(on: page)))
        let view = PaperMapScreen(
            page: page, harry: nil, owned: [page], tables: assets.paperMaps, isFromInventory: false
        ).view
        let marks = assets.paperMaps.marks(on: page), scale = SIMD2(4, 2)
        #expect(marks.count > 5)
        for mark in marks {
            var canvas = ScreenCanvas(rows: MapPainter.rows, scale: scale)
            canvas.fill([-160, -240], [160, 240], SIMD3(repeating: 255))
            MapPainter.paint([mark], ink: sheet, view: view, on: &canvas)
            let drawn = canvas.pixels.reduce(0) { $0 + 255 - Int($1.y) }

            let whole = sheet[mark.origin, mark.size &+ 1].pixels.reduce(0) { $0 + Int($1.y) }
            let part = Double(view.scale) / 4096, expected = Double(whole * scale.x * scale.y) / (part * part)
            #expect(abs(Double(drawn) / expected - 1) < 0.02, "\(mark): \(drawn) for \(expected)")
        }
    }

    @Test func paperMap() throws {
        let assets = try #require(try TestDisc.map(.cafe).menus), page = PaperMap.oldTown.rawValue
        let harry = PaperMapPlace(
            on: page, current: page, in: Location.cafe.name, at: [8643, 1_117_307], heading: 30,
            tables: assets.paperMaps)
        var screen = PaperMapScreen(
            page: page, harry: harry, owned: [page], tables: assets.paperMaps, isFromInventory: false)
        var pad = MenuPad()
        func hold(_ buttons: Set<MenuButton>, _ pictures: Int) {
            for _ in 0..<pictures {
                pad.update(buttons)
                screen.tick(pad, screen: .clear)
            }
        }

        let painter = MapPainter(assets)
        hold([], 90)
        Self.compare(
            [
                .init(189, 413, [139, 180, 172]), .init(32, 467, [180, 197, 172]), .init(106, 463, [189, 189, 189]),
                .init(218, 90, [189, 172, 164]), .init(39, 175, [139, 164, 164]), .init(306, 7, [180, 197, 172]),
                .init(311, 353, [222, 222, 222]), .init(162, 252, [172, 139, 65]), .init(212, 15, [115, 156, 90]),
            ], rows: MapPainter.rows, "map"
        ) { painter.paint(screen, marks: screen.marks, on: &$0) }

        hold([.enter], 6)
        hold([], 66)
        Self.compare(
            [
                .init(164, 253, [205, 189, 172]), .init(196, 82, [139, 156, 156]), .init(168, 251, [139, 131, 123]),
                .init(46, 374, [164, 131, 65]), .init(98, 118, [189, 189, 189]), .init(286, 24, [213, 213, 213]),
                .init(157, 285, [139, 106, 106]), .init(68, 343, [16, 24, 16]), .init(251, 278, [123, 115, 115]),
            ], rows: MapPainter.rows, "closer"
        ) { painter.paint(screen, marks: screen.marks, on: &$0) }

        hold([.right], 40)
        hold([], 5)
        Self.compare(
            [
                .init(24, 131, [164, 164, 164]), .init(256, 143, [106, 172, 205]), .init(150, 279, [115, 189, 123]),
                .init(7, 361, [57, 57, 57]), .init(287, 461, [57, 82, 98]), .init(260, 175, [32, 41, 32]),
                // Red ink of a mark.
                .init(100, 217, [213, 0, 0]),
            ], rows: MapPainter.rows, "to the right"
        ) { painter.paint(screen, marks: screen.marks, on: &$0) }
    }

    @Test func listOfSaves() throws {
        let assets = try #require(try TestDisc.map(.cafe).menus)
        var story = StorySave(
            flags: [], position: .zero, yaw: 0, belongings: Belongings(), condition: StoryCondition())
        story.playTime = 33
        var screen = SaveScreen(.save(SaveRecord(story, in: Location.cafe.name, at: 1)), card: SaveCard())
        var pad = MenuPad()
        func hold(_ buttons: Set<MenuButton>, _ pictures: Int) {
            for _ in 0..<pictures {
                pad.update(buttons)
                screen.tick(pad, screen: .clear)
            }
        }

        let painter = SavePainter(
            assets.saveTexts, background: assets.saveBackground, font: MenuFont(assets.font))
        hold([], 240)
        hold([.enter], 6)
        hold([], 310)
        Self.compare(
            [
                .init(88, 23, [41, 41, 32]), .init(200, 196, [106, 57, 57]), .init(42, 77, [32, 164, 32]),
                .init(156, 44, [24, 115, 8]), .init(264, 80, [16, 8, 8]), .init(74, 212, [16, 16, 16]),
                .init(196, 122, [255, 0, 0]), .init(73, 188, [106, 90, 82]), .init(65, 27, [8, 8, 8]),
            ], rows: SavePainter.rows, "saves"
        ) { painter.paint(screen, on: &$0) }

        hold([.enter], 6)
        hold([], 30)
        Self.compare(
            [
                .init(198, 96, [16, 16, 16]), .init(203, 102, [131, 115, 106]), .init(75, 191, [16, 16, 16]),
                .init(38, 30, [41, 98, 32]), .init(101, 57, [90, 57, 49]), .init(244, 124, [98, 16, 8]),
                .init(87, 24, [172, 172, 172]), .init(62, 77, [32, 164, 32]),
            ], rows: SavePainter.rows, "question"
        ) { painter.paint(screen, on: &$0) }
    }

    /// The same shapes with more pixels: the words stay in their places.
    @Test func finePictureKeepsItsPlaces() throws {
        let assets = try #require(try TestDisc.map(.cafe).menus)
        var context = InventoryContext()
        context.letters = assets.letters
        var screen = InventoryScreen(
            Inventory([.healthDrink: 2, .handgun: 15], equipped: .handgun, map: Location.cafe.name.id), selected: 0,
            health: 100 * 4096, healing: 0, isFlashlightOn: true, isRadioOn: false, context: context)
        var random = CombatRandom(), pad = MenuPad()
        for _ in 0..<200 {
            pad.update([])
            screen.tick(pad, screen: .clear, random: &random)
        }

        let items = MenuItemPainter { assets.model(of: $0) }, fine = SIMD2(4, 2)
        let painter = InventoryPainter(assets, font: MenuFont(assets.font), items: items)
        var canvases = [ScreenCanvas(rows: InventoryPainter.rows, scale: .one)]
        canvases.append(ScreenCanvas(rows: InventoryPainter.rows, scale: fine))
        for index in canvases.indices { painter.paint(screen, on: &canvases[index]) }

        // The average light of every 40 by 40 pixels of the original.
        let side = 40, coarse = canvases[0], large = canvases[1]
        for top in stride(from: 0, to: coarse.height, by: side) {
            for left in stride(from: 0, to: coarse.width, by: side) {
                func light(_ canvas: ScreenCanvas, _ scale: SIMD2<Int>) -> Float {
                    var sum = 0
                    for y in top * scale.y..<(top + side) * scale.y {
                        for x in left * scale.x..<(left + side) * scale.x {
                            let pixel = canvas.pixels[y * canvas.width + x]
                            sum += Int(pixel.x) + Int(pixel.y) + Int(pixel.z)
                        }
                    }
                    return Float(sum) / Float(3 * side * side * scale.x * scale.y)
                }

                let difference = abs(light(coarse, .one) - light(large, fine))
                #expect(difference < 6, "\(left), \(top)")
            }
        }
    }

    /// The can of the results after 200 pictures, whose lower end shows how far the console stretches the things.
    @Test func thingsOfTheResults() throws {
        let assets = try #require(try TestDisc.map(.cafe).menus), playthrough = Playthrough()
        let ending = GameResult.Ending.goodPlus.rawValue
        let result = GameResult(
            playthrough, ending: ending, saves: 0, seconds: 0, seenEndings: 0, hasBlaster: false)
        var screen = ResultsScreen(
            result, nextGame: NextGame.save(after: playthrough, flags: [], endings: 0, beam: result.beam))
        for _ in 0..<200 { screen.tick(MenuPad(), screen: .clear) }

        let painter = ResultsPainter(
            assets, font: MenuFont(assets.font), items: MenuItemPainter { assets.model(of: $0) })
        Self.compare(
            [
                .init(170, 84, [82, 0, 0]), .init(164, 90, [131, 0, 0]), .init(158, 126, [156, 0, 0]),
                .init(150, 141, [164, 16, 0]), .init(154, 162, [115, 0, 0]), .init(142, 164, [115, 0, 0]),
                .init(142, 170, [0, 0, 0]),
            ], rows: InventoryPainter.rows, "results"
        ) { painter.paint(screen, on: &$0) }
    }

    /// The checkpoints are at the shapes that the program gives numbers.
    @Test func resultsAndTheQuestion() throws {
        let assets = try #require(try TestDisc.map(.cafe).menus)
        var playthrough = Playthrough(
            way: WalkedWay(walked: 12_045, ran: 31_007),
            fights: FightCount(
                shots: 100, close: 25, middle: 30, long: 15, shootingKills: 142, fightingKills: 63),
            items: 121, specialItems: 1)
        playthrough.finish(with: GameResult.Ending.good.rawValue)
        let result = GameResult(
            playthrough, ending: GameResult.Ending.good.rawValue, saves: 12, seconds: 14_707, seenEndings: 0b1111,
            hasBlaster: true)
        var screen = ResultsScreen(
            result, nextGame: NextGame.save(after: playthrough, flags: [], endings: 0b1111, beam: result.beam))
        let painter = ResultsPainter(
            assets, font: MenuFont(assets.font), items: MenuItemPainter { assets.model(of: $0) })

        var results = ScreenCanvas(rows: InventoryPainter.rows, scale: .one)
        painter.paint(screen, on: &results)
        func pixel(_ canvas: ScreenCanvas, _ x: Int, _ y: Int) -> SIMD4<UInt8> {
            canvas.pixels[y * canvas.width + x]
        }
        // The bar behind the title is brightest in its middle.
        #expect(pixel(results, 225, 49).z > 150 && pixel(results, 225, 44).z < 40 && pixel(results, 227, 49).z == 0)

        for _ in 0..<2 {
            var pad = MenuPad()
            pad.update([.enter])
            screen.tick(pad, screen: .clear)
        }
        #expect(screen.saves == true)
        var question = ScreenCanvas(rows: InventoryPainter.rows, scale: .one)
        painter.paint(screen, on: &question)
        #expect(pixel(question, 56, 200) == [96, 96, 255, 255] && pixel(question, 60, 200) == [32, 32, 255, 255])
        #expect(pixel(question, 84, 255) == [96, 96, 255, 255] && pixel(question, 186, 255) == [0, 0, 0, 255])
        // The first letter of the question is tall. Its eleven rows begin 40 half lines above the middle.
        let letterRows = (185..<245).filter { row in (91..<99).contains { pixel(question, $0, row).x > 120 } }
        #expect(letterRows.first.map { (200...204).contains($0) } == true)
        #expect(letterRows.last.map { (220...222).contains($0) } == true)
    }
}
