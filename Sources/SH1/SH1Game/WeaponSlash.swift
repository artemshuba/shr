import SH1Assets

/// Combat_AttackUpdate for a slash of Harry's: the knife, the axe, the katana and both gas tools. It passes through
/// everything in its way and spreads damage and push over its window, down to the last partial interval. Rewinding a
/// loop resets the line history but retains the previous time for the first scale.
struct WeaponSlash: Sendable {
    struct Result {
        let scale, damage, shock: Int
        let hits: [MeleeSweep.Impact]

        func roll(aware: Bool, random: inout CombatRandom) -> Int {
            let amount = random.damageQ12(damage) * (aware ? 1 : 4)
            return (amount * scale) >> 12
        }
    }

    /// What a running motor adds to every contact.
    private static let motorDamage = 200

    private var sweep = MeleeSweep()
    /// The next swing of a combo took over before this window ended.
    private var isCarried = false
    /// Whether the weapon has asked for this attack and its window has not ended since.
    private(set) var isActive = false
    private(set) var checked = 0
    private(set) var finished = false
    private(set) var flags = 0
    /// Slots that already bled since the last PAL poll. Every contact of an
    /// update bleeds, and a higher rate makes more updates for the same damage.
    /// Blood waits for the next poll, which keeps near the original's amount.
    var bled = 0

    /// CharaAttackState_Requested. The next check starts a new line.
    mutating func request() {
        isActive = true
        sweep = MeleeSweep()
    }

    /// The link into the next swing of a combo is over within one PAL update, too soon for the attack to go idle. It
    /// goes on with the enemies that it has struck and with its old hit cursor, so the first PAL interval of the next
    /// window deals nothing. Only the katana is still cutting then.
    mutating func carry() {
        isCarried = true
    }

    mutating func advance(
        _ attack: MeleeSweep.Attack, powered: Bool, time: Int, isPoll: Bool = true, player: SIMD3<Float>,
        hand: SIMD3<Float>, tip: SIMD3<Float>, trace: CombatTrace
    ) -> Result? {
        let count = powered ? Self.poweredKeys(attack) : attack.window.count - 1
        let start = powered ? 0 : attack.window.lowerBound * 4096
        let end = start + count * 4096
        if finished || time < checked { sweep = MeleeSweep() }
        checked = min(end, max(start, checked))
        guard time >= start else { return nil }

        let current = min(end, time)
        let scale = isCarried ? 0 : max(0, current - checked) / (count * MeleeSweep.steps)
        if isPoll { isCarried = false }

        let base = damage(of: attack, powered: powered)
        let shock = (attack.shock * scale) >> 12
        let hits = sweep.slash(attack, shock: shock, player: player, hand: hand, tip: tip, trace: trace)
        // The Finished branch leaves the previous hit cursor in place.
        finished = time >= end
        if finished { isActive = false } else { checked = current }
        for hit in hits { flags |= hit.mask }
        return Result(scale: scale, damage: base, shock: shock, hits: hits)
    }

    private func damage(of attack: MeleeSweep.Attack, powered: Bool) -> Int {
        guard attack.isGasPowered else { return attack.damage }

        // Combat_HitApply 1252 compares the previous Q12 cursor
        // directly with whole keys. Keep the original mixed units.
        let inWindow = (attack.window.lowerBound..<attack.window.upperBound).contains(checked)
        return (inWindow ? attack.damage : 0) + (powered ? Self.motorDamage : 0)
    }

    /// Combat_HitWindowLengthGet while the motor runs.
    private static func poweredKeys(_ attack: MeleeSweep.Attack) -> Int {
        switch attack.rawValue {
        case 2: 13
        case 15: 15
        default: 18
        }
    }
}
