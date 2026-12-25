import SH1Assets

/// A Stalker's health, what a hit does to it, and its time on the ground.
/// Lying down does not kill it. Above a limit it gets up again.
struct StalkerHealth: Sendable {
    /// Q12 HP, set by Stalker_Update.
    private struct Limits {
        let full: Int
        /// At or below this a hit knocks it over, and it cannot get up.
        let weak: Int
        /// Gained every second.
        let recovery: Int
        /// Damage within a short time that makes it react.
        let stagger: Int

        init(_ difficulty: CombatDifficulty, toughened: Bool) {
            let points: (full: Int, weak: Int, recovery: Int, stagger: Int) =
                switch difficulty {
                case .easy: (350, 100, 0, 35)
                case .normal: (350, 100, 3, 50)
                case .hard: (600, 180, 6, 100)
                }
            // Stalker_Init in MAP6_S03. `weak` and `stagger` stay as they are.
            full = points.full * (toughened && difficulty != .easy ? 6144 : 4096)
            weak = points.weak * 4096
            recovery = points.recovery * 4096
            stagger = points.stagger * 4096
        }
    }

    /// Strain fades by 20 HP a second.
    private static let relief = 20 * 4096
    /// A push becomes speed divided by this Q12 weight. A lying body is harder to move.
    private static let weight = 6144, lyingWeight = 49152
    /// The body disappears once `rest` passes this. The original drops the
    /// remainder of every step, so it takes 4.1 s at 25 Hz and 4.3 s at 120 Hz.
    private static let remains = 4096

    /// Zero until Harry stops aiming at the body, then -1.
    private(set) var amount: Int
    /// health_110. Recovery stops here. Every hit lowers it by a quarter of its damage.
    private(set) var cap: Int
    /// timer_10C, the damage taken lately.
    private(set) var strain = 0
    /// Combat_HitApply adds up every contact until the next update.
    private(set) var damage = 0
    private(set) var push = SIMD3<Int>.zero
    /// timer_C6, the time since the body settled. Q12 units of 4 s.
    private(set) var rest = 0
    /// See ``CombatEnemy/isCrossedOff``.
    private(set) var isCrossedOff = false
    /// Flag_9. The body lies still.
    private var settled = false
    private let limits: Limits
    private let keepsBody: Bool

    /// How much of the body is gone, from 0 to 1. WorldGfx_CharaDraw takes it off the tint.
    var fade: Float { min(Float(rest) / Float(Self.remains), 1) }
    /// The map no longer holds the body. Mumblers stay.
    var gone: Bool { rest > Self.remains }

    init(_ difficulty: CombatDifficulty, map: StalkerMap) {
        limits = Limits(difficulty, toughened: map.toughened)
        keepsBody = map.keepsBody
        amount = limits.full
        cap = limits.full
    }

    /// `push` is the native impulse of the contact.
    mutating func hit(_ amount: Int, push: SIMD3<Int>) {
        damage += amount
        self.push &+= push
    }

    /// sharedFunc_800D3308, the first step of an update. True when the Stalker
    /// cries out, which it does even if the damage is dropped.
    mutating func receive(_ stalker: inout StalkerControl, at p: SIMD3<Int>, player: SIMD3<Int>, delta: Int) -> Bool {
        defer {
            damage = 0
            push = .zero
        }
        strain = max(0, strain - (delta * Self.relief) >> 12)
        guard amount > 0 else { return false }

        let cries = damage > 0
        if stalker.invulnerable { damage = 0 }
        amount = min(amount + (delta * limits.recovery) >> 12, cap)
        guard damage > 0 else { return cries }

        amount = max(0, amount - damage)
        cap -= damage >> 2
        stalker.hostile = true
        stalker.aware = true

        let lying = stalker.state == .down
        stalker.shove(push, weight: lying ? Self.lyingWeight : Self.weight)
        strain += damage
        guard strain >= limits.stagger || (!lying && amount <= limits.weak) else { return cries }

        strain = 0
        let behind = stalker.isBehind(player, from: p)
        stalker.react(behind: behind, weak: amount <= limits.weak)
        return cries
    }

    /// Stalker_Control_9
    mutating func lie(
        _ stalker: inout StalkerControl, step: CombatStep, assets: StalkerAssets, difficulty: CombatDifficulty,
        random: inout CombatRandom
    ) {
        if amount < limits.weak { stalker.helpless = true }
        stalker.slump(delta: step.delta, assets: assets)
        guard let pose = stalker.restingPose else { return }

        if amount == 0 && stalker.speed == 0 {
            stalker.die(in: pose)
            isCrossedOff = difficulty.removesEnemy(random: &random)
        } else if amount > limits.weak && step.control > 0 && random.rand16(.decision) & 7 == 0
            && stalker.slide == nil
        {
            stalker.beginRise(from: pose)
        }
    }

    /// Stalker_Control_10. The body leaves collision once Harry aims elsewhere.
    /// Returns the pool of a body that has just settled and starts to bleed.
    mutating func retire(_ stalker: inout StalkerControl, targeted: Bool, delta: Int) -> BloodLayout? {
        stalker.coast(delta: delta)
        if amount == 0 {
            stalker.helpless = false
            if !targeted { amount = -1 }
        }

        var pool: BloodLayout?
        if !settled && stalker.speed == 0 && !stalker.falling, let pose = stalker.finalPose {
            settled = true
            pool = keepsBody ? pose.pool : nil
        }
        if settled && !keepsBody { rest += delta >> 2 }
        return pool
    }
}
