import Foundation
import SH1TestSupport
import Testing
@testable import SH1Assets

struct TextLanguageTests {
    @Test func consoleTextKeepsOneByteForEachLetter() {
        let bytes: [UInt8] = [0x4d, 0xfc, 0x64, 0x65, 0x9c, 0xbf]
        let text = String(consoleBytes: bytes)
        #expect(text.count == bytes.count && Array(text.consoleBytes) == bytes)
    }

    /// The overlays of all languages have the same events, so the numbers of their messages tell where each one went.
    @Test(.needsDisc, arguments: TextLanguage.allCases.filter { $0 != .english })
    func messagesKeepTheirPlaces(in language: TextLanguage) throws {
        let library = try TestDisc.library()
        var moved = Set<String>()
        for map in MapName.all {
            let english = try library.file(map.file), own = try library.file(language.file(of: map))
            let texts = try MapMessages(own, numberedAs: english)
            let events = try MapEvent.decode(english), others = try MapEvent.decode(own)
            #expect(events.count == others.count, "\(map)")
            for (event, other) in zip(events, others) {
                guard case .message(let number) = event.target, case .message(let place) = other.target else {
                    continue
                }

                #expect(texts[number] == place, "\(map) \(number)")
                #expect(throws: Never.self) { try texts.text(at: texts[number]) }
                if number != place { moved.insert("\(map.chapter)\(map.section)") }
            }
        }

        // Only these maps have other pages than in English.
        let expected: Set<String> =
            switch language {
            case .spanish: ["13"]
            case .italian: ["11", "52"]
            default: ["11"]
            }
        #expect(moved == expected)
    }

    @Test(.needsDisc, arguments: TextLanguage.allCases)
    func mapSpeaksTheLanguage(_ language: TextLanguage) throws {
        let library = try TestDisc.library()
        let map = try library.map(.cafe, language: language), english = try library.map(.cafe)
        let menus = try #require(map.menus), others = try #require(english.menus)
        // Item 64, which the game never gives, has no Spanish text.
        let unused = StoryItem(rawValue: 64)
        #expect(Set(menus.texts.keys).union([unused]) == Set(others.texts.keys))
        #expect((menus.texts.mapValues(\.name) == others.texts.mapValues(\.name)) == (language == .english))
        #expect((menus[.tooDarkForMap] == others[.tooDarkForMap]) == (language == .english))
        #expect(menus[.equipment] == others[.equipment])
        #expect(try library.tips(in: language).count == library.tips(in: .english).count)
    }
}
