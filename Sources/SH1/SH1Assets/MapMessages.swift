import Foundation

/// The message table of a map.
///
/// SHR reads everything else of a map from the English overlay. Three maps have more or fewer pages in another
/// language, which moves the numbers of all that follows, so ``subscript(_:)`` finds a message by its English number.
struct MapMessages {
    /// The first messages are the same in all maps, and have the same numbers in all languages.
    private static let commonCount = 15
    /// More bytes than any message has.
    private static let longestMessage = 512
    private static let tableOffset = 0x34
    /// The Spanish MAP1_S03 has a page of nothing but codes, which no other language has and nothing shows.
    private static let strayPage = "{C3}{E}"

    private let overlay: Data
    /// Where the English messages stand, from the first one that is not common. Empty for the same numbers.
    private let numbers: [Int]

    /// The messages under their own numbers.
    init(_ overlay: Data) {
        self.overlay = overlay
        numbers = []
    }

    /// The messages of one language under the numbers of another.
    init(_ overlay: Data, numberedAs english: Data) throws {
        let own = Self(overlay).groups, others = Self(english).groups
        guard own.count == others.count else { throw FormatError("The languages of a map have different messages.") }

        self.overlay = overlay
        numbers = zip(others, own).flatMap { other, own in
            other.indices.map { own.lowerBound + min($0 - other.lowerBound, own.count - 1) }
        }
    }

    /// The place of a message in this table. The pages of a message follow each other from there.
    subscript(_ id: Int) -> Int {
        let place = id - Self.commonCount
        return numbers.indices.contains(place) ? numbers[place] : id
    }

    /// - Parameter place: What the subscript answers, or a page after it.
    /// - Returns: The text with its codes.
    func text(at place: Int) throws -> String {
        // SLES-01514 stores absolute PS1 addresses in the message table of a map.
        let base = MapEvent.overlayBase
        try overlay.check(Self.tableOffset, 4)
        let table = overlay.u32(Self.tableOffset) - base
        try overlay.check(table, (place + 1) * 4)
        let offset = overlay.u32(table + place * 4) - base
        try overlay.check(offset, 1)
        let bytes = overlay[(overlay.startIndex + offset)...].prefix(Self.longestMessage)
        guard let end = bytes.firstIndex(of: 0) else { throw FormatError("Invalid map message.") }

        return String(consoleBytes: bytes[..<end])
    }

    /// The pages that belong together, after the common messages. A group ends with `{E}` or a question.
    private var groups: [Range<Int>] {
        var groups = [Range<Int>](), start = Self.commonCount, place = start
        while let text = try? text(at: place) {
            place += 1
            let isQuestion = text.contains("{S"), isLast = text.contains("{E}")
            guard isQuestion || isLast else { continue }

            if text != Self.strayPage || place - start > 1 { groups.append(start..<place) }
            start = place
        }
        return groups
    }
}
