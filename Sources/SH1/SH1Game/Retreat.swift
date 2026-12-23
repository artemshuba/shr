import SHCore

/// Decides when a direction toward the camera makes Harry walk backward instead of turning
/// around. He keeps facing what he backs away from.
struct Retreat: Sendable {
    /// Angles in radians that a retreat needs to begin or to go on.
    private struct Limits {
        /// How far the direction points from the top of the screen.
        let direction: Float
        /// How far Harry faces away from where he goes.
        let turn: Float
    }

    private static let start = Limits(direction: 135 * .pi / 180, turn: 120 * .pi / 180)
    /// Wider, so that a wavering stick does not spin him around.
    private static let hold = Limits(direction: 110 * .pi / 180, turn: 90 * .pi / 180)

    /// Closer to Harry's side than this, a step would no longer lead away from a locked enemy.
    private static let away: Float = 140 * .pi / 180

    private var active = false

    /// `locked` tells that Harry's facing follows an enemy. When it runs past him, he goes on
    /// backing away from it, although the direction on screen has changed.
    mutating func update(_ heading: MoveHeading, direction: Float, facing: Float, locked: Bool) -> MoveHeading {
        let limits = active ? Self.hold : Self.start
        let turn = abs((heading.yaw - facing).wrapped), followsEnemy = active && locked
        active = abs(direction) >= limits.direction && (followsEnemy || turn >= limits.turn)
        guard active else { return heading }

        let yaw = followsEnemy && turn < Self.away ? (facing + .pi).wrapped : heading.yaw
        return MoveHeading(yaw: yaw, stick: heading.stick, backsUp: true)
    }

    mutating func end() {
        active = false
    }
}
