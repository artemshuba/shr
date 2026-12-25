import SH1Assets

/// func_800D3AD4. The volume of the moth follows the part of it that is level with Harry. All values are native Q12.
struct FloatstingerHull: Sendable {
    /// The part of Harry that decides which end of the moth he can reach, 1.35 m, and the height of his hands, 1.4 m.
    private static let reach = 5529, hands = 5734
    /// How wide the chest and the tail are.
    private static let chestRadius = 1638, tailRadius = 2048
    /// How far under it things stop it, 1.46 m, and 2 m over a dead Harry.
    private static let usualFloor = -5980, deadFloor = -8192
    /// The keys of the sting that make it thin, that keep it thin and that widen it again. It lets the tail through.
    private static let narrowing = 12...15, thin = 16...26, widening = 27...30
    /// What is left of the radius, and the rest.
    private static let thinShare = 1228, wideShare = 2867

    /// How far the volume is from the position of the moth, X and Z.
    private(set) var offset = SIMD2<Int>.zero
    /// Relative to the position of the moth.
    private(set) var top = 0, floor = 0, height = 0, aim = 0
    private(set) var outer = 0, inner = 0

    mutating func fit(
        _ pose: EnemyPose, sockets: [FloatstingerAssets.Socket], at p: SIMD3<Int>, harry: FloatstingerView.Harry,
        stingTime: Int?
    ) {
        let points = sockets.map { pose.joint($0.joint, point: $0.point) }
        let (middle, chest, tail) = (points[0], points[1], points[2])
        let isLow = harry.position.y - Self.reach < middle.y
        let ends = isLow ? (chest, middle) : (middle, tail), other = isLow ? chest : tail
        top = ends.0.y - p.y
        height = ends.1.y - p.y
        inner = isLow ? Self.chestRadius : Self.tailRadius
        outer = stingTime.map { Self.narrowed(inner, at: $0) } ?? inner
        offset = [(middle.x + other.x) >> 1 - p.x, (middle.z + other.z) >> 1 - p.z]

        let hands = harry.position.y - Self.hands, high = (middle.y + chest.y) >> 1, low = (middle.y + tail.y) >> 1
        aim = (high > hands ? high : low < hands ? low : hands) - p.y
        floor = harry.isDead ? Self.deadFloor : Self.usualFloor
    }

    /// - Parameter time: Keys in Q12.
    private static func narrowed(_ radius: Int, at time: Int) -> Int {
        func share(_ keys: Int) -> Int { ((keys >> 2) * wideShare) >> 12 }
        return switch time >> 12 {
        case thin: (radius * thinShare) >> 12
        case narrowing: (radius * (4096 - share(time - narrowing.lowerBound << 12))) >> 12
        case widening: (radius * (share((widening.upperBound + 1) << 12 - time) + thinShare)) >> 12
        default: radius
        }
    }

    func body(at p: SIMD3<Int>) -> BodyVolume {
        BodyVolume(
            center: CombatSpace.world(p &+ [offset.x, aim, offset.y]), bottom: -GroanerMovement.metres(p.y + height),
            top: -GroanerMovement.metres(p.y + top), radius: GroanerMovement.metres(inner),
            baseY: -GroanerMovement.metres(p.y))
    }

    /// Everything of the usual priority leaves the moth where it goes, Harry too.
    func cylinder(at p: SIMD3<Int>) -> ActorCylinder {
        let place = CombatSpace.world(p &+ [offset.x, 0, offset.y])
        return ActorCylinder(
            point: [place.x, place.z], bottom: -GroanerMovement.metres(p.y + floor),
            top: -GroanerMovement.metres(p.y + top), radius: GroanerMovement.metres(outer), inner: body(at: p),
            priority: .high)
    }
}
