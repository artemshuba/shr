import SH1Assets
import simd

/// The light of one bone at night, as `night_body_light` in NightStreet.metal computes it for the picture.
struct NightBodyLight {
    private let direct, ambient, tint: SIMD3<Float>

    /// - Parameters:
    ///   - origin: Of the bone.
    ///   - depth: Of the bone, from the eye in metres.
    init(_ light: LightEnvironment, lamp: NightStreet.Lamp, origin: SIMD3<Float>, depth: Float) {
        let ray = origin - lamp.position, distance = max(simd_length(ray), 1 / 256)
        let falloff = min(1 / max(simd_length_squared(ray), 1e-6), 2), spot = Float(light.spot) / 4096
        let beam = min(Self.whole(256 * spot * simd_dot(lamp.direction, ray) * falloff), 2047)
        let facing = min(Self.whole(256 * distance * falloff), 2047)
        let glow = min(Float(light.spot >> 8) * falloff, 256)
        let sum = Self.whole(facing * (beam + glow) / 32 - 16) + min(Self.whole(beam / 2 + glow * 4), 48)

        let clear = Self.clearness(light, depth: depth)
        let level = min(Self.whole(sum / 2), Float(light.levelLimit)) * clear, share = min(level / 4, 40)
        tint = SIMD3<Float>(light.tint &>> 5) / 128
        direct = simd_clamp(
            ray / distance * (level - share) / 128, SIMD3(repeating: -1.4), SIMD3(repeating: 1.4))
        ambient = tint * (Float(light.world >> 5) / 128 + share / 128) * clear
    }

    /// The PS1 drops the fraction after every step. This takes the mean of what it loses.
    private static func whole(_ value: Float) -> Float { max(value - 0.5, 0) }

    /// How much of the color the black fog leaves.
    private static func clearness(_ light: LightEnvironment, depth: Float) -> Float {
        guard light.hasFog else { return 1 }

        let place = simd_clamp(depth * 4096 / Float(light.fogDistance) * 16, 0, 16), knot = min(Int(place), 15)
        let near = Float(OpeningFog.knots[knot]), far = Float(OpeningFog.knots[knot + 1])
        return 1 - simd_mix(near, far, place - Float(knot)) / 256
    }

    /// The color of a corner, where 1 keeps the texture.
    /// - Parameter normal: A unit vector out of the body.
    func color(normal: SIMD3<Float>) -> SIMD3<Float> {
        // The disc keeps normals as signed bytes.
        let facing = max(simd_dot(direct, -normal), 0) * 127 / 128
        let color = (ambient + 2 * tint * facing) * 128
        return simd_clamp(color - 0.5, .zero, SIMD3(repeating: 255)) / 128
    }
}
