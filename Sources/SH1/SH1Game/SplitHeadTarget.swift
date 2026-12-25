import SH1Assets

/// The volume that Harry's weapons hit, sharedFunc_800D2D74. It slides along the body towards Harry, and jumps into
/// the open jaws when he stands in front of them. Native Q12, heights and the centre relative to nothing but the map.
struct SplitHeadTarget: Equatable, Sendable {
    typealias Vector = SIMD3<Int>
    typealias Spot = SplitHeadAssets.Spot

    /// Body points at the upper and at the lower edge of the volume.
    private static let chest = (top: Spot(2, [0, -69, 251]), bottom: Spot(2, [0, 237, 166]))
    private static let rightJaw = (top: Spot(19, [-36, 5, 113]), bottom: Spot(19, [-36, 136, 22]))
    private static let leftJaw = (top: Spot(23, [36, 5, 113]), bottom: Spot(23, [36, 136, 22]))
    private static let hips = (top: Spot(1, [0, -70, -183]), bottom: Spot(1, [0, 149, -319]))

    private static let wideRadius = 2457, jawRadius = 1433
    /// How far along a jaw and along the back the volume goes.
    private static let jawEnd = 3481, backEnd = 3686
    /// The jaws count as open from this angle, for Harry between them.
    private static let leastGape = 114
    /// Harry may stand this far outside the jaws once he is not next to the body.
    private static let margin = 64, nearDistance = 11264

    private(set) var top = 0, bottom = 0, middle = 0, radius = 0
    /// From the position of the body. X and Z
    private(set) var offset = SIMD2<Int>.zero
    /// SplitHeadFlag_0. The volume is in the jaws, where a hit does sixteen times the damage.
    private(set) var isInJaws = false

    mutating func update(_ pose: EnemyPose, at position: Vector, player: Vector) {
        let front = pose.joint(Self.chest.top), right = pose.joint(Self.rightJaw.top)
        let left = pose.joint(Self.leftJaw.top)
        let distance = EnemyBearing(player &- position, yaw: 0).distance
        let heading = CombatAngles.angle(player.x - front.x, player.z - front.z)
        func turn(_ jaw: Vector) -> Int {
            GroanerMovement.signed(CombatAngles.angle(jaw.x - front.x, jaw.z - front.z) - heading)
        }

        let turns = (right: turn(right), left: turn(left))
        let faces = turns.right < 1024 && turns.left > -1024
        let isBetween = turns.right >= 0 && turns.left <= 0
        let isAhead =
            distance > Self.nearDistance && turns.right >= -Self.margin && turns.left <= Self.margin
        if faces && (isBetween || isAhead) && abs(turns.right - turns.left) >= Self.leastGape {
            isInJaws = true
            top = front.y
            bottom = pose.joint(Self.chest.bottom).y
            radius = Self.wideRadius
            offset = [Self.threeQuarters(front.x - position.x), Self.threeQuarters(front.z - position.z)]
            return
        }

        if distance > Self.nearDistance { isInJaws = false }
        slide(pose, at: position, player: player, from: front, right: right, left: left)
    }

    private mutating func slide(
        _ pose: EnemyPose, at position: Vector, player: Vector, from front: Vector, right: Vector, left: Vector
    ) {
        let back = pose.joint(Self.hips.top), point = SIMD2(player.x, player.z)
        func reach(_ end: Vector) -> SplitHeadReach {
            SplitHeadReach(point, from: [front.x, front.z], to: [end.x, end.z])
        }

        let middleOfJaws = (right &+ left) &>> 1
        let parts: [(spot: Spot, end: Vector, reach: SplitHeadReach)] = [
            (Self.rightJaw.bottom, right, reach(right)), (Self.leftJaw.bottom, left, reach(left)),
            (Self.hips.bottom, back, reach(back)),
        ]
        // The first of the nearest ones wins.
        var nearest = 0
        for part in 1..<parts.count where parts[part].reach.distance < parts[nearest].reach.distance { nearest = part }

        let (spot, end, along) = parts[nearest]
        let isBack = nearest == parts.count - 1
        let t = isBack ? min(along.fraction, Self.backEnd) : min(reach(middleOfJaws).fraction, Self.jawEnd)
        func blend(_ a: Int, _ b: Int) -> Int { (a * (4096 - t) + b * t) >> 12 }

        top = blend(front.y, end.y)
        bottom = blend(pose.joint(Self.chest.bottom).y, pose.joint(spot).y)
        middle = (top + bottom) >> 1
        radius = isBack ? Self.wideRadius : blend(Self.wideRadius, Self.jawRadius)
        offset = [blend(front.x, end.x) - position.x, blend(front.z, end.z) - position.z]
    }

    /// DIV_FAST rounds towards zero.
    private static func threeQuarters(_ value: Int) -> Int { value * 3 / 4 }
}

extension EnemyPose {
    func joint(_ spot: SplitHeadAssets.Spot) -> SIMD3<Int> { joint(spot.joint, point: spot.offset) }
}
