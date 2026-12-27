import Foundation

/// A question of the map messages.
package struct StoryPrompt: Sendable {
    package let text: String
    /// One for every character of the text.
    package let colors: [TextColor]
    /// The answers from top to bottom. The last one stands for a player who wants none. Nil for yes and no.
    package let answers: [String]?

    /// `MapMsgReturnCode_YesOrNo`. A smaller code is the number of answers, which are the messages that follow.
    private static let yesOrNo = 4
    private static let choices = 2...3

    /// How many answers there are.
    package var count: Int { answers?.count ?? 2 }

    /// - Parameters:
    ///   - id: The index of a message that ends with a choice.
    ///   - pageCount: How many pages the message has before it.
    init(_ id: Int, after pageCount: Int = 0, in messages: MapMessages) throws {
        let place = messages[id] + pageCount, message = try MarkedText(messages.text(at: place))
        // The pictures behind a text of half the height have twice the lines, which makes it look as always.
        guard let kind = message.question, !message.text.isEmpty,
            kind == Self.yesOrNo || Self.choices.contains(kind)
        else {
            throw FormatError("Message \(id) is not a question.")
        }

        text = message.text
        colors = message.colors
        answers =
            kind == Self.yesOrNo
            ? nil : try (1...kind).map { try MarkedText(messages.text(at: place + $0)).text.trimmed }
    }

    /// The words for yes and no.
    static func answers(in messages: MapMessages) throws -> [String] {
        try [0, 1].map { try messages.text(at: $0).trimmed }
    }
}

extension String {
    fileprivate var trimmed: String { trimmingCharacters(in: .whitespaces) }
}
