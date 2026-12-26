import SH1Assets
import SH1Game

/// What a location asks of the host.
enum LocationRequest {
    /// The story goes on in another location, with what Harry takes there. The picture is black by then.
    case leave(Location, StorySave?)
    /// The card with the saved games has changed.
    case save(SaveCard)
    /// The player has chosen a saved game. The picture is black.
    case load(SaveRecord)
    /// Harry is dead, and the main menu follows. The picture is black.
    case endGame
    /// "Option" in the inventory.
    case openSettings
}
