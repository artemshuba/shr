@testable import SH1Game

/// Flat ground with walls along X, the same stand-in the C run uses for
/// Ray_GeomAndCharaTraceGet and Collision_WallDetect. Harry stops a ray
/// that ends within 0.3 m of him.
struct WallProbe: PursuitProbe {
    typealias Wall = (z: Int, x: ClosedRange<Int>)

    let walls: [Wall]
    let from: SIMD2<Int>
    let player: SIMD2<Int>

    func crosses(_ step: SIMD2<Int>) -> Bool {
        walls.contains { wall in
            let start = from.y - wall.z, end = start + step.y
            return (start < 0) != (end < 0) && wall.x.contains(from.x + step.x * -start / step.y)
        }
    }

    func blocked(_ step: SIMD2<Int>) -> Bool {
        let d = from &+ step &- player
        return crosses(step) || d.x * d.x + d.y * d.y < 1228 * 1228
    }

    func wall(before player: SIMD2<Int>) -> Bool { crosses(player) }
}
