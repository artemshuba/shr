import SH1Assets

/// A cell of the grid over the arena, where the larva picks its next hole. func_800D4C5C to func_800D4E78
struct TwinfeelerCell: Equatable, Sendable {
    /// Where the grid begins, 113 m and 135 m, and the size of a cell. Q8
    private static let origin = SIMD2(0x7100, 0x8700), size = 0x200
    /// The nearest that the larva aims at to the corner of the grid, 114 m and 136 m. Q12
    private static let hole = SIMD2(114 * 4096, 136 * 4096)
    /// How far ahead of Harry the pick is, Q12 seconds of his way.
    private static let foresight = 0x2333
    /// An eighth of a turn, and the half of it.
    private static let sector = 512, halfSector = 256
    /// The cells around one, counted from 0 to 8 along X first. The middle one is left out.
    private static let around = [0, 1, 2, 3, 5, 6, 7, 8]

    let column, row: Int

    init(column: Int, row: Int) {
        self.column = column
        self.row = row
    }

    /// The nearest cell to a point, native Q12.
    init(near point: SIMD2<Int>) {
        let cell = ((point &>> 4) &- Self.origin) / Self.size
        column = min(max(cell.x, 0), TwinfeelerAssets.columns - 1)
        row = min(max(cell.y, 0), TwinfeelerAssets.rows - 1)
    }

    /// One of the three cells before Harry's next place, or any other one next to it.
    ///
    /// - Parameters:
    ///   - harry: Where he is and how he goes, native Q12.
    ///   - neighbors: The table of the map. Its rows keep the order that the last picks have left.
    static func ambush(
        _ harry: TwinfeelerView.Harry, assets: TwinfeelerAssets, neighbors: inout [Int],
        random: inout CombatRandom
    ) -> Self {
        let way = GroanerMovement.offset((harry.speed * foresight) >> 12, along: harry.heading)
        let center = Self(near: [harry.position.x + way.x, harry.position.z + way.y])
        let row = (7 - ((harry.yaw - halfSector) & 4095) / sector) * 3

        if let cell = center.pick(&neighbors[row..<row + 3], assets: assets, random: &random) { return cell }

        // The grid never closes a cell in, so one of these is open.
        var rest = around[...]
        return center.pick(&rest, assets: assets, random: &random) ?? center
    }

    /// Shuffles the neighbours and takes the first one that the larva can come up in.
    private func pick(
        _ neighbors: inout ArraySlice<Int>, assets: TwinfeelerAssets, random: inout CombatRandom
    ) -> Self? {
        for last in stride(from: neighbors.count, to: 1, by: -1) {
            let other = (last * random.rand16(.patrol)) >> 16
            neighbors.swapAt(neighbors.startIndex + last - 1, neighbors.startIndex + other)
        }
        return neighbors.lazy
            .map { Self(column: column + $0 % 3 - 1, row: row + $0 / 3 - 1) }
            .first { assets.isOpen(column: $0.column, row: $0.row) }
    }

    /// A random point in the cell, native X and Z in Q12. func_800D4488
    func point(random: inout CombatRandom) -> SIMD2<Int> {
        func scatter() -> Int { ((random.rand16(.patrol) << 8) >> 15) * 16 }
        let x = scatter(), z = scatter()
        return Self.hole &+ [column * Self.size * 16 + x, row * Self.size * 16 + z]
    }
}
