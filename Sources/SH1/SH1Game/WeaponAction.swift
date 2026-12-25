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
    /// The shot has left the gun, and its attack is not over yet.
    var isShotOpen = false
    /// PlayerFlag_Unk2. The swing has reached the first key of its window, so it is heard and hits.
    var hasSwung = false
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
