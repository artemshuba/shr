/// LARVAL_STALKER_ANIM_INFOS pairs that a Larval Stalker ever plays.
///
/// The others belong to its grab, its wounds and its death. The code has them, but nothing in the game
/// can hurt it or make it attack.
package enum LarvalStalkerMotion: Int, CaseIterable, Sendable {
    /// Falls over its own feet and gets up.
    case trip = 6
    case idle = 10, walk
    /// The keys of the walk at the speed of its legs.
    case run
}
