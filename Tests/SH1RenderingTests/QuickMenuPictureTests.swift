import SH1Assets
import SH1TestSupport
import Testing
@testable import SH1Game
@testable import SH1Rendering

@Suite(.needsDisc)
struct QuickMenuPictureTests {
    private let painter: QuickMenuPainter

    init() throws { painter = QuickMenuPainter(font: try TitleAssets(TestDisc.library()).font) }

    /// The pane is dark everywhere, and what the player has chosen stands out.
    @Test func gameShowsThroughThePane() throws {
        let entries = [SettingsPage.Entry.toggle("one", "One", isOn: false), .toggle("two", "Two", isOn: false)]
        var menu = QuickMenu([QuickMenu.Section("All", entries)])
        let first = painter.picture(of: menu)
        let alphas = Set(stride(from: 3, to: first.rgba.count, by: 4).map { first.rgba[$0] })
        #expect(first.rgba.count == first.width * first.height * 4 && alphas.contains(200) && alphas.contains(255))
        #expect(alphas.allSatisfy { $0 >= 200 })
        for place in stride(from: 0, to: first.rgba.count, by: 4) where first.rgba[place] > first.rgba[place + 3] {
            Issue.record("A color is lighter than its alpha.")
            break
        }

        menu.move(by: 1)
        #expect(painter.picture(of: menu).rgba != first.rgba)
        menu.type("x")
        #expect(painter.picture(of: menu).rgba != first.rgba)
    }

    @Test func longListKeepsTheLineInSight() {
        let entries = (0..<60).map { SettingsPage.Entry("\($0)", "Entry \($0)", .action) }
        var menu = QuickMenu([QuickMenu.Section("All", entries)])
        let first = painter.picture(of: menu)
        menu.move(by: -1)
        let last = painter.picture(of: menu)
        #expect(first.rgba != last.rgba && first.width == last.width)
    }
}
