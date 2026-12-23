/// How far the player can move the gameplay camera with the right stick or the mouse.
package enum LookStyle: String, CaseIterable, Sendable {
    /// Not at all. Only the look ahead changes the shot, as in the original.
    case original
    /// A glance to the side that returns on release, after the search view of Silent Hill 2.
    case limited
    /// Custom. A full orbit around Harry.
    case free
}
