/// INCUBUS_ANIM_INFOS pairs that play in the fight and in the scene after it. The first one belongs to the story.
package enum IncubusMotion: Int, CaseIterable, Sendable {
    /// Writhes and comes to rest.
    case dies = 2
    /// Beats its wings.
    case flies = 3
    /// Keeps the last pose of ``dies``.
    case rests = 4
}
