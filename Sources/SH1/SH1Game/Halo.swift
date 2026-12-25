import SH1Assets

/// The light around the boss at the end of MAP7_S03, `D_800F4B40` with func_800E1854. It runs on the frames of the
/// original.
struct Halo: Sendable {
    typealias Vector = SIMD3<Int>

    /// What the light does, by the numbers of the original.
    enum Look: Int, Sendable {
        /// The Incubator fights, sinks and fades away.
        case fights = 6
        case falls = 7
        case fades = 8
        /// The Incubus burns up in its own lightning, func_800E62CC. The light comes down at once, grows, and flickers
        /// over the empty place.
        case strikes = 11
        case swells = 12
        case flickers = 13
        /// It comes to rest over the two that are left, and goes out over the child.
        case settles = 14
        case parts = 15

        fileprivate var steps: [Step] {
            switch self {
            case .fights: [Step(6)]
            case .falls: [Step(7)]
            case .fades: [Step(8, after: 2048)]
            case .strikes: [Step(10)]
            case .swells: [Step(11), Step(12, after: 14336)]
            // The third of its steps has no break in the original and runs into the fourth.
            case .flickers:
                [Step(13), Step(14, after: 8192), Step(15, after: 409), Step(15, after: 409), Step(14, after: 1024)]
            case .settles: [Step(16, after: 16384)]
            case .parts: [Step(17)]
            }
        }
        /// The step that follows the last one.
        fileprivate var firstRepeated: Int? { self == .flickers ? 3 : nil }
    }

    /// One change of the light.
    fileprivate struct Step {
        /// The number of its row in ``HaloAssets/presets``.
        let row: Int
        /// How long the light stays as it is before, Q12 seconds. Nil where it changes at once.
        let wait: Int?

        init(_ row: Int, after wait: Int? = nil) {
            self.row = row
            self.wait = wait
        }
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
    /// The step of its look that comes next.
    private var next = 0
    /// Q12 seconds since the last change.
    private var time = 0
    private var goal: HaloPreset?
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

    init(_ look: Look, assets: HaloAssets, boss: Vector) {
        self.look = look
        advanceLook(assets: assets, boss: boss)
    }

    /// func_800E1788
    mutating func change(to look: Look) {
        guard look != self.look else { return }

        self.look = look
        next = 0
        time = 0
    }

    /// - Parameter boss: The joint that the light follows, native Q12.
    mutating func advance(_ delta: Int, assets: HaloAssets, boss: Vector) {
        guard delta > 0 else { return }

        advanceLook(assets: assets, boss: boss)
        for index in cones.indices { run(index, delta: delta, boss: boss) }
        time += delta
    }

    private mutating func advanceLook(assets: HaloAssets, boss: Vector) {
        let steps = look.steps
        if next == steps.count, let first = look.firstRepeated { next = first }
        guard next < steps.count, steps[next].wait.map({ time > $0 }) ?? true else { return }

        if let preset = assets.presets[steps[next].row] { begin(preset, boss: boss) }
        next += 1
        time = 0
    }

    /// func_800E1FE0
    private mutating func begin(_ goal: HaloPreset, boss: Vector) {
        self.goal = goal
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
        guard let goal = goal?.cones[index] else { return }

        let start = starts[index]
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
