import SH1Assets

/// The light around the boss at the end of MAP7_S03, `D_800F4B40` with func_800E1854. It runs on the frames of the
/// original.
struct Halo: Sendable {
    typealias Vector = SIMD3<Int>

    /// The rows of ``MonsterIncubatorAssets/halos``.
    enum Look: Int, Sendable {
        case fights
        case falls
        case fades

        /// How long it waits before it begins, Q12 seconds.
        fileprivate var delay: Int { self == .fades ? 2048 : 0 }
    }

    /// Q12, native
    private struct Cone {
        var near = Vector.zero, far = Vector.zero
        var nearHeight = 0, farHeight = 0
        var radius = 0, brightness = 0, limit = 0
        var shrinks = false
    }

    /// How fast a cone changes, and how much of its way each end has done. Q12
    private struct Motion {
        var growth = 0, near = 0, nearSpeed = 0, far = 0, farSpeed = 0
    }

    /// Q12. How fast the radius and the ends gather speed, and how hard they slow down at their goal.
    private static let growth = (acceleration: 2400, braking: 8000)
    private static let way = (acceleration: 8192, braking: 40960)
    /// The limit takes so many frames for its whole way.
    private static let limitSteps = 15

    private(set) var look: Look
    /// Whether the light has begun to change to its look.
    private var hasBegun = false
    /// Q12 seconds since the last change of the look.
    private var time = 0
    private var goal: HaloPreset
    private var cones = [Cone](repeating: Cone(), count: HaloPreset.coneCount)
    /// What the light was like when it began to change.
    private var starts = [Cone](repeating: Cone(), count: HaloPreset.coneCount)
    private var motions = [Motion](repeating: Motion(), count: HaloPreset.coneCount)

    /// What there is to see of it.
    var shown: [HaloCone] {
        cones.compactMap { cone in
            guard cone.radius != 0, cone.brightness != 0, cone.limit != 0 else { return nil }

            return HaloCone(
                near: CombatSpace.world(cone.near &+ [0, cone.nearHeight, 0]),
                far: CombatSpace.world(cone.far &+ [0, cone.farHeight, 0]), radius: cone.radius >> 4,
                brightness: cone.brightness, limit: cone.limit, shrinks: cone.shrinks)
        }
    }

    init(_ look: Look, assets: MonsterIncubatorAssets, boss: Vector) {
        self.look = look
        goal = assets.halos[look.rawValue]
        begin(assets: assets, boss: boss)
    }

    /// func_800E1788
    mutating func change(to look: Look) {
        guard look != self.look else { return }

        self.look = look
        hasBegun = false
        time = 0
    }

    /// - Parameter boss: The joint that the light follows, native Q12.
    mutating func advance(_ delta: Int, assets: MonsterIncubatorAssets, boss: Vector) {
        guard delta > 0 else { return }

        if !hasBegun, look.delay == 0 || time > look.delay { begin(assets: assets, boss: boss) }
        for index in cones.indices { run(index, delta: delta, boss: boss) }
        time += delta
    }

    /// func_800E1FE0
    private mutating func begin(assets: MonsterIncubatorAssets, boss: Vector) {
        hasBegun = true
        goal = assets.halos[look.rawValue]
        motions = motions.map { _ in Motion() }
        if goal.isInstant {
            cones = goal.cones.map { cone in
                Cone(
                    near: Self.point(cone.near, boss: boss), far: Self.point(cone.far, boss: boss),
                    nearHeight: cone.near.height, farHeight: cone.far.height, radius: cone.radius,
                    brightness: cone.brightness, limit: cone.limit, shrinks: cone.shrinks)
            }
        }
        starts = cones
    }

    private static func point(_ end: HaloPreset.Cone.End, boss: Vector) -> Vector {
        switch end.place {
        case .fixed(let point): point
        case .boss: boss
        }
    }

    /// func_800E20A4
    private mutating func run(_ index: Int, delta: Int, boss: Vector) {
        let goal = goal.cones[index], start = starts[index]
        var cone = cones[index], motion = motions[index]
        cone.shrinks = goal.shrinks
        cone.brightness = Self.approach(goal.brightness, from: cone.brightness, by: (goal.fading * delta) >> 12)
        cone.limit = Self.approach(
            goal.limit, from: cone.limit, by: abs((goal.limit - start.limit) / Self.limitSteps) + 1)

        motion.growth = Self.speed(
            motion.growth, error: goal.radius - cone.radius, delta: delta, limit: goal.growth, by: Self.growth)
        cone.radius += (motion.growth * delta) >> 12

        // func_800E22AC
        func advance(_ share: inout Int, _ speed: inout Int, limit: Int) {
            speed = Self.speed(speed, error: 4096 - share, delta: delta, limit: limit, by: Self.way)
            share += (speed * delta) >> 12
        }
        advance(&motion.near, &motion.nearSpeed, limit: goal.near.speed)
        advance(&motion.far, &motion.farSpeed, limit: goal.far.speed)
        cone.near = Self.mix(start.near, Self.point(goal.near, boss: boss), motion.near)
        cone.nearHeight = start.nearHeight + (motion.near * (goal.near.height - start.nearHeight)) >> 12
        cone.far = Self.mix(start.far, Self.point(goal.far, boss: boss), motion.far)
        cone.farHeight = start.farHeight + (motion.far * (goal.far.height - start.farHeight)) >> 12
        cones[index] = cone
        motions[index] = motion
    }

    private static func mix(_ start: Vector, _ end: Vector, _ share: Int) -> Vector {
        start &+ ((end &- start) &* share) &>> 12
    }

    /// func_800E2444. It stops at its goal.
    private static func approach(_ goal: Int, from value: Int, by step: Int) -> Int {
        abs(value - goal) <= step ? goal : value + (value > goal ? -step : step)
    }

    /// `vwRetNewVelocityToTargetVal`
    private static func speed(
        _ speed: Int, error: Int, delta: Int, limit: Int, by rate: (acceleration: Int, braking: Int)
    ) -> Int {
        let gain = (rate.acceleration * delta) >> 12, brake = (rate.braking * abs(error)) >> 12
        let next = min(limit, max(-limit, speed + (error >= 0 ? gain : -gain)))
        return error >= 0 ? min(next, brake) : max(next, -brake)
    }
}
