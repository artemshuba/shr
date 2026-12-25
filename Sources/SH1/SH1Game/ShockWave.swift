import SH1Assets

/// The ring of light that throws Harry back, func_800DF944. A hundred points fly apart and leave their light on a coarse
/// grid over the screen, where it spreads and fades. It runs on the frames of the original.
struct ShockWave: Sendable {
    /// The corners of the grid from left to right and from top to bottom. They are 8 pixels apart.
    static let columns = 41, rows = 31
    static let cell = 8
    /// The first corner is so far from the middle of the screen, pixels.
    static let corner = SIMD2(-168, -120)

    struct Point: Sendable {
        /// On the plane of the ring, Q12 of 1/16 m.
        fileprivate(set) var place = SIMD2<Int>.zero
        fileprivate let way: SIMD2<Int>
        /// 8 bits
        fileprivate(set) var light = 255
    }

    private static let pointCount = 100, fade = 8
    /// 1.5 s in Q12, after which it is gone.
    private static let life = 6144
    /// 1.3 m in Q8, how high above Harry's feet it starts.
    private static let height = 332

    /// 0 while there is none, 1 for a new one, and then the time in Q12.
    private(set) var clock = 0
    private(set) var points = [Point]()
    /// The light at each corner, row by row. 8 bits
    private(set) var grid = [UInt8](repeating: 0, count: rows * columns)
    /// Where Harry was, native Q8, and where he flies, 4096 units a turn.
    private(set) var place = SIMD3<Int>.zero, yaw = 0

    var isVisible: Bool { clock > 0 }

    /// The end of func_800DFA48. It starts over while Harry is still too close.
    mutating func start(at harry: SIMD3<Int>, yaw: Int) {
        self.yaw = yaw
        place = [harry.x >> 4, harry.y >> 4 - Self.height, harry.z >> 4]
        clock = 1
    }

    mutating func advance(
        _ delta: Int, random: inout CombatRandom,
        project: (_ point: SIMD2<Int>, _ place: SIMD3<Int>, _ yaw: Int) -> SIMD2<Int>
    ) {
        guard clock > 0 else { return }

        if clock == 1 {
            burst(random: &random)
            clock += 1
        }
        for index in points.indices {
            stamp(points[index].light, at: project(points[index].place &>> 7, place, yaw))
            points[index].place &+= points[index].way
            points[index].light = max(0, points[index].light - Self.fade)
        }
        spread()
        clock += delta
        if clock > Self.life { clock = 0 }
    }

    /// func_800DF7F8 and func_800DF1D4
    private mutating func burst(random: inout CombatRandom) {
        for index in grid.indices { grid[index] = 0 }
        points = (0..<Self.pointCount).map { _ in
            let angle = random.rand16(.angle)
            return Point(way: [CombatAngles.sine(angle + 1024), CombatAngles.sine(angle)])
        }
    }

    /// func_800DF288
    private mutating func stamp(_ light: Int, at pixel: SIMD2<Int>) {
        func cell(_ value: Int) -> Int { (value + (value > 0 ? 4 : -4)) / Self.cell }

        let column = cell(pixel.x + 160), row = cell(pixel.y + 120)
        guard column > 0, column < Self.columns, row > 0, row < Self.rows else { return }

        grid[row * Self.columns + column] = UInt8(light)
    }

    /// func_800DF750. Every corner takes a quarter of its four neighbours, which have changed already above and to the
    /// left. Two of them are lost at the left edge, and three at the right one.
    private mutating func spread() {
        let width = Self.columns
        for row in 0..<Self.rows {
            for column in 0..<width {
                let index = row * width + column
                var sum = 0
                if column > 0 && column < width - 1 {
                    sum = (row > 0 ? Int(grid[index - width]) : 0) + Int(grid[index - 1])
                }
                if column < width - 1 { sum += Int(grid[index + 1]) }
                if row < Self.rows - 1 { sum += Int(grid[index + width]) }
                grid[index] = UInt8(max(0, sum >> 2 - 1))
            }
        }
    }
}
