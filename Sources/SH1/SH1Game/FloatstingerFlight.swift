import SH1Assets

/// Where the moth is and how it flies, func_800D4A3C, func_800D48A4 and func_800D41F0.
///
/// Positions are native Q12, speeds Q12 metres a second, angles 4096 units a turn.
struct FloatstingerFlight: Sendable {
    /// What it can do. An angry moth is faster.
    private struct Limits {
        static let calm = Self(turn: 1024, push: 6144, least: 8192, up: (3276, 4096), down: (7372, 12288))
        static let angry = Self(turn: 1536, push: 10240, least: 14336, up: (12288, 20480), down: (18432, 36864))

        /// The fastest turn, and what a second adds to a turn.
        let turn: Int
        /// What a second adds to the speed, and the lowest speed.
        let push, least: Int
        /// What a second adds on the way up and down, and the highest speed.
        let up, down: (rate: Int, limit: Int)
    }

    /// Farther away than this it looks where it flies, 6.5 m.
    private static let farAway = 26624
    /// Nearer than this it slows down, 4 m, and here it has arrived.
    private static let nearby = 16384, arrival = 204
    /// The same for the height: a metre and 2 cm.
    private static let nearHeight = 4096, sameHeight = 81
    /// How far it looks for a wall, 3.5 m.
    private static let lookahead = 14336
    /// It slows down more if it flies past its goal by more than this.
    private static let sideways = 512
    /// How long it keeps to a way around a wall, 0.4 s and up to 0.6 s more.
    private static let detourTime = 1638, detourSpread = 2457
    /// The ways that it tries: steps to both sides, with some chance in each.
    private static let detours = 8, detourStep = 256, detourChance = 64
    /// The keys a second of its wings at rest, in a turn, and what the turn and the speed add.
    private static let restRate = 13 * 4096, turningRate = 21 * 4096, turnGain = 24 * 4096, fastest = 15 * 4096

    var position: SIMD3<Int>
    private(set) var yaw: Int
    private(set) var heading: Int
    var speed = 0
    private(set) var fallSpeed = 0
    /// How fast the wings beat, keys a second in Q12.
    private(set) var wingRate = restRate
    /// field_EE, units a second.
    private var turnRate = 0
    /// Whether the last look at the goal has left it turning.
    private var isTurning = false
    /// field_10C and field_10E: the last way around a wall and how long it counts.
    private var detour = 0, detourLeft = 0

    init(at position: SIMD3<Int>, yaw: Int) {
        self.position = position
        self.yaw = yaw
        heading = yaw
    }

    /// Math_Vector2MagCalcSafeQ6
    static func length(_ x: Int, _ z: Int) -> Int {
        let x = x >> 6, z = z >> 6
        return CombatRoot.whole(x * x + z * z) << 6
    }

    /// The original keeps some speeds in 16 bits.
    private static func short(_ value: Int) -> Int { Int(Int16(truncatingIfNeeded: value)) }

    // MARK: - Steps between two looks

    /// The turn goes on until the next look.
    mutating func turn(_ meter: PollMeter) {
        if isTurning { yaw = GroanerMovement.signed(yaw + meter.amount(turnRate)) }
    }

    /// A scene puts it somewhere.
    mutating func stage(at point: SIMD3<Int>, yaw: Int) {
        position = point
        self.yaw = yaw
    }

    /// It flies on without a turn until it looks at a goal again.
    mutating func keepCourse() { isTurning = false }

    /// It stops where it is and does not turn.
    mutating func hold() {
        speed = 0
        keepCourse()
    }

    mutating func rest() {
        hold()
        turnRate = 0
        restWings()
    }

    mutating func restWings() { wingRate = Self.restRate }

    /// The hit in func_800D2B90 slows it down.
    mutating func brake(_ meter: PollMeter, isAngry: Bool) {
        let limits = isAngry ? Limits.angry : .calm
        keepCourse()
        speed = max(speed - meter.amount(limits.push), 0)
        fallSpeed =
            fallSpeed > 0
            ? max(fallSpeed - meter.amount(limits.down.rate), 0) : min(fallSpeed - meter.amount(-limits.up.rate), 0)
    }

    // MARK: - Steering

    /// One look at the goal.
    /// - Parameters:
    ///   - goal: Where it wants to be.
    ///   - facing: Where it looks once it is close.
    mutating func steer(
        to goal: SIMD3<Int>, facing: Int, isAngry: Bool, lowest: Int, roof: FloatstingerRoof, view: FloatstingerView,
        meter: PollMeter, random: inout CombatRandom
    ) {
        let limits = isAngry ? Limits.angry : .calm, delta = view.step.control
        let offset = goal &- position, distance = Self.length(offset.x, offset.z)
        let way = CombatAngles.angle(offset.x, offset.z)
        turn(to: distance > Self.farAway ? way : facing, facing: facing, isAngry: isAngry, delta: delta, meter: meter)

        let aim = self.aim(
            along: way, distance: min(distance, Self.lookahead), lowest: lowest, roof: roof, view: view, random: &random
        )
        accelerate(along: aim, limits: limits, isAngry: isAngry, delta: delta)
        arrive(goal, distance: distance, way: way)
        climb(to: goal.y, limits: limits, delta: delta)
        beat()
    }

    private mutating func turn(to angle: Int, facing: Int, isAngry: Bool, delta: Int, meter: PollMeter) {
        let limit = (isAngry ? Limits.angry : .calm).turn, change = (delta * limit) >> 12
        let error = GroanerMovement.signed(angle - yaw), step = (turnRate * delta) >> 12
        isTurning = abs(error) > abs(isAngry ? (step * 3) >> 4 + 1 : step >> 1 + 1)
        if isTurning {
            turnRate = error > 0 ? min(limit, turnRate + change) : max(-limit, turnRate - change)
            turn(meter)
        } else {
            yaw = facing
            turnRate = turnRate > 0 ? max(0, turnRate - change * 2) : min(0, turnRate + change * 2)
        }
    }

    /// The way to the goal, or one around the roof.
    private mutating func aim(
        along way: Int, distance: Int, lowest: Int, roof: FloatstingerRoof, view: FloatstingerView,
        random: inout CombatRandom
    ) -> Int {
        let step = GroanerMovement.offset(distance, along: way)
        guard roof.push(position &+ [step.x, 0, step.y], lowest: lowest, yaw: yaw) != nil else {
            detourLeft = 0
            return way
        }

        if detourLeft != 0 {
            detourLeft = max(detourLeft - view.step.control, 0)
        } else {
            detour = openWay(from: way, distance: distance, lowest: lowest, view: view, random: &random)
            detourLeft = Self.detourTime + random.rand16(.steering) % Self.detourSpread
        }
        return detour
    }

    /// func_800D48A4. It looks to both sides in turns, starting with either.
    private func openWay(
        from way: Int, distance: Int, lowest: Int, view: FloatstingerView, random: inout CombatRandom
    ) -> Int {
        let first = random.rand16(.steering) & 0xff < 0x80 ? 0 : 1, start = position &+ [0, lowest, 0]
        for index in first..<(first + Self.detours) {
            let isOdd = !index.isMultiple(of: 2), chance = random.rand16(.steering) % Self.detourChance
            let angle = Self.detourStep << ((index + (isOdd ? 1 : 2)) >> 1) + chance
            let turn = isOdd ? angle : -angle, ray = GroanerMovement.offset(distance, along: way + turn)
            if !view.isBlocked(start, [ray.x, 0, ray.y]) { return GroanerMovement.signed(way + turn) }
        }

        return way
    }

    /// It keeps its speed along an axis only while it pushes that way.
    private mutating func accelerate(along aim: Int, limits: Limits, isAngry: Bool, delta: Int) {
        let push = GroanerMovement.offset((delta * limits.push) >> 12, along: aim)
        let drift = GroanerMovement.offset(speed, along: heading), way = GroanerMovement.offset(4096, along: heading)
        func sum(_ push: Int, _ drift: Int, _ way: Int) -> Int {
            Self.short(push + (push * way > 0 ? drift : drift >> (isAngry ? 3 : 2)))
        }

        let x = sum(push.x, drift.x, way.x), z = sum(push.y, drift.y, way.y)
        heading = CombatAngles.angle(x, z)
        speed = max(Self.length(x, z), limits.least)
    }

    private mutating func arrive(_ goal: SIMD3<Int>, distance: Int, way: Int) {
        guard distance < Self.nearby else { return }
        guard distance >= Self.arrival else {
            speed = 0
            heading = yaw
            position.x = goal.x
            position.z = goal.z
            return
        }

        speed = (speed + speed * distance / Self.nearby) >> 1
        let error = abs(GroanerMovement.signed(way - heading))
        if error > Self.sideways { speed = (speed * (error * 2 + Self.sideways)) >> 12 }
    }

    private mutating func climb(to height: Int, limits: Limits, delta: Int) {
        let way = height - position.y
        guard abs(way) > Self.sameHeight else {
            fallSpeed = 0
            position.y = height
            return
        }

        fallSpeed =
            way < 0
            ? max(-limits.up.limit, fallSpeed + (delta * -limits.up.rate) >> 12)
            : min(limits.down.limit, fallSpeed + (delta * limits.down.rate) >> 12)
        if abs(way) < Self.nearHeight { fallSpeed = (fallSpeed + fallSpeed * abs(way) / Self.nearHeight) >> 1 }
    }

    /// func_800D41F0. The faster it flies or turns, the faster the wings.
    private mutating func beat() {
        let way = GroanerMovement.offset(speed, along: heading)
        let x = Self.short(way.x) >> 6, y = Self.short(fallSpeed) >> 6, z = Self.short(way.y) >> 6
        let speed = Self.short(CombatRoot.whole(x * x + y * y + z * z) << 6)
        let flying = ((speed * (Self.fastest - speed)) >> 12) >> 1 + Self.restRate
        let turning = turnRate == 0 ? Self.restRate : (abs(turnRate) * Self.turnGain) >> 12 + Self.turningRate
        wingRate = max(flying, turning)
    }
}
