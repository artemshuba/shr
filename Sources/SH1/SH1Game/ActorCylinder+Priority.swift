import SH1Assets

extension ActorCylinder {
    /// Collision_CharaCollisionSetup lifts the moving body by 0.02 m, Q12.
    static let lift = 81
    /// The most that one body slows another, Q12(0.4).
    static let defaultSlowdown = 1638
    /// A step keeps at least this part of its length, Q12(0.4).
    private static let minimumPace = 1638
    /// The slowdown starts 0.1 m before two bodies touch, Q12.
    private static let slowdownReach = 409
    /// The slowdown straight towards a body, before its limit. Q12(1.5).
    private static let headOnSlowdown = 6144

    /// Collision_CollidableCharasGet with includePlayer. Only a body in state 4 leaves others out.
    func meets(_ other: ActorCylinder) -> Bool {
        priority < .high || other.priority >= priority
    }

    /// Collision_MoveOffsetDampen. Shortens a step towards bodies of lower priority, X and Z in Q12.
    /// It tests the incoming positions, so a step that only ends near a body keeps its length.
    func slowed(_ offset: SIMD2<Int>, by others: [ActorCylinder]) -> SIMD2<Int> {
        let heading = CombatAngles.angle(offset.x, offset.y)
        var pace = 4096

        for other in others where other.priority < priority && overlaps(other) {
            let delta = other.center &- center
            let distance = Int(Double(delta.x * delta.x + delta.y * delta.y).squareRoot())
            guard distance <= GroanerMovement.q(other.radius) + GroanerMovement.q(radius) + Self.slowdownReach
            else { continue }

            let cosine = CombatAngles.sine(CombatAngles.angle(delta.x, delta.y) - heading + 1024)
            pace -= min(other.slowdown, max(0, (cosine * Self.headOnSlowdown) >> 12))
        }

        return (offset &* max(pace, Self.minimumPace)) &>> 12
    }

    /// The native X and Z, Q12.
    private var center: SIMD2<Int> { [GroanerMovement.q(point.x), GroanerMovement.q(-point.y)] }

    /// Whether the heights overlap while this body moves.
    private func overlaps(_ other: ActorCylinder) -> Bool {
        GroanerMovement.q(-other.top) <= GroanerMovement.q(-bottom) - Self.lift
            && GroanerMovement.q(-other.bottom) >= GroanerMovement.q(-top) - Self.lift
    }
}
