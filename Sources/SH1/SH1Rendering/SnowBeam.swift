import SH1Game
import simd

/// The flashlight on the snow of Dynamic and Enhanced. The original gives all flakes one color, even behind Harry.
struct SnowBeam {
    /// What the sky leaves of a flake outside the beam, relative to the original without the flashlight.
    private static let skyShare: Float = 0.6
    /// Flakes in the beam are brighter than the original's, which spreads the light over all of them.
    private static let gain: Float = 1.7
    private static let inner = cos(StreetLights.beamAngles.inner), outer = cos(StreetLights.beamAngles.outer)

    /// The color of every flake, in the units of the original's snow.
    static let sky = SIMD3<Float>(NightLight.darkSnow) * skyShare

    let lamp: NightStreet.Lamp
    /// How far the flashlight has come on, from 0 to 1.
    let share: Float

    /// What a flake gains.
    /// - Parameter point: In the renderer's space.
    func light(at point: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3<Float>(NightLight.litSnow) * Self.gain * strength(at: point)
    }

    /// How much of the beam reaches a point, from 0 to 1.
    /// - Parameter point: In the renderer's space.
    func strength(at point: SIMD3<Float>) -> Float {
        let way = point - lamp.position
        let distance = simd_length(way)
        guard distance > 0, distance < StreetLights.beamRange else { return 0 }

        let turn = simd_dot(way / distance, lamp.direction)
        let cone = simd_clamp((turn - Self.outer) / (Self.inner - Self.outer), 0, 1)
        let reach = 1 - simd_length_squared(way) / (StreetLights.beamRange * StreetLights.beamRange)
        return share * cone * cone * reach * reach
    }
}
