import SH1Assets

/// The light of a dark map, WorldEnv_Update: Harry's flashlight in maps that pair presets 6 and 3, or the lamp of a map
/// that has one of its own.
package struct NightLight: Sendable {
    /// How fast the light fades between the two environments, a quarter of a second for the whole way.
    private static let fade = 4
    /// A shot adds this to the flashlight, 0.3 in Q12.
    private static let shotGain = 1228
    private static let full = 4096
    /// The color of the snow with and without the flashlight.
    package static let litSnow = SIMD3<Int>(48, 48, 48), darkSnow = SIMD3<Int>(16, 16, 24)

    /// The lamp of the map. Nil where Harry carries the light.
    package let lamp: MapLamp?
    /// Whether ``lamp`` is his flashlight at the place of a scene.
    private(set) var isMoved = false
    /// Whether ``lamp`` shines into the camera. The lamp of a map never does.
    package private(set) var hasFlare = false
    /// The light without and with his flashlight.
    private let off, on: LightEnvironment
    private var flicker = LampFlicker()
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
        // The flash adds to the preset, and the lamp of the map flickers with it.
        if let lamp {
            return lamp.environment.brightened(by: Self.shotGain).flickering(at: lamp.intensity ?? flicker.intensity)
        }

        return steady.isDark ? .shot : steady.brightened(by: Self.shotGain)
    }

    /// The same without the flash of a shot, for a look that has a light of its own for it.
    package var steady: LightEnvironment {
        lamp.map { $0.environment.flickering(at: $0.intensity ?? flicker.intensity) }
            ?? off.mixed(with: on, weight: ramp)
    }

    /// Whether the flashlight is on. Nil where it has no effect, because both environments of the map are the same.
    var flashlight: Bool? { lamp == nil ? isOn : nil }

    /// The same light with the switch already through, for a look whose lamp comes on at once. The fade belongs to the
    /// original, and the enemies keep to it in every look.
    package var withoutFade: NightLight {
        var light = self
        light.ramp = isOn ? Self.full : 0
        // The lamp of a scene has the light of this moment.
        guard isMoved, let lamp else { return light }

        return light.moved(to: (lamp.position, lamp.direction, lamp.intensity ?? Self.full), hasFlare: hasFlare)
    }

    /// The snow changes with the switch, without the fade.
    package var snow: SIMD3<Int> { isOn ? Self.litSnow : Self.darkSnow }

    var enemyLight: EnemyLight { environment.isDark ? .dark : .lamp }

    /// - Parameters:
    ///   - lamp: The light of the map, if Harry's flashlight does nothing there.
    ///   - isOn: Whether the flashlight is on.
    ///   - off: The light without the flashlight.
    ///   - on: The light with it.
    init(lamp: MapLamp? = nil, isOn: Bool = true, off: LightEnvironment = .off, on: LightEnvironment = .on) {
        self.lamp = lamp
        self.isOn = isOn
        ramp = isOn ? Self.full : 0
        self.off = off
        self.on = on
    }

    /// The same moment under another light of the map.
    func changed(to off: LightEnvironment, _ on: LightEnvironment, lamp: MapLamp?) -> Self {
        var light = Self(lamp: lamp, off: off, on: on)
        light.flicker = flicker
        light.isOn = isOn
        light.ramp = ramp
        light.isLitByShot = isLitByShot
        light.shotEnds = shotEnds
        return light
    }

    /// The same light from another place, where a scene puts it. Nil gives it back to Harry.
    ///
    /// - Parameters:
    ///   - place: Where it is, where it shines and how strong it is.
    ///   - hasFlare: Whether it shines into the camera there.
    func moved(
        to place: (position: SIMD3<Float>, direction: SIMD3<Float>, intensity: Int)?, hasFlare: Bool = false
    ) -> Self {
        let source = off.mixed(with: on, weight: ramp)
        var light = changed(
            to: off, on,
            lamp: place.map {
                MapLamp(position: $0.position, direction: $0.direction, environment: source, intensity: $0.intensity)
            })
        light.isMoved = place != nil
        light.hasFlare = place != nil && hasFlare
        return light
    }

    /// - Parameter flash: Whether the previous update drew a new muzzle flash.
    mutating func advance(_ step: CombatStep, flash: Bool) {
        if lamp != nil { flicker.advance(step.delta) }
        let change = step.delta * Self.fade
        ramp = min(Self.full, max(0, ramp + (isOn ? change : -change)))

        if shotEnds { isLitByShot = false }
        if flash { isLitByShot = true }
        shotEnds = step.control > 0
    }
}
