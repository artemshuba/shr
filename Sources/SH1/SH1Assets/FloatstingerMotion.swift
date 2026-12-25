/// FLOATSTINGER_ANIM_INFOS pairs that the moth plays in its fight. The other pairs belong to scenes, or to states that
/// nothing starts.
package enum FloatstingerMotion: Int, CaseIterable, Sendable {
    /// Swings the tail under the body and stings.
    case sting = 1
    /// Comes to rest after the fall.
    case settle = 3
    /// Folds up and sinks to the floor.
    case fall = 5
    case hover = 9
    /// Lies still.
    case still = 11
    /// The keys of the sting, with the acid at their end.
    case spit = 12
}
