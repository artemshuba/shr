import SH1Assets

/// The light of a dark street with the flashlight, WorldEnv_Update for maps that pair presets 6 and 3.
package struct NightLight: Sendable {
    /// How fast the light fades between the two environments, a quarter of a second for the whole way.
    private static let fade = 4
    /// A shot adds this to the flashlight, 0.3 in Q12.
    private static let shotGain = 1228
    private static let full = 4096
    /// The color of the snow with and without the flashlight.
    package static let litSnow = SIMD3<Int>(48, 48, 48), darkSnow = SIMD3<Int>(16, 16, 24)

    /// The original starts with the flashlight on.
    package var isOn = true
    /// How far the flashlight has come on, Q12.
    private var ramp = Self.full
    /// The flash of a shot lights one PAL frame, so exactly one poll of the enemies falls into it.
    private var isLitByShot = false
    private var shotEnds = false

    /// What the street looks like now.
    package var environment: LightEnvironment {
        guard isLitByShot else { return steady }

        return steady.isDark ? .shot : steady.brightened(by: Self.shotGain)
    }

    /// The same without the flash of a shot, for a look that has a light of its own for it.
    package var steady: LightEnvironment { .off.mixed(with: .on, weight: ramp) }

    /// The same light with the switch already through, for a look whose lamp comes on at once. The fade belongs to the
    /// original, and the enemies keep to it in every look.
    package var withoutFade: NightLight {
        var light = self
        light.ramp = isOn ? Self.full : 0
        return light
    }

    /// The snow changes with the switch, without the fade.
    package var snow: SIMD3<Int> { isOn ? Self.litSnow : Self.darkSnow }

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
