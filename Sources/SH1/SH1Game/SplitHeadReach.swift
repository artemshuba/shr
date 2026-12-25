/// How far a point is from a line between two others, and how far along the line it is. func_8005C478, Q12
struct SplitHeadReach: Equatable, Sendable {
    let distance: Int
    /// From 0 at the first end to 4096 at the second.
    let fraction: Int

    /// Native X and Z.
    init(_ point: SIMD2<Int>, from a: SIMD2<Int>, to b: SIMD2<Int>) {
        func measure(_ end: SIMD2<Int>) -> EnemyBearing {
            EnemyBearing([point.x - end.x, 0, point.y - end.y], yaw: 0)
        }

        let first = measure(a), second = measure(b)
        let heading = CombatAngles.angle(b.x - a.x, b.y - a.y)
        let far = max(first.distance, second.distance) >> 6, near = min(first.distance, second.distance) >> 6
        let x = (b.x - a.x) >> 6, z = (b.y - a.y) >> 6
        guard far * far < near * near + x * x + z * z else {
            let isAtFirst = first.distance < second.distance
            distance = isAtFirst ? first.distance : second.distance
            fraction = isAtFirst ? 0 : 4096
            return
        }

        func along(_ end: EnemyBearing) -> Int {
            abs((end.distance * CombatAngles.sine(GroanerMovement.signed(end.heading) - heading + 1024)) >> 12)
        }
        let before = along(first), after = along(second)
        distance = abs((first.distance * CombatAngles.sine(GroanerMovement.signed(first.heading) - heading)) >> 12)
        fraction = (before << 12) / (before + after)
    }
}
