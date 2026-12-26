import SH1Game

/// What the screens before the first map ask of the host.
enum TitleRequest {
    /// A new game follows after its movie, so the host can load it in the meantime.
    case prepare(CombatDifficulty)
    /// The movie is over.
    case start(CombatDifficulty)
    case load(SaveRecord)
    /// The player has changed something in the options.
    case keepOptions(GameOptions)
    /// The player has chosen something on a page of the host.
    case change(SettingsRequest)
    /// Nobody touches the menu. The demo loads behind it, by the number of its files.
    case prepareDemo(Int)
    /// The player has touched the menu again.
    case dropDemo
}
