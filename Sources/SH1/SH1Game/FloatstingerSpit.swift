import SH1Assets

/// Where the acid of the moth goes, the end of func_800D1BF8. Native Q12.
///
/// It leads Harry by up to twice the way that he has gone in the last frames.
enum FloatstingerSpit {
    private static let one = 4096
    /// How high and how low over the floor of the roof it aims at Harry's feet, 1 m up and 2 m down.
    private static let highest = -4096, lowest = 8192
    /// Harry's collision.box.offsetY, the middle of his body.
    private static let chest = -4505
    /// The other two streams of an angry moth go a metre to its sides, with up to 0.5 m of chance, up to 0.25 m higher
    /// or lower, and never over 3 m above Harry's chest.
    private static let quarter = 1024, spread = 2048, turn = 4096, rise = 1024, ceiling = -12288

    /// - Parameter past: Where he was eight frames ago.
    static func aim(
        at harry: FloatstingerView.Harry, past: SIMD3<Int>, random: inout CombatRandom
    ) -> SIMD3<Int> {
        let now = harry.position, back = past &- now
        let way = CombatAngles.angle(-back.x, -back.z)
        let ahead = (FloatstingerFlight.length(back.x, back.z) * (one + random.rand16(.decision) % one)) >> 12
        let lead = GroanerMovement.offset(ahead, along: way)
        let climb = (-back.y * (one + random.rand16(.decision) % one)) >> 12
        let height = min(max(now.y + Int(Int16(truncatingIfNeeded: climb)), highest), lowest)
        return [now.x + harry.box.x + lead.x, height + chest, now.z + harry.box.y + lead.y]
    }

    /// - Parameter yaw: Where the moth looks.
    static func sides(of aim: SIMD3<Int>, yaw: Int, random: inout CombatRandom) -> [SIMD3<Int>] {
        [-quarter, quarter].map { side in
            let distance = random.rand16(.decision) % spread
            let chance = GroanerMovement.offset(distance, along: random.rand16(.decision) % turn)
            let aside = GroanerMovement.offset(one, along: yaw + side)
            let height = aim.y + random.rand16(.decision) % (2 * rise) - rise
            return [
                aim.x + chance.x + aside.x, min(max(height, chest + ceiling), chest), aim.z + chance.y + aside.y,
            ]
        }
    }
}
