import Foundation

/// A question of the map messages that Harry answers with yes or no.
package struct StoryPrompt: Sendable {
    package let text: String
    /// One for every character of the text.
    package let colors: [TextColor]

    /// Asks with the two answers at the lower left.
    private static let choiceCode = "S4"
    /// Text of half the height. The pictures behind it have twice the lines, which makes it look as always.
    private static let halfHeightCode = "H"

    /// - Parameter id: The index of a message that ends with a choice.
    init(_ id: Int, in overlay: Data) throws {
        var rest = try StoryMessage.raw(id, in: overlay).replacingOccurrences(of: "\t", with: "")[...]
        var text = "", colors = [TextColor](), color = TextColor.white, asks = false
        while let character = rest.popFirst() {
            guard character == "{" else {
                text.append(character)
                colors.append(color)
                continue
            }
            guard let end = rest.firstIndex(of: "}") else { throw FormatError("Unterminated code in message \(id).") }

            let code = String(rest[..<end])
            rest = rest[rest.index(after: end)...]
            switch code {
            case Self.halfHeightCode: break
            case Self.choiceCode: asks = true
            case _ where code.first == "C":
                guard let next = Int(code.dropFirst()).flatMap(TextColor.init) else {
                    throw FormatError("Unknown text color in message \(id).")
                }
                color = next
            default: throw FormatError("Unsupported control code in message \(id).")
            }
        }
        guard asks, !text.isEmpty else { throw FormatError("Message \(id) is not a question.") }

        self.text = text
        self.colors = colors
    }

    /// The words for yes and no.
    static func answers(in overlay: Data) throws -> [String] {
        try [0, 1].map { try StoryMessage.raw($0, in: overlay).trimmingCharacters(in: .whitespaces) }
    }
}
