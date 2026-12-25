import SH1Assets

/// What the Incubator does and how much it can take, func_800E05DC with its states. It runs on the frames of the
/// original.
struct MonsterIncubatorControl: Sendable {
    /// `controlState`
    enum Phase: Int, Sendable {
        /// A scene has it.
        case still = 1
        /// Turns to Harry until it attacks.
        case rests
        case attacks
        /// Raises its arms before it rests.
        case rises
        /// The fight is over.
        case falls
    }

    /// What the fight is like by its difficulty. Q12
    private struct Pace {
        /// The shortest rest, the time that it gathers lightning and the time that it strikes most.
        let rest, gathering, storm: Int
        /// How long it lives once Harry has no rounds left.
        let patience: Int

        static let usual = Pace(rest: 20480, gathering: 10240, storm: 6144, patience: 122_880)
        static let hard = Pace(rest: 8192, gathering: 8192, storm: 10240, patience: 1_228_800)
    }

    /// Q12(30000) and Q12(17995.605)
    private static let health = 122_880_000, easyHealth = 73_710_000
    /// 1.5 s before it gathers its strength, and 0.3 s between the first strike and the storm. Q12
    private static let start = 6144, warning = 1228
    /// 90° a second and 10°, below which it does not turn. 4096 units a turn
    private static let turnRate = 1024, slack = 113
    /// 12°, how well it has to face Harry before it strikes.
    private static let aim = 136
    /// While it attacks it takes so many times the damage.
    private static let weakness = 10
    /// The joints of its hands.
    static let hands = [6, 10]

    private(set) var phase: Phase
    private(set) var step = 0
    /// What is left of the step, Q12 seconds.
    private(set) var timer = 0
    /// 4096 units a turn
    private(set) var yaw: Int
    private(set) var health: Int
    /// How long it still lives while Harry has no rounds, Q12 seconds.
    private(set) var patience: Int
    /// CharaFlag_Hit. It keeps it up, and is weak without it.
    private(set) var isGuarded = true
    /// `someState_F0`, the fight has ended.
    private(set) var isBeaten = false

    private let pace: Pace

    init(_ phase: Phase, yaw: Int, difficulty: CombatDifficulty) {
        self.phase = phase
        self.yaw = yaw
        pace = difficulty == .hard ? .hard : .usual
        health = difficulty == .easy ? Self.easyHealth : Self.health
        patience = pace.patience
    }

    /// func_800DFB74, the start of the fight.
    mutating func begin() {
        phase = .rests
        step = 0
    }

    // MARK: - Damage

    /// func_800DFCE4. Q12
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
        guard health <= 0, !isHarryDead else { return }

        phase = .falls
        step = 0
        health = -1
        isBeaten = true
    }

    // MARK: - Update order

    /// func_800E05DC and func_800E08E4. The first step of a phase follows at once.
    ///
    /// - Parameters:
    ///   - bearing: Where Harry is, 4096 units a turn.
    ///   - floats: Whether it has raised its arms.
    mutating func act(_ delta: Int, bearing: Int, floats: Bool, random: inout CombatRandom) {
        perform(delta, bearing: bearing, floats: floats, random: &random)
        if step == 0 { perform(delta, bearing: bearing, floats: floats, random: &random) }
        yaw = GroanerMovement.signed(yaw)
    }

    private mutating func perform(_ delta: Int, bearing: Int, floats: Bool, random: inout CombatRandom) {
        switch phase {
        case .still: break
        case .rests: rest(delta, bearing: bearing, random: &random)
        case .attacks: prepare(delta, bearing: bearing)
        case .rises:
            if step == 0 {
                step = 1
            } else if floats {
                begin()
            }
        case .falls: step = 1
        }
    }

    /// func_800E0528
    private mutating func rest(_ delta: Int, bearing: Int, random: inout CombatRandom) {
        guard step > 0 else {
            timer = pace.rest + random.rand16(.enemyState) % 8192
            step = 1
            return
        }

        turn(to: bearing, delta: delta)
        if step == 2 {
            phase = .attacks
            step = 0
        } else if timer <= 0 {
            step = 2
        }
        timer -= delta
    }

    /// func_800DFF60 without the joints
    private mutating func prepare(_ delta: Int, bearing: Int) {
        guard step > 0 else {
            step = 1
            timer = Self.start
            isGuarded = false
            return
        }

        turn(to: bearing, delta: delta)
        if step == 5 {
            begin()
            isGuarded = true
        }
    }

    /// func_800DFE10
    private mutating func turn(to bearing: Int, delta: Int) {
        let error = GroanerMovement.signed(bearing - yaw)
        guard abs(error) > Self.slack else { return }

        let turn = (delta * Self.turnRate) >> 12
        yaw += error > 0 ? turn : -turn
    }

    // MARK: - Lightning

    /// func_800DFF60 with the joints. Lightning gathers, then strikes where Harry goes.
    ///
    /// - Parameters:
    ///   - hands: Where they are, native Q12.
    ///   - chest: Harry's, native Q8.
    mutating func attack(
        _ delta: Int, bearing: Int, hands: [SIMD3<Int>], chest: SIMD3<Int>, lightning: inout Lightning,
        assets: MonsterIncubatorAssets, random: inout CombatRandom
    ) {
        guard phase == .attacks, (1...4).contains(step) else { return }

        for (joint, hand) in zip(Self.hands, hands) {
            if step < 4, random.rand16(.decision) & (step == 1 ? 0xf0 : 0xfc) == 0 {
                lightning.gather(at: hand, joint: joint, assets: assets, random: &random)
            }
            switch step {
            case 2:
                if random.rand16(.decision) & 0x30 == 0 {
                    lightning.writhe(from: hand, to: hand, assets: assets, random: &random)
                }
            case 3, 4:
                if random.rand16(.decision) & (step == 3 ? 0x30 : 0x70) == 0 {
                    lightning.strike(from: hand, at: chest, assets: assets, random: &random)
                }
            default: break
            }
        }
        if step > 1, random.rand16(.decision) & 0xfc == 0, let hand = hands.last {
            lightning.fall(from: hand, assets: assets, random: &random)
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
