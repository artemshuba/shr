/// The rays an enemy casts along the ground to choose a direction. Steps
/// are native X/Z offsets from the enemy.
protocol PursuitProbe {
    /// Los_CharaHitCheck. The street or any other actor stops the step.
    func blocked(_ step: SIMD2<Int>) -> Bool

    /// Los_NpcToPlayerHitCheck. The street comes first on the way to Harry.
    func wall(before player: SIMD2<Int>) -> Bool
}

extension PursuitProbe {
    func blocked(yaw: Int, distance: Int) -> Bool {
        blocked(GroanerMovement.offset(distance, along: yaw))
    }

    /// Los_CharaHeadingAngleGet with a full turn. Compare the squared Q6
    /// distance from each free endpoint to the remembered player position.
    func heading(toward offset: SIMD2<Int>, distance: Int, approach: Bool, random: inout CombatRandom) -> Int? {
        var best: Int?
        var score = approach ? Int.max : 0

        for sector in 0..<12 {
            let angle = ((sector * 30 + random.rand16(.steering) % 30) * 4096) / 360
            let end = GroanerMovement.offset(distance, along: angle)
            guard !blocked(end) else { continue }

            let dx = (offset.x - end.x) >> 6, dz = (offset.y - end.y) >> 6
            let d = dx * dx + dz * dz
            if approach ? d < score : d > score {
                score = d
                best = GroanerMovement.signed(angle)
            }
        }

        return best
    }

    /// func_8006F99C uses a signed short for the exponentially wider probes.
    /// Always consume all 15 draws, even when the first ray is clear.
    func fallback(yaw base: Int, distance: Int, random: inout CombatRandom) -> Int? {
        var best = -1

        for i in 0..<15 {
            let jitter = random.rand16(.steering) & 63
            let span = (256 << ((i + 1) / 2)) + jitter
            let delta = i == 0 ? jitter - 32 : Int(Int16(truncatingIfNeeded: i.isMultiple(of: 2) ? -span : span))
            if best != -1 && abs(best) < abs(delta) { continue }
            if !blocked(yaw: base + delta, distance: distance) { best = delta }
        }

        return best == -1 ? nil : GroanerMovement.signed(base + best)
    }
}
