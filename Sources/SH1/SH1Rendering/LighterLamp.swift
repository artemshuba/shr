import AtomicBase
import SH1Assets
import simd

/// The spot light of the lighter as `opening_vertex` in OpeningFog.metal reads it.
struct LighterLamp: Equatable {
    /// Harry's joints that hold the light: the root gives the direction, the torso the place.
    private static let root = 0, torso = 1
    /// In the space of the torso, in 1/256 m along the disc's axes.
    private static let place = SIMD3<Float>(-0.08, -0.28, 0.12) * 256
    /// The beam points this far down.
    private static let tilt: Float = 15 * .pi / 180

    /// The level of a surface that the lamp does not reach, where 128 keeps the color of a texture.
    let base: Float
    let levelMax: Float
    /// From 0 to 0.5.
    let intensity: Float
    /// In the renderer's space.
    private(set) var position = SIMD3<Float>.zero
    /// A unit vector.
    private(set) var direction = SIMD3<Float>(0, -1, 0)

    init(_ preset: EnvironmentPreset) {
        base = Float(preset.light >> 5)
        levelMax = Float(preset.levelMax)
        intensity = Float(preset.spot) / 4096
    }

    /// Follows Harry.
    /// - Parameter placement: From Harry's own space to the renderer's.
    mutating func follow(_ pose: CharacterPose, placement: simd_float4x4) {
        let point = placement * pose.joints[Self.torso] * SIMD4(Self.place, 1)
        let beam = placement * pose.joints[Self.root] * SIMD4(0, sin(Self.tilt), cos(Self.tilt), 0)
        position = SIMD3(point.x, point.y, point.z)
        direction = simd_normalize(SIMD3(beam.x, beam.y, beam.z))
    }
}
