/// What the screen shows after Harry's death.
package enum GameOverPicture: Equatable, Sendable {
    case words
    /// The place of the hint among those of the disc.
    case tip(Int)
}
