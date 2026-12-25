import SH1Assets

/// The end of the game, after the last movie.
extension World {
    /// The card remembers the ending, and the game is back at its beginning.
    ///
    /// - Parameter ending: The bit of the ending in `e_GameEndingFlags`.
    mutating func finishGame(_ ending: Int) {
        var card = saveCard
        card.keep(endings: ending)
        saveCard = card
        savedCard = card
        screen = .black
        departure = nil
        nextLocation = .opening
    }
}
