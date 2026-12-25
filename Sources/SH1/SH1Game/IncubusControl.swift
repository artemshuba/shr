import SH1Assets

/// What the Incubus does and how much it can take, func_800DEC74 with its states. It runs on the frames of the
/// original.
struct IncubusControl: Sendable {
    /// `controlState`
    enum Phase: Int, Sendable {
        /// Writhes in the scene after the fight, then keeps still.
        case dies = 3
        case lies = 5
        case attacks = 7
        /// Turns to Harry until it attacks.
        case rests = 11
        /// The fight is over. It hovers until the scene begins.
        case falters
        case hovers
    }

    /// What the fight is like by its difficulty. Q12
    private struct Pace {
        /// The shortest rest, the time that it gathers lightning and the time that it strikes most.
        let rest, gathering, storm: Int
        /// How long it lives once Harry has no rounds left.
        let patience: Int

        static let usual = Pace(rest: 20480, gathering: 10240, storm: 8192, patience: 122_880)
        static let hard = Pace(rest: 8192, gathering: 4096, storm: 12288, patience: 1_228_800)
    }

    /// Q12(40000) and Q12(30000)
    private static let health = 163_840_000, easyHealth = 122_880_000
    /// It is over below 20 points, Q12.
    private static let least = 81920
    /// 1.5 s before it gathers its strength, and 0.3 s between the first strike and the storm. Q12
    private static let start = 6144, warning = 1228
    /// Half a second between its last hit and the scene. Q12
    private static let faltering = 2048
    /// 120° a second and 10°, below which it does not turn. 4096 units a turn
    private static let turnRate = 1365, slack = 113
    /// 12°, how well it has to face Harry before it strikes.
    private static let aim = 136
    /// While it attacks it takes so many times the damage.
    private static let weakness = 10
    /// 4.5 in Q12, the flash where lightning writhes.
    private static let flash = 18432
    /// The joint that all of the lightning comes from.
    static let source = 2

    private(set) var phase: Phase
    private(set) var step = 0
    /// What is left of the step, Q12 seconds. It counts up as it dies.
    private(set) var timer = 0
    /// 4096 units a turn
    private(set) var yaw: Int
    private(set) var health: Int
    /// How long it still lives while Harry has no rounds, Q12 seconds.
    private(set) var patience: Int
    /// CharaFlag_Hit. It keeps it up, and is weak without it.
    private(set) var isGuarded = true
    /// `someState_F0`, it has had its last hit.
    private(set) var isBeaten = false

    /// Whether its lightning still goes on, func_800DF074.
    var runsLightning: Bool {
        switch phase {
        case .attacks, .rests, .falters: true
        case .dies, .lies, .hovers: false
        }
    }

    private let pace: Pace

    /// func_800DEA54, the start of the fight.
    init(yaw: Int, difficulty: CombatDifficulty) {
        phase = .rests
        self.yaw = yaw
        pace = difficulty == .hard ? .hard : .usual
        health = difficulty == .easy ? Self.easyHealth : Self.health
        patience = pace.patience
    }

    /// func_800DD9F8, the scene after the fight.
    mutating func die() { enter(.dies) }

    /// The track of the scene turns it.
    mutating func face(_ yaw: Int) { self.yaw = yaw }

    private mutating func enter(_ phase: Phase) {
        self.phase = phase
        step = 0
    }

    // MARK: - Damage

    /// func_800DDBBC. Q12
    mutating func take(_ damage: Int, delta: Int, hasRounds: Bool, isHarryDead: Bool) {
        guard !isBeaten else { return }

        var damage = damage
        if patience < 0 {
            health = 0
            damage = 1
        }
        if !hasRounds { patience -= delta }
        if !isGuarded { damage *= Self.weakness }
        guard damage > 0 else { return }

        health = max(0, health - damage)
        guard health < Self.least, !isHarryDead else { return }

        health = 0
        isBeaten = true
        enter(.falters)
    }

    // MARK: - Update order

    /// func_800DEC74 and func_800DF044. The first step of a phase follows at once.
    ///
    /// - Parameters:
    ///   - bearing: Where Harry is, 4096 units a turn.
    ///   - rests: Whether its body has come to rest after its death.
    /// - Returns: The motion that begins.
    mutating func act(_ delta: Int, bearing: Int, rests: Bool, random: inout CombatRandom) -> IncubusMotion? {
        let first = perform(delta, bearing: bearing, rests: rests, random: &random)
        let second = step == 0 ? perform(delta, bearing: bearing, rests: rests, random: &random) : nil
        yaw = GroanerMovement.signed(yaw)
        return second ?? first
    }

    private mutating func perform(
        _ delta: Int, bearing: Int, rests: Bool, random: inout CombatRandom
    ) -> IncubusMotion? {
        switch phase {
        case .dies: return writhe(delta, rests: rests)
        case .lies:
            guard step == 0 else { return nil }

            step = 1
            return .rests
        case .attacks: prepare(delta, bearing: bearing)
        case .rests: rest(delta, bearing: bearing, random: &random)
        case .falters: return falter(delta)
        case .hovers:
            guard step == 0 else { return nil }

            step = 1
            return .flies
        }
        return nil
    }

    /// func_800DDDD8. Nothing hangs on its steps.
    private mutating func writhe(_ delta: Int, rests: Bool) -> IncubusMotion? {
        guard step > 0 else {
            timer = 0
            step = 1
            return .dies
        }

        // 1.5 s, and one more second for each further step.
        if step < 5, timer >= step * 4096 + 2048 { step += 1 }
        if rests { enter(.lies) }
        timer += delta
        return nil
    }

    /// func_800DEAF4 with func_800DEA90
    private mutating func rest(_ delta: Int, bearing: Int, random: inout CombatRandom) {
        guard step > 0 else {
            timer = pace.rest + random.rand16(.enemyState) % 8192
            step = 1
            return
        }

        turn(to: bearing, delta: delta)
        if step == 2 {
            enter(.attacks)
        } else if timer <= 0 {
            step = 2
        }
        timer -= delta
    }

    /// func_800DE2A4 without the joints
    private mutating func prepare(_ delta: Int, bearing: Int) {
        guard step > 0 else {
            step = 1
            timer = Self.start
            isGuarded = false
            return
        }

        turn(to: bearing, delta: delta)
        if step == 5 {
            enter(.rests)
            isGuarded = true
        }
    }

    /// func_800DEBA8
    private mutating func falter(_ delta: Int) -> IncubusMotion? {
        guard step > 0 else {
            timer = Self.faltering
            step = 1
            return .flies
        }

        if timer < 0 { enter(.hovers) }
        timer -= delta
        return nil
    }

    /// func_800DDCC4
    private mutating func turn(to bearing: Int, delta: Int) {
        let error = GroanerMovement.signed(bearing - yaw)
        guard abs(error) > Self.slack else { return }

        let turn = (delta * Self.turnRate) >> 12
        yaw += error > 0 ? turn : -turn
    }

    // MARK: - Lightning

    /// func_800DE2A4 with the joints. Lightning gathers, then strikes where Harry goes.
    ///
    /// - Parameters:
    ///   - source: Where the lightning comes from, native Q12.
    ///   - chest: Harry's, native Q8.
    mutating func attack(
        _ delta: Int, bearing: Int, source: SIMD3<Int>, chest: SIMD3<Int>, lightning: inout Lightning,
        assets: LightningAssets, random: inout CombatRandom
    ) {
        guard phase == .attacks, (1...4).contains(step) else { return }

        func happens(_ mask: Int) -> Bool { random.rand16(.decision) & mask == 0 }
        func gather() { lightning.gather(at: source, joint: Self.source, assets: assets, random: &random) }
        func strike() { lightning.strike(from: source, at: chest, assets: assets, random: &random) }

        switch step {
        case 1:
            if happens(0xf0) { gather() }
        case 2:
            if happens(0xf0) { gather() }
            if happens(0x10) {
                lightning.writhe(from: source, to: source, assets: assets, random: &random)
                lightning.flash(at: source, size: Self.flash)
            }
        case 3:
            if happens(0x10) { strike() }
        default:
            if happens(0x51) { strike() }
        }
        if step > 1, happens(0xfc) {
            lightning.fall(from: source, assets: assets, random: &random)
            if step == 3 { gather() }
        }
        passStep(delta, isAimed: abs(GroanerMovement.signed(bearing - yaw)) < Self.aim)
    }

    private mutating func passStep(_ delta: Int, isAimed: Bool) {
        if timer < 0 {
            switch step {
            case 1: timer = pace.gathering
            case 2:
                // It waits until it faces him.
                guard isAimed else { break }

                timer = Self.warning
                step += 1
                return
            case 3: timer = pace.storm
            default: break
            }
            if step != 2 { step += 1 }
        }
        timer -= delta
    }
}
