import SH1Assets

/// The light of a dark street with the flashlight, WorldEnv_Update for maps that pair presets 6 and 3.
package struct NightLight: Sendable {
    /// How fast the light fades between the two environments, a quarter of a second for the whole way.
    private static let fade = 4
    /// A shot adds this to the flashlight, 0.3 in Q12.
    private static let shotGain = 1228
    private static let full = 4096

    /// The original starts with the flashlight on.
    package var isOn = true
    /// How far the flashlight has come on, Q12.
    private var ramp = Self.full
    /// The flash of a shot lights one PAL frame, so exactly one poll of the enemies falls into it.
    private var isLitByShot = false
    private var shotEnds = false

    /// What the street looks like now.
    package var environment: LightEnvironment {
        let current = LightEnvironment.off.mixed(with: .on, weight: ramp)
        guard isLitByShot else { return current }

        return current.isDark ? .shot : current.brightened(by: Self.shotGain)
    }

    /// The snow changes with the switch, without the fade.
    package var snow: SIMD3<Int> { isOn ? [48, 48, 48] : [16, 16, 24] }

    var enemyLight: EnemyLight { environment.isDark ? .dark : .lamp }

    /// - Parameter flash: Whether the previous update drew a new muzzle flash.
    mutating func advance(_ step: CombatStep, flash: Bool) {
        let change = step.delta * Self.fade
        ramp = min(Self.full, max(0, ramp + (isOn ? change : -change)))

        if shotEnds { isLitByShot = false }
        if flash { isLitByShot = true }
        shotEnds = step.control > 0
    }
}
