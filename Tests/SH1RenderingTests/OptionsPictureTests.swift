import SH1Assets
import SH1TestSupport
import Testing
@testable import SH1Game
@testable import SH1Rendering

/// Pixels of the options of PAL SLES-01514, at the edges of letters, lines and symbols, where a shift by one pixel would
/// show. The arrows beside a value change their color all the time, so none of the points is on them.
@Suite(.needsDisc) @MainActor
struct OptionsPictureTests {
    private struct Checkpoint {
        let x, y: Int
        let color: SIMD3<Int>

        init(_ x: Int, _ y: Int, _ color: SIMD3<Int>) {
            self.x = x
            self.y = y
            self.color = color
        }
    }

    /// The original has 32 levels of every color and mixes them pixel by pixel in the portrait and the squares.
    private static let tolerance = 12

    private let painter: OptionsPainter

    init() throws { painter = OptionsPainter(try OptionAssets(TestDisc.library())) }

    /// Holds a button for one picture, and waits until the next page shows.
    private func press(_ button: MenuButton, on screen: inout OptionsScreen) {
        var pad = MenuPad()
        pad.update([button])
        screen.tick(pad, screen: .clear)
        for _ in 0..<10 { screen.tick(MenuPad(), screen: .black) }
    }

    private func compare(_ screen: OptionsScreen, _ checkpoints: [Checkpoint], _ name: String) throws {
        let picture = painter.picture(of: screen, isFine: false)
        for point in checkpoints {
            let place = (point.y * picture.width + point.x) * 4
            let color = SIMD3((0..<3).map { Int(picture.rgba[place + $0]) }), difference = color &- point.color
            let isClose = max(difference.max(), -difference.min()) <= Self.tolerance
            #expect(isClose, "\(name) at \(point.x), \(point.y): \(color) for \(point.color)")
        }
    }

    private func opened() -> OptionsScreen {
        var screen = OptionsScreen(GameOptions(), pages: [], from: .title)
        for _ in 0..<10 { screen.tick(MenuPad(), screen: .clear) }
        return screen
    }

    @Test func mainOptions() throws {
        var screen = opened()
        try compare(
            screen,
            [
                .init(198, 45, [205, 205, 205]), .init(148, 85, [255, 255, 255]), .init(70, 91, [172, 172, 172]),
                .init(134, 97, [115, 74, 41]), .init(94, 138, [189, 189, 189]), .init(214, 167, [123, 98, 65]),
                .init(248, 196, [164, 164, 164]), .init(87, 218, [189, 189, 189]),
            ], "first line")

        for _ in 0..<4 { press(.down, on: &screen) }
        try compare(
            screen,
            [
                .init(87, 68, [238, 238, 238]), .init(143, 108, [156, 123, 90]), .init(46, 124, [131, 123, 106]),
                .init(219, 155, [172, 172, 172]), .init(92, 195, [222, 222, 222]), .init(141, 199, [106, 65, 24]),
                .init(73, 216, [222, 222, 222]), .init(242, 243, [148, 90, 32]),
            ], "vibration")

        for _ in 0..<5 { press(.down, on: &screen) }
        try compare(
            screen,
            [
                .init(76, 85, [255, 255, 255]), .init(177, 91, [172, 172, 172]), .init(208, 101, [255, 255, 255]),
                .init(125, 107, [172, 172, 172]), .init(155, 120, [98, 74, 49]), .init(100, 153, [205, 205, 205]),
                .init(254, 197, [164, 164, 164]), .init(123, 203, [172, 172, 172]),
            ], "language")
    }

    @Test func extraOptions() throws {
        var screen = opened()
        press(.leftShoulder, on: &screen)
        try compare(
            screen,
            [
                .init(99, 39, [222, 222, 222]), .init(179, 94, [164, 131, 74]), .init(79, 94, [172, 164, 148]),
                .init(103, 102, [255, 255, 255]), .init(134, 103, [230, 172, 115]), .init(120, 151, [238, 238, 238]),
                .init(248, 189, [164, 131, 90]), .init(244, 213, [238, 172, 106]),
            ], "weapon control")

        press(.down, on: &screen)
        try compare(
            screen,
            [
                .init(142, 47, [172, 172, 172]), .init(174, 88, [222, 222, 222]), .init(43, 110, [172, 172, 172]),
                .init(116, 112, [172, 172, 172]), .init(223, 116, [98, 82, 65]), .init(149, 119, [172, 131, 90]),
                .init(102, 137, [205, 205, 205]), .init(154, 152, [222, 222, 222]),
            ], "blood color")
    }

    @Test func brightnessAndController() throws {
        var screen = opened()
        press(.down, on: &screen)
        press(.enter, on: &screen)
        try compare(
            screen,
            [
                .init(107, 49, [189, 189, 189]), .init(79, 54, [255, 255, 255]), .init(264, 57, [205, 205, 205]),
                .init(215, 59, [172, 172, 172]), .init(42, 66, [205, 205, 205]), .init(145, 68, [238, 238, 238]),
                .init(95, 75, [172, 172, 172]), .init(94, 229, [238, 238, 238]),
            ], "brightness")

        press(.enter, on: &screen)
        press(.down, on: &screen)
        press(.enter, on: &screen)
        try compare(
            screen,
            [
                .init(79, 68, [189, 189, 189]), .init(142, 88, [255, 255, 255]), .init(116, 88, [255, 255, 255]),
                .init(59, 108, [189, 189, 189]), .init(152, 128, [131, 131, 139]), .init(98, 152, [255, 255, 255]),
                .init(117, 194, [255, 255, 255]), .init(97, 212, [255, 255, 255]),
            ], "controller")
    }

    /// Long titles push the values aside, and the arrows stay in the picture.
    @Test func ownPagesHaveRoom() throws {
        let page = SettingsPage(
            "mods", title: "Mods",
            entries: [
                .toggle("wind", "Wind", isOn: false), .toggle("fire", "Muzzle Flash &  Smoke", isOn: true),
                .init("disc", "Open Disc Image", .action),
                .toggle("sky", "Sky", isOn: false, isEnabled: false, note: "Needs light."),
            ])
        let list = painter.list
        let rows = list.rows(of: page), titleStart = 64, middle = 160
        #expect(rows[2].value == nil && rows[2].arrows == nil)
        #expect(rows[3].value != nil && rows[3].arrows == nil)
        for row in rows.prefix(2) {
            let arrows = try #require(row.arrows), value = try #require(row.value)
            #expect(titleStart + list.font.width(of: row.title) <= middle + arrows.left)
            #expect(value.x >= middle + arrows.left && arrows.right < middle)
        }
    }
}
