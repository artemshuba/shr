import Foundation

/// A page of the map messages in any map.
package struct StoryPage: Sendable, Equatable {
    package let text: String
    /// One for every character of the text.
    package let colors: [TextColor]
    /// Whether every line stands in the middle, instead of the longest one alone.
    package let isCentered: Bool
    /// Seconds after which the page turns on its own. Nil for one that waits for a button.
    package let duration: Double?
    /// Whether a press can turn the page.
    package let isSkippable: Bool
    /// Whether one voice belongs to this page and those after it.
    package let sharesVoice: Bool
    /// Whether the last page of its message.
    package let endsGroup: Bool

    /// A white page with every line in the middle, which waits for a button.
    package init(_ text: String) {
        self.text = text
        colors = Array(repeating: .white, count: text.utf8.count)
        isCentered = true
        duration = nil
        isSkippable = true
        sharesVoice = false
        endsGroup = false
    }

    /// - Parameter id: The index of a message without a question.
    init(_ id: Int, in overlay: Data) throws {
        let message = try MarkedText(StoryMessage.raw(id, in: overlay))
        var isCentered = false, duration: Double?, timing: MarkedText.Timing?, endsGroup = false
        for code in message.codes {
            switch code {
            case .middle: isCentered = true
            case .timer(let seconds, let kind): (duration, timing) = (seconds, kind)
            case .end: endsGroup = true
            // Sizes and places that the renderer gives every page.
            case .halfHeight, .line, .all: break
            case .question: throw FormatError("Message \(id) is a question.")
            }
        }

        text = message.text
        colors = message.colors
        self.isCentered = isCentered
        self.duration = duration
        isSkippable = timing == nil || timing == .skippable
        sharesVoice = timing == .stream
        self.endsGroup = endsGroup
    }

    /// The pages of a message, up to the one that ends it.
    static func group(from id: Int, in overlay: Data) throws -> [Self] {
        /// More than any message has.
        let longest = 16
        var pages = [Self]()
        while pages.count < longest {
            let page = try Self(id + pages.count, in: overlay)
            pages.append(page)
            if page.endsGroup { return pages }
        }
        throw FormatError("Unterminated message \(id).")
    }
}
