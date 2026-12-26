import SH1Assets

/// How much of a page Gfx_MapMsg_Draw shows. The European version types 60 characters per second.
struct TextRollout: Sendable {
    private static let charactersPerSecond = 60
    /// MAP_MESSAGE_DISPLAY_ALL_LENGTH.
    private static let wholePage = 400

    /// Characters that take a place in the count. Spaces and line breaks do not.
    private let count: Int
    private var elapsed = 0

    /// How many characters show. The first one comes with the page.
    private(set) var length = 1
    /// The page stands complete. A press now turns it, while an earlier one only completes it.
    var isComplete: Bool { length > count }

    init(_ text: String) {
        count = text.consoleBytes.count { !Self.isBlank($0) }
    }

    static func isBlank(_ character: UInt8) -> Bool {
        [UInt8(ascii: "\n"), UInt8(ascii: " "), UInt8(ascii: "_")].contains(character)
    }

    mutating func advance(raw: Int) {
        elapsed += raw
        guard length < Self.wholePage else { return }

        length = min(Self.wholePage, max(1, elapsed * Self.charactersPerSecond / 4096))
    }

    mutating func complete() { length = Self.wholePage }
}
