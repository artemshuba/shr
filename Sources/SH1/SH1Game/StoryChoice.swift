import SH1Assets

/// The answers under a question, as the screen shows them.
package struct StoryChoice: Equatable, Sendable {
    /// From top to bottom.
    package let answers: [String]
    /// The place of the chosen answer.
    package let selection: Int
    /// The color of the chosen answer. The others are white.
    package let color: TextColor
}
