import SH1Assets

/// The answers under a question, as the screen shows them.
package struct StoryChoice: Equatable, Sendable {
    /// Where the first answer starts, in rows of the original's picture.
    private static let row = 98, ownRow = 96

    /// From top to bottom.
    package let answers: [String]
    /// The place of the chosen answer.
    package let selection: Int
    /// The color of the chosen answer. The others are white.
    package let color: TextColor
    /// The row that the first answer starts in.
    package let row: Int

    /// - Parameter usual: The words for yes and no.
    init?(_ question: PromptReader, usual: [String]?) {
        guard let color = question.choiceColor, let answers = question.prompt.answers ?? usual else { return nil }

        self.answers = answers
        self.color = color
        selection = question.selection.rawValue
        row = question.prompt.answers == nil ? Self.row : Self.ownRow
    }
}
