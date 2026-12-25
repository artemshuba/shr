/// One stay in a weapon phase. Entering a phase replaces the whole value, so
/// nothing latched by the previous phase can leak into the next one.
struct WeaponAction: Sendable {
    let phase: WeaponPhase
    /// A gas tool whose motor already runs skips the starter pull.
    let raisesWarm: Bool
    /// Set until the first player update of the phase.
    var isEntering: Bool
    /// The second press of a melee combo arrived in its window.
    var chains = false
    var hasFired = false
    /// The swing has reached its window and asked for its attack: PlayerFlag_Unk2.
    var requestedAttack = false
    var playedReload = false
    var sweep = MeleeSweep()
    var turn: AimSwitch?
    var raise: AimSteering?

    init(_ phase: WeaponPhase, raisesWarm: Bool = false, isEntering: Bool = true) {
        self.phase = phase
        self.raisesWarm = raisesWarm
        self.isEntering = isEntering
    }
}
