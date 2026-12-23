import SH1Assets

/// sharedFunc_800D0968. The collision volumes of a puppet follow its joints instead of a table. All values are
/// native Q12, heights relative to the body unless noted.
struct PuppetHull: Equatable, Sendable {
    /// Joints that the volumes enclose. The first two also set the heights.
    private static let torso = 1, head = 2, leftShin = 13, rightShin = 16
    /// Q12(0.25), from the head's joint to the top of the body.
    private static let crown = 1024
    /// Q12(0.05), the cylinder that others touch is this much wider than the one that attacks hit.
    private static let margin = 204
    /// Q12(0.35), its largest radius.
    private static let limit = 1433
    /// The most that the radius and the lag of the cylinder change on a PAL poll, 1/32 m.
    private static let ease = 128

    private(set) var top = 0, height = 0, aim = 0
    /// The original stores the native height of the body here, not zero. On level ground both are the same.
    private(set) var floor = 0
    /// Q12(0.3) before the first update.
    private(set) var outer = 1228
    private(set) var inner = 0
    /// World axes, X and Z.
    private(set) var box = SIMD2<Int>.zero, cylinder = SIMD2<Int>.zero

    var shape: EnemyShape {
        EnemyShape(
            top: -top, floor: -floor, bottom: -height, aim: -aim, outerRadius: outer, radius: inner, offset: box,
            cylinder: cylinder)
    }

    /// `visible` is false beyond 15 m, where the original keeps a standing body. Radii and the cylinder
    /// ease by fixed amounts, so they wait for the PAL poll.
    mutating func fit(_ pose: EnemyPose, at p: SIMD3<Int>, visible: Bool, poll: Bool) {
        floor = p.y
        guard visible else {
            height = p.y
            top = p.y - 6963  // 1.7 m
            aim = p.y - 4096
            return
        }

        let torso = pose.joint(Self.torso), head = pose.joint(Self.head)
        let shins = [pose.joint(Self.rightShin), pose.joint(Self.leftShin)]
        top = head.y - (p.y + Self.crown)
        height = min(shins[0].y, shins[1].y) - p.y
        aim = (head.y + torso.y) / 2 - p.y

        let points = [torso, head] + shins
        let (radius, center) = Self.circle(points.map { SIMD2($0.x, $0.z) })
        box = center &- [p.x, p.z]
        guard poll else { return }

        let goal = radius + Self.margin
        outer = min(Self.limit, max(outer - Self.ease, min(outer + Self.ease, goal)))
        inner = outer - Self.margin
        cylinder = box &+ Self.shorten(cylinder &- box)
    }

    /// sharedFunc_800CD6B0. Half the diagonal of the rectangle around the points, and its middle.
    private static func circle(_ points: [SIMD2<Int>]) -> (radius: Int, center: SIMD2<Int>) {
        let low = points.dropFirst().reduce(points[0]) { SIMD2(min($0.x, $1.x), min($0.y, $1.y)) }
        let high = points.dropFirst().reduce(points[0]) { SIMD2(max($0.x, $1.x), max($0.y, $1.y)) }
        let size = high &- low
        let diagonal = CombatRoot.q12(((size.x * size.x) >> 12) + ((size.y * size.y) >> 12))
        return (diagonal / 2, low &+ size / 2)
    }

    /// sharedFunc_800CD7F8. How far the cylinder still lags behind the box.
    private static func shorten(_ lag: SIMD2<Int>) -> SIMD2<Int> {
        let square = ((lag.x * lag.x) >> 12) + ((lag.y * lag.y) >> 12)
        guard square > 4 else { return .zero }

        let length = CombatRoot.q12(square)
        let scale = ((length - ease) << 12) / length
        return SIMD2(scale * lag.x / 4096, scale * lag.y / 4096)
    }
}
