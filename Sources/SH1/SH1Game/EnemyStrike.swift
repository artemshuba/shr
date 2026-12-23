import SH1Assets

/// A hit on Harry, before the damage draw.
struct EnemyStrike {
    /// A strike that stops on contact does all of its damage at once. Q12.
    private static let whole = 4096

    let attack: MeleeSweep.Attack
    /// Every contact of this update. Each one draws its own damage and blood.
    let points: [SIMD3<Float>]
    /// Part of the attack's damage that one contact does. Q12.
    let share: Int
    let sound: CombatCue
    /// A slash that already bled since the last PAL poll only does damage.
    let bleeds: Bool

    init(
        attack: MeleeSweep.Attack, points: [SIMD3<Float>], share: Int, sound: CombatCue, bleeds: Bool = true
    ) {
        self.attack = attack
        self.points = points
        self.share = share
        self.sound = sound
        self.bleeds = bleeds
    }

    init(attack: MeleeSweep.Attack, point: SIMD3<Float>, sound: CombatCue) {
        self.init(attack: attack, points: [point], share: Self.whole, sound: sound)
    }

    /// Combat_HitApply, for one contact.
    func damage(random: inout CombatRandom) -> Int {
        (random.damageQ12(attack.damage) * share) >> 12
    }
}
