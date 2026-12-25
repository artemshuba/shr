/// A coarse grid over the screen that light spreads on and fades, func_800DF750 and func_800D7AD0.
struct LightGrid: Equatable, Sendable {
    /// The corners from left to right.
    static let columns = 41
    /// How far apart they are, in pixels.
    static let cell = 8

    /// The corners from top to bottom.
    let rows: Int
    /// Where the first corner is, up and to the left from the middle of the screen. Pixels
    private let edge: SIMD2<Int>
    /// The light at each corner, row by row. 8 bits
    private(set) var levels: [UInt8]

    init(rows: Int, edge: SIMD2<Int>) {
        self.rows = rows
        self.edge = edge
        levels = [UInt8](repeating: 0, count: rows * Self.columns)
    }

    mutating func clear() {
        for index in levels.indices { levels[index] = 0 }
    }

    /// func_800DF288 and func_800D74F4. Lights the corner next to a pixel. The first row and column stay dark.
    mutating func stamp(_ light: Int, at pixel: SIMD2<Int>) {
        func cell(_ value: Int) -> Int { (value + (value > 0 ? 4 : -4)) / Self.cell }

        let column = cell(pixel.x + edge.x), row = cell(pixel.y + edge.y)
        guard column > 0, column < Self.columns, row > 0, row < rows else { return }

        levels[row * Self.columns + column] = UInt8(light)
    }

    /// Every corner takes a quarter of its four neighbours, which have changed already above and to the left. Two of
    /// them are lost at the left edge, and three at the right one.
    mutating func spread() {
        let width = Self.columns
        for row in 0..<rows {
            for column in 0..<width {
                let index = row * width + column
                var sum = 0
                if column > 0 && column < width - 1 {
                    sum = (row > 0 ? Int(levels[index - width]) : 0) + Int(levels[index - 1])
                }
                if column < width - 1 { sum += Int(levels[index + 1]) }
                if row < rows - 1 { sum += Int(levels[index + width]) }
                levels[index] = UInt8(max(0, sum >> 2 - 1))
            }
        }
    }
}
