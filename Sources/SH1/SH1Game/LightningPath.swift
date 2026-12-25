import SH1Assets

/// Lays out a bolt from its first segment to its last one, func_800DCDDC with func_800DC6DC and func_800DB6D0.
///
/// Each segment turns toward a target, but only so far. What it aims at changes on the way.
struct LightningPath {
    typealias Vector = SIMD3<Int>

    /// Where the bolt is on its way.
    private enum Leg {
        /// Toward a point around the boss, then to the ground.
        case around, down
        /// Up and half the way to Harry, then above him, then down on him.
        case up, over, onto
        /// To the hand.
        case home
        /// Around the hand for some segments.
        case about
    }

    /// Q12(0.3)
    private static let near = 1228
    /// -3.8 m and one unit less than 4.3 m, how high a strike rises.
    private static let height = -15564, top = 17611
    private static let writhes = 25
    /// The most that a segment rolls against the one before it to each side, 4096 units a turn.
    private static let roll = 1024
    /// 1.5 in Q12
    private static let wide = 6144

    private(set) var kind: LightningBolt.Kind
    private(set) var segments = [LightningBolt.Segment]()
    private(set) var count = LightningBolt.mostSegments

    private let form: LightningBolt.Form
    private let assets: MonsterIncubatorAssets
    /// Where the bolt has to go in the end.
    private let goal: Vector
    private var point: Vector, target: Vector
    private var leg: Leg, hasChosen = false, steps = 0

    init(
        _ kind: LightningBolt.Kind, form: LightningBolt.Form, from start: Vector, to goal: Vector,
        assets: MonsterIncubatorAssets, random: inout CombatRandom
    ) {
        self.kind = kind
        self.form = form
        self.assets = assets
        self.goal = goal
        point = start
        target = goal
        leg =
            switch kind {
            case .fall, .landed: .around
            case .gather: .home
            case .writhe: .about
            case .strike: .up
            }
        lay(random: &random)
    }

    // MARK: - func_800DCDDC

    private mutating func lay(random: inout CombatRandom) {
        var roll = 0
        for index in 0..<LightningBolt.mostSegments {
            let goesOn = goesOn(random: &random)
            var bone = direction(after: segments.last?.bone)
            bone.offset = .zero
            let step = bone.point([0, 0, form.length])
            bone.offset = point &>> 4
            point &+= step

            roll += random.rand16(.radius) % (Self.roll * 2) - Self.roll
            segments.append(LightningBolt.Segment(bone: bone, roll: roll))
            if !goesOn {
                count = index
                return
            }
        }
    }

    // MARK: - func_800DC6DC

    /// Whether another segment follows this one. Moves the target on.
    private mutating func goesOn(random: inout CombatRandom) -> Bool {
        while true {
            switch leg {
            case .around:
                if !hasChosen {
                    hasChosen = true
                    target = assets.anchors[(random.rand16(.steering) >> 4) % assets.anchors.count]
                }
                if isFar(Self.near) { return true }
                leg = .down
                target.y = 0
            case .down:
                if point.y < 0 { return true }
                kind = .landed
                return false
            case .up:
                if !hasChosen {
                    hasChosen = true
                    rise(random: &random)
                }
                if isFar(form.length) { return true }
                turn(to: .over)
            case .over:
                if !hasChosen {
                    hasChosen = true
                    let way = goal &- point
                    let x = scatter(&random), y = random.rand16(.steering) >> 3, z = scatter(&random)
                    target = [goal.x + x - way.x / 8, y - Self.top, goal.z + z - way.z / 8]
                }
                if isFar((form.length * Self.wide) >> 12) { return true }
                turn(to: .onto)
            case .onto:
                target = [goal.x + scatter(&random), 0, goal.z + scatter(&random)]
                // From here on it goes around again, but as if it had already chosen.
                leg = .over
                hasChosen = true
                return isFar(form.length)
            case .home:
                return isFar(form.length / 2)
            case .about:
                steps += 1
                return steps <= Self.writhes
            }
        }
    }

    private mutating func turn(to next: Leg) {
        leg = next
        hasChosen = false
    }

    private mutating func rise(random: inout CombatRandom) {
        let way = goal &- point, distance = distance(way)
        func scatter() -> Int { random.rand16(.steering) >> 2 - 4095 }
        target.x = point.x + way.x / 2 + scatter()
        target.y = Self.height - distance / 4 + scatter()
        target.z = point.z + way.z / 2 + scatter()
    }

    /// Half a metre to each side.
    private func scatter(_ random: inout CombatRandom) -> Int { random.rand16(.steering) >> 3 - 2047 }

    /// `Math_DistanceCheck`
    private func isFar(_ limit: Int) -> Bool { limit < abs(distance(target &- point)) }

    private func distance(_ way: Vector) -> Int {
        assets.root(RootTable.square(way.x) &+ RootTable.square(way.z) &+ RootTable.square(way.y))
    }

    // MARK: - func_800DB6D0

    /// A sine and a cosine, Q12.
    private typealias Turn = (sine: Int, cosine: Int)

    /// Points a segment at the target. It turns only so far from the one before it, and half as far up or down.
    private func direction(after last: CombatBone?) -> CombatBone {
        let way = target &- point
        let across = RootTable.square(way.x) &+ RootTable.square(way.z)
        let flat = assets.root(across), whole = assets.root(RootTable.square(way.y) &+ across)

        let lastYaw: Turn = last.map { (-$0.z.x, $0.x.x) } ?? (0, 4096)
        let lastPitch: Turn = last.map { (-$0.y.z, $0.y.y) } ?? (0, 4096)
        var yaw = flat == 0 ? lastYaw : (Self.divided(way.x, flat), Self.divided(way.z, flat))
        var pitch = whole == 0 ? lastPitch : (-(way.y << 12) / whole, Self.divided(flat, whole))
        if last != nil {
            yaw = limited(yaw, from: lastYaw, by: form.turn)
            pitch = limited(pitch, from: lastPitch, by: form.turn / 2)
        }

        return Self.bone(yaw: yaw, pitch: pitch)
    }

    /// MulMatrix0 of a turn and a tilt. Far away the root goes wrong, and then its limits matter: 16 bits go in, and
    /// what comes out stops there.
    private static func bone(yaw: Turn, pitch: Turn) -> CombatBone {
        func stored(_ value: Int) -> Int { Int(Int16(truncatingIfNeeded: value)) }
        func product(_ a: Int, _ b: Int) -> Int { min(32767, max(-32768, (a * b) >> 12)) }

        let side = stored(yaw.sine), back = stored(-yaw.sine), front = stored(yaw.cosine)
        let up = stored(pitch.sine), down = stored(-pitch.sine), level = stored(pitch.cosine)
        return CombatBone(
            x: [front, product(side, up), product(side, level)], y: [0, level, down],
            z: [back, product(front, up), product(front, level)])
    }

    private static func divided(_ value: Int, _ by: Int) -> Int { (value << 12) / by }

    private func limited(_ turn: Turn, from last: Turn, by limit: Int) -> Turn {
        let start = assets.angle(last.sine, last.cosine)
        // Q12_ANGLE_NORM_S takes half a turn for a negative one.
        let change = (assets.angle(turn.sine, turn.cosine) - start + 2048) & 4095 - 2048
        guard limit < abs(change) else { return turn }

        let angle = start + (change <= 0 ? -limit : limit)
        return (CombatAngles.sine(angle), CombatAngles.sine(angle + 1024))
    }
}
