/// What the modern controls change in Harry's own rules. The original timing and aim apply without it.
package struct ControlAssist: Equatable, Sendable {
    /// Walking and running change over at any point of the stride, instead of at the next footfall.
    package var promptGait = false
    /// Camera-relative movement gets away from the original's turning on the spot. Harry turns faster,
    /// the camera swings behind him slowly, and pulling back walks him backward. The stick also leads him
    /// with a weapon ready.
    package var steersFreely = false
    /// Aiming locks on to an enemy, and Harry keeps facing it.
    package var tracksTargets = false

    package init() {}
}
