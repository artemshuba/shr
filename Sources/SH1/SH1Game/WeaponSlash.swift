import SHCore
import SH1Assets

/// The slashes of Harry's weapons in Combat_AttackUpdate: knife, katana, axe, chainsaw and drill.
///
/// A contact does not end a slash. Every update of the window checks again and deals its share of the
/// damage by the animation time that passed, including the last partial interval.
struct WeaponSlash: Sendable {
    /// The contacts of one update.
    struct Result {
        let scale, damage, shock: Int
        let hits: [MeleeSweep.Impact]

        func roll(aware: Bool, random: inout CombatRandom) -> Int {
            let amount = random.damageQ12(damage) * (aware ? 1 : 4)
            return (amount * scale) >> 12
        }
    }

    /// `CharaAttackState`. An attack that waits for its window stays requested.
    private enum State {
        case idle, requested, active, finished
    }

    /// A running motor adds this much damage before the roll.
    private static let motorDamage = 200

    /// How far the checks have got, Q12 keys from the start of the row.
    private(set) var checked = 0
    /// The slots that this attack has hit.
    private(set) var flags = 0
    /// The slots that the swing before a follow-up had hit when it was cut short.
    private(set) var carried = 0
    /// Slots that already bled since the last PAL poll. Every contact of an
    /// update bleeds, and a higher rate makes more updates for the same damage.
    /// Blood waits for the next poll, which keeps near the original's amount.
    var bled = 0
    /// Slots that the weapon caught unaware since the last PAL poll. The enemy notices Harry on its
    /// own update, so in the original the whole share of the first update counts four times.
    var surprised = 0
    private var state = State.idle
    private var sweep = MeleeSweep()

    var finished: Bool { state == .finished }
    var isOver: Bool { state == .idle || state == .finished }

    /// Starts an attack. The cursor of the previous one stays until ``advance(_:powered:time:player:hand:tip:trace:)``.
    mutating func request() {
        state = .requested
    }

    /// Drops the attack while the row links in.
    ///
    /// A link lasts less than one update of the original, so a follow-up that cuts a swing short goes on
    /// with the same attack there. The enemies that it has hit get no second impact sound.
    mutating func link() {
        let struck = state == .active ? flags : carried
        self = WeaponSlash()
        carried = struck
    }

    /// Checks the time that the animation has reached. Rewinding a loop resets the line history but
    /// retains the previous time for the first scale.
    mutating func advance(
        _ attack: MeleeSweep.Attack, powered: Bool, time: Int, player: SIMD3<Float>,
        hand: SIMD3<Float>, tip: SIMD3<Float>, trace: CombatTrace
    ) -> Result? {
        guard !isOver else {
            checked = 0
            flags = 0
            return nil
        }

        let count = powered ? attack.poweredKeys : attack.window.count - 1
        let start = powered ? 0 : attack.window.lowerBound * 4096
        let end = start + count * 4096
        if time < checked { state = .requested }
        if state == .requested { sweep = MeleeSweep() }
        checked = min(end, max(start, checked))
        guard time >= start else { return nil }

        let current = min(end, time)
        let scale = max(0, current - checked) / (count * MeleeSweep.steps)
        let damage = baseDamage(of: attack, powered: powered)
        let shock = (attack.shock * scale) >> 12
        let hits = sweep.slash(attack, shock: shock, player: player, hand: hand, tip: tip, trace: trace)
        // The Finished branch leaves the previous hit cursor in place.
        state = time >= end ? .finished : .active
        if !finished { checked = current }
        for hit in hits { flags |= hit.mask }

        return Result(scale: scale, damage: damage, shock: shock, hits: hits)
    }

    private func baseDamage(of attack: MeleeSweep.Attack, powered: Bool) -> Int {
        guard attack.isMotorized else { return attack.damage }

        // Combat_HitApply 1252 compares the previous Q12 cursor
        // directly with whole keys. Keep the original mixed units.
        let inWindow = (attack.window.lowerBound..<attack.window.upperBound).contains(checked)
        return (inWindow ? attack.damage : 0) + (powered ? Self.motorDamage : 0)
    }
}
