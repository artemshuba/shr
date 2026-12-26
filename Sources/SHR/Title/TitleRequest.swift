import SH1Game

/// What the screens before the first map ask of the host.
enum TitleRequest {
    /// A new game follows after its movie, so the host can load it in the meantime.
    case prepare(CombatDifficulty)
    /// The movie is over.
    case start(CombatDifficulty)
    case load(SaveRecord)
    case openSettings
}
