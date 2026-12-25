import Foundation

/// A question of the map messages that Harry answers with yes or no.
package struct StoryPrompt: Sendable {
    package let text: String
    /// One for every character of the text.
    package let colors: [TextColor]

    /// Asks with the two answers at the lower left.
    private static let yesOrNo = 4

    /// - Parameter id: The index of a message that ends with a choice.
    init(_ id: Int, in overlay: Data) throws {
        let message = try MarkedText(StoryMessage.raw(id, in: overlay))
        // The pictures behind a text of half the height have twice the lines, which makes it look as always.
        guard message.codes.contains(.question(Self.yesOrNo)), !message.text.isEmpty else {
            throw FormatError("Message \(id) is not a question.")
        }

        text = message.text
        colors = message.colors
    }

    /// The words for yes and no.
    static func answers(in overlay: Data) throws -> [String] {
        try [0, 1].map { try StoryMessage.raw($0, in: overlay).trimmingCharacters(in: .whitespaces) }
    }
}
