import SH1TestSupport
import Testing
@testable import SH1Assets

struct StaffRollTests {
    /// Every letter is ten pixels wide, but for the codes that only move the next one.
    private static let widths = (0..<StaffText.codes).map { (33..<133).contains($0) ? 10 : 0 }

    @Test func lettersFollowEachOther() {
        var text = StaffText(widths: Self.widths)
        let glyphs = text.lay(out: Array("!+\n!".utf8))
        #expect(glyphs.map(\.place) == [[0, 0], [10, 0], [0, 24]])
        #expect(glyphs.map(\.corner) == [[0, 0], [0, 24], [0, 0]])
    }

    /// The code 208 measures the text up to the next code 208 or 216, and 240 goes back by half of it.
    @Test func aRuleCentresTheText() {
        var text = StaffText(widths: Self.widths)
        let glyphs = text.lay(out: [208, 240] + Array("!!!!".utf8) + [216])
        #expect(glyphs.map(\.place.x) == [-20, -10, 0, 10])
        #expect(text.widths[224] == 20 && text.widths[232] == 40 && text.widths[248] == -40)
    }

    @Test(.needsDisc) func theDiscHasAllTheNames() throws {
        let roll = try TestDisc.library().staffRoll()
        #expect(roll.lines.count == 400 && roll.endings.count == 6 && !roll.studio.isEmpty)
        #expect(roll.lines.contains { !$0.isEmpty })
        // Every line that has letters fits into the picture.
        let places = roll.lines.joined().map(\.place.x)
        #expect(places.allSatisfy { (-256..<256).contains($0) })
        // The songs of the endings are among the voices.
        #expect(roll.endings.dropFirst().allSatisfy { (0x1000..<0x1700).contains($0.song) && $0.start < $0.length })
    }
}
