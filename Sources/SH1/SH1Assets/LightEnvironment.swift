import simd

/// The fields of a WORLD_ENV_PRESETS row that a dark street uses. Fractions are Q12.
package struct LightEnvironment: Equatable, Sendable {
    /// Preset 1, the foggy day in the streets and in the café.
    package static let street = Self(
        isDark: false, spot: 0, world: 4505, tint: [3891, 4096, 4423], levelLimit: 255,
        hasFog: true, fogDistance: 55296, flare: 0)
    /// Preset 6, without the flashlight.
    package static let off = Self(
        isDark: true, spot: 0, world: 1802, tint: [1638, 2867, 4096], levelLimit: 255,
        hasFog: true, fogDistance: 57344, flare: 0)
    /// Preset 3, with the flashlight.
    package static let on = Self(
        isDark: false, spot: 5324, world: 0, tint: [3891, 4096, 4423], levelLimit: 255,
        hasFog: false, fogDistance: 163840, flare: 4096)
    /// Preset 12, with the flashlight on the roof of MAP4_S05, where a little light is everywhere.
    package static let brightOn = Self(
        isDark: false, spot: 5324, world: 409, tint: [3891, 4096, 4423], levelLimit: 255,
        hasFog: false, fogDistance: 163840, flare: 4096)
    /// Preset 8, for one frame of a shot without the flashlight.
    package static let shot = Self(
        isDark: false, spot: 1433, world: 1638, tint: [2867, 3276, 4096], levelLimit: 80,
        hasFog: true, fogDistance: 163840, flare: 0)
    /// Preset 9, for the fire of the boiler room. It is the same with and without the flashlight.
    package static let fire = Self(
        isDark: false, spot: 7372, world: 614, tint: [4096, 2867, 2457], levelLimit: 255,
        hasFog: false, fogDistance: 163840, flare: 0)
    /// Preset 18, for the last fights. It is the same with and without the flashlight, and the map keeps the flare away.
    package static let nowhere = Self(
        isDark: false, spot: 10240, world: 614, tint: [4096, 2867, 2867], levelLimit: 255,
        hasFog: false, fogDistance: 163840, flare: 0)
    /// WorldEnvRender_FogDistanceSet, the fog at every sixteenth of its distance: D_800AE1C0. 256 hides everything.
    package static let fogKnots = [0, 0, 38, 76, 94, 112, 133, 153, 176, 189, 209, 220, 230, 240, 245, 250, 255]

    /// WorldEnvFlag_Dark. Enemies see little then, and Harry aims worse.
    package let isDark: Bool
    /// The intensity of the flashlight, or of the lamp that a map has instead.
    package private(set) var spot: Int
    /// The light that is everywhere.
    package let world: Int
    package let tint: SIMD3<Int>
    /// No vertex gets brighter than this, in 1/128 of its texture.
    package let levelLimit: Int
    /// The fog of the night is black.
    package let hasFog: Bool
    /// Where the fog hides everything, in Q12 metres.
    package let fogDistance: Int
    /// The intensity of the lens flare.
    package let flare: Int

    /// func_8003F838, narrowed to a dark environment without fog color that gives way to a lit one without fog.
    package func mixed(with lit: Self, weight: Int) -> Self {
        // The fog moves away and the flare appears in the second half.
        let late = min(4096, max(0, (weight - 2048) * 2))
        return Self(
            isDark: weight < 2048 ? isDark : lit.isDark,
            spot: Self.average(spot, lit.spot, weight), world: Self.average(world, lit.world, weight),
            tint: [
                Self.average(tint.x, lit.tint.x, weight), Self.average(tint.y, lit.tint.y, weight),
                Self.average(tint.z, lit.tint.z, weight),
            ],
            levelLimit: Self.average(levelLimit, lit.levelLimit, late),
            hasFog: late < 4096 ? hasFog : lit.hasFog,
            fogDistance: Self.average(fogDistance, lit.fogDistance, late),
            flare: Self.average(0, lit.flare, late))
    }

    package func brightened(by gain: Int) -> Self {
        var copy = self
        copy.spot += gain
        return copy
    }

    /// func_80055A90: the light that is everywhere on something without a surface of its own, where 128 keeps its color.
    ///
    /// - Parameter depth: From the eye, in metres.
    package func color(at depth: Float) -> SIMD3<Float> { SIMD3<Float>(tint &>> 5) * clearness(at: depth) }

    /// How much of a color the black fog leaves, from 0 to 1.
    ///
    /// - Parameter depth: From the eye, in metres.
    package func clearness(at depth: Float) -> Float {
        guard hasFog else { return 1 }

        let last = Self.fogKnots.count - 1
        let place = simd_clamp(depth * 4096 / Float(fogDistance) * Float(last), 0, Float(last))
        let knot = min(Int(place), last - 1)
        let near = Float(Self.fogKnots[knot]), far = Float(Self.fogKnots[knot + 1])
        return 1 - simd_mix(near, far, place - Float(knot)) / 256
    }

    /// - Parameter intensity: `g_SysWork.lightIntensity`, Q12. The light that is everywhere does not follow it.
    package func flickering(at intensity: Int) -> Self {
        var copy = self
        copy.spot = (spot * intensity) >> 12
        return copy
    }

    static func average(_ a: Int, _ b: Int, _ weight: Int) -> Int {
        ((a * (4096 - weight)) >> 12) + ((b * weight) >> 12)
    }
}
