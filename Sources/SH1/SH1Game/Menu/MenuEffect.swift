import SH1Assets

/// What a menu asks of the world.
enum MenuEffect: Sendable, Equatable {
    /// - Parameter balance: From -64 on the left to 64 on the right.
    case sound(StorySounds.Cue, balance: Int)
    /// SD_Call, which plays a sound as loud as it is.
    case call(StorySounds.Cue)
    case fade(BlackScreen.Fade)
    case setFlag(Int)
    /// The menu is over, and the picture is black.
    case leave
}
