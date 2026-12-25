import SH1Assets

/// JACK's health and what a hit does to him. A light hit turns him aside,
/// the one that leaves little health knocks him over once per life. He never
/// gets up again and waits on the ground for the finisher.
struct RomperHealth: Sendable {
    /// Without a floor JACK dies between 4 and 8 m below the street.
    private static let abyss = 3000 * 4096
    /// FloorType_None.
    private static let noFloor = 12

    private(set) var amount: Int
    /// Combat_HitApply adds up every contact until JACK's next update.
    private(set) var damage = 0
    /// CharaFlag_Unk2. Harry can finish him with a kick or a stomp.
    private(set) var down = false
    /// See ``CombatEnemy/isCrossedOff``.
    private(set) var isCrossedOff = false
    private var fallen = false
    private var bled = false

    /// Romper_Init. 450 HP, up to 8 less on Easy or more on Normal. The
    /// 15-bit draw never reaches the intended 112.5. Hard gives 675 to 900.
    init(_ difficulty: CombatDifficulty, random: inout CombatRandom) {
        let base = 450 * 4096, roll = random.rand16(.spawn)
        amount =
            switch difficulty {
            case .easy: base - roll
            case .normal: base + roll
            case .hard: ((6144 + roll % 2048) * base) >> 12
            }
    }

    mutating func hit(_ amount: Int) {
        damage += amount
    }

    /// The first half of sharedFunc_800E6420_2_s02, on the PAL poll only.
    mutating func fall(to height: Int, floor: CombatMove, random: inout CombatRandom) {
        guard amount > 0 && floor.material == Self.noFloor else { return }

        if 16384 + random.rand16(.floor) % 16384 < height { damage = Self.abyss }
    }

    /// The second half of sharedFunc_800E6420_2_s02. The hit's direction
    /// has no effect on JACK. True when it took health, for his voice.
    @discardableResult
    mutating func receive(_ jack: inout RomperControl, player: SIMD2<Int>, difficulty: CombatDifficulty) -> Bool {
        defer { damage = 0 }
        guard damage > 0 && amount > 0 else { return false }

        let previous = jack.control
        amount = max(0, amount - damage)
        if amount > (difficulty == .hard ? 400 : 200) * 4096 {
            jack.target = player
            jack.flinch()
        } else if !fallen {
            fallen = true
            jack.control = .tumble
            jack.clock.link(.tumble)
        }

        jack.unseen = 0
        jack.heading = 4096
        // Another Romper may jump as soon as this one is interrupted.
        if jack.control != previous { jack.locked = false }
        return true
    }

    /// Romper_Control_7. The body only counts as dead once it lies still.
    mutating func tumble(
        _ jack: inout RomperControl, delta: Int, assets: RomperAssets,
        difficulty: CombatDifficulty, random: inout CombatRandom
    ) {
        jack.slide(delta: delta, assets: assets)
        guard jack.clock.motion == .prone else { return }

        down = true
        guard amount == 0 && jack.clock.active else { return }

        down = false
        jack.control = .retire
        jack.clock.link(.collapse)
        jack.wait = 0
        isCrossedOff = difficulty.removesEnemy(random: &random)
    }

    /// Romper_Control_8. The body leaves collision once Harry aims elsewhere.
    mutating func retire(
        _ jack: inout RomperControl, at p: SIMD3<Int>, targeted: Bool, random: inout CombatRandom,
        spill: BloodLayout.Emit
    ) {
        if amount == 0 && !targeted {
            amount = -1
            jack.passable = true
        }

        guard jack.speed == 0 && jack.fallSpeed == 0 && !bled else { return }

        bled = true
        spill(.romper, p, jack.yaw, &random)
    }
}
