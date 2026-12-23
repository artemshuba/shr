import SH1Assets

/// A hit on Harry, before the damage draw.
struct EnemyStrike {
    let attack: MeleeSweep.Attack
    let point: SIMD3<Float>
    let sound: CombatCue
}
