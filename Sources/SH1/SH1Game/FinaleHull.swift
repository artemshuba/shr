import SH1Assets

/// func_800E07F0 and func_800DEF50. The volumes of the last bosses follow their chests. Native Q12, heights relative to the body.
struct FinaleHull: Equatable, Sendable {
    /// 2, the chest.
    private static let joint = 2
    /// Q12(0.25), how far it reaches up and down from there.
    private static let reach = 1024
    /// Q12(0.5)
    static let radius = 2048

    /// The middle of the body.
    private(set) var middle = 0
    /// Where the body is, X and Z. It lags behind the chest by up to 1/32 m.
    private(set) var offset = SIMD2<Int>.zero

    var top: Int { middle - Self.reach }
    var bottom: Int { middle + Self.reach }

    var shape: EnemyShape {
        EnemyShape(
            top: -top, floor: -middle, bottom: -bottom, aim: -middle, outerRadius: Self.radius, radius: Self.radius,
            offset: offset, cylinder: offset)
    }

    init() {}

    /// Before the first frame of the original.
    init(_ pose: EnemyPose, at place: SIMD3<Int>) { middle = pose.joint(Self.joint).y - place.y }

    /// On a frame of the original.
    mutating func fit(_ pose: EnemyPose, at place: SIMD3<Int>) {
        let chest = pose.joint(Self.joint) &- place, goal = SIMD2(chest.x, chest.z)
        middle = chest.y
        offset = goal &+ PuppetHull.shorten(offset &- goal)
    }
}
