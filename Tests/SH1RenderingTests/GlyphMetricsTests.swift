import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Rendering

struct GlyphMetricsTests {
    @Test func accentsStandOverTheirLetters() {
        let letters: [(accented: UInt8, bare: UInt8)] = [(0xc9, 0x45), (0xc4, 0x41), (0xd6, 0x4f), (0xdc, 0x55)]
        for letter in letters {
            let cell = GlyphMetrics.cell(of: letter.bare)
            #expect(GlyphMetrics.cell(of: letter.accented) == cell)
            #expect(GlyphMetrics.accent(of: letter.accented) != nil && GlyphMetrics.accent(of: letter.bare) == nil)
        }
        // The cedilla belongs to the picture of the letter, and small letters have pictures of their own.
        #expect(GlyphMetrics.accent(of: 0xc7) == nil && GlyphMetrics.accent(of: 0xe9) == nil)
    }

    /// The font of the disc has a picture for whatever the languages write.
    @Test(.needsDisc, arguments: TextLanguage.allCases)
    func fontCoversTheLanguage(_ language: TextLanguage) throws {
        let library = try TestDisc.library()
        var missing = Set<UInt8>()
        func check(_ text: String) {
            for byte in text.consoleBytes where byte > UInt8(ascii: " ") && GlyphMetrics.cell(of: byte) == nil {
                missing.insert(byte)
            }
        }

        for map in MapName.all {
            let texts = MapMessages(try library.file(language.file(of: map)))
            var place = 0
            while let text = try? texts.text(at: place) {
                check(try MarkedText(text).text)
                place += 1
            }
            #expect(place > 0)
        }
        for text in try ItemTexts(library.file(language.itemFile)).texts.values {
            check(text.name)
            check(text.description)
        }
        #expect(missing.isEmpty)
    }
}
