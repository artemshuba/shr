import SH1Assets

/// func_800D4458. The parts of the roof that keep the moth off, more so from the side than from the front.
///
/// All values are native Q12, angles 4096 units a turn.
struct FloatstingerRoof: Sendable {
    private static let quarter = 1024, half = 2048
    /// How far it stays away when it looks at the wall or away from it, metres. Its side needs up to 2 m more.
    private static let front = 4096, back = 8192
    private static let frontGain = 8, backGain = 4

    let blocks: [FloatstingerAssets.Block]

    /// The way out for a point, X and Z.
    /// - Parameters:
    ///   - lowest: How far the end of the body is from the point.
    ///   - yaw: Where the moth looks.
    func push(_ point: SIMD3<Int>, lowest: Int, yaw: Int) -> SIMD2<Int>? {
        guard let block = blocks.first(where: { point.y + lowest >= $0.top }) else { return nil }

        let (distance, angle) = Self.distance(SIMD2(point.x, point.z), to: block)
        let turn = abs(GroanerMovement.signed(angle - yaw))
        let room =
            turn > Self.quarter
            ? (Self.half - turn) * Self.frontGain + Self.front : turn * Self.backGain + Self.back
        return distance < room ? GroanerMovement.offset(room - distance, along: angle) : nil
    }

    /// How far a point is from a block, and which way leads out. A point inside is at zero and leaves along Z.
    private static func distance(_ point: SIMD2<Int>, to block: FloatstingerAssets.Block) -> (Int, Int) {
        let nearest = point.clamped(lowerBound: block.low, upperBound: block.high), offset = point &- nearest
        switch (offset.x, offset.y) {
        case (0, 0): return (0, 0)
        case (0, let z): return (abs(z), z < 0 ? half : 0)
        case (let x, 0): return (abs(x), x < 0 ? -quarter : quarter)
        case (let x, let z): return (FloatstingerFlight.length(x, z), CombatAngles.angle(x, z))
        }
    }
}
