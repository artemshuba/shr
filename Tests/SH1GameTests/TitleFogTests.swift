import Testing
@testable import SH1Game

struct TitleFogTests {
    /// Two places after each other, without the losses at the edges of the grid.
    @Test func fogRises() {
        var grid = [UInt8](repeating: 0, count: (TitleFog.rows + 1) * TitleFog.columns)
        let lowest = TitleFog.rows * TitleFog.columns
        for column in 0..<TitleFog.columns { grid[lowest + column] = 200 }
        let next = TitleFog.spread(grid), row = lowest - TitleFog.columns

        // (200 + 0 + 0 + 0) / 4 - 1, and then a quarter of the place on the left as well.
        #expect(next[row] == 49 && next[row + 1] == 61 && next[row + 2] == 64)
        #expect(next[..<row].allSatisfy { $0 == 0 } && next[lowest...].allSatisfy { $0 == 200 })
        // The last place takes its right neighbour from the start of the lowest row.
        #expect(next[lowest - 1] == 115)
    }

    /// MainMenu_FogUpdate: one step in five pictures, after thirty before the first.
    @Test func fogMovesEveryFifthPicture() {
        var fog = TitleFog()
        #expect(fog.steps == 30)
        var steps = [Int]()
        for _ in 0..<11 {
            fog.tick()
            steps.append(fog.steps - 30)
        }
        #expect(steps == [1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3])
        #expect(fog.density(row: TitleFog.firstVisibleRow - 1, column: 5) == 0)
    }

    /// The running original has about 50 at the upper edge and 120 at the lower one, a second after the menu opens.
    @Test func fogIsAsDenseAsInTheOriginal() {
        var fog = TitleFog(), rows = [Int: Int]()
        for _ in 0..<500 {
            fog.tick()
            for row in [11, 16, 23] {
                rows[row, default: 0] += (0..<TitleFog.columns).reduce(0) { $0 + fog.density(row: row, column: $1) }
            }
        }
        let means = rows.mapValues { Double($0) / Double(500 * TitleFog.columns) }
        #expect((45...70).contains(means[11] ?? 0) && (72...98).contains(means[16] ?? 0))
        #expect((105...132).contains(means[23] ?? 0))
    }
}
