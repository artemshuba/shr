import SH1Assets

/// The ring of light that throws Harry back, func_800DF944. A hundred points fly apart and leave their light on a coarse
/// grid over the screen, where it spreads and fades. It runs on the frames of the original.
struct ShockWave: Sendable {
    /// The first corner of the grid is so far from the middle of the screen, pixels.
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
    private(set) var grid = LightGrid(rows: 31, edge: [160, 120])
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
            grid.stamp(points[index].light, at: project(points[index].place &>> 7, place, yaw))
            points[index].place &+= points[index].way
            points[index].light = max(0, points[index].light - Self.fade)
        }
        grid.spread()
        clock += delta
        if clock > Self.life { clock = 0 }
    }

    /// func_800DF7F8 and func_800DF1D4
    private mutating func burst(random: inout CombatRandom) {
        grid.clear()
        points = (0..<Self.pointCount).map { _ in
            let angle = random.rand16(.angle)
            return Point(way: [CombatAngles.sine(angle + 1024), CombatAngles.sine(angle)])
        }
    }
}
