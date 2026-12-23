import Foundation
import simd

/// Where a camera looks, in radians. Zero looks along -Z with +Y up.
public struct ViewAngles: Equatable, Sendable {
    /// The least cosine of the pitch that still tells yaw from roll.
    private static let level: Float = 1e-4

    public static let zero = Self(yaw: 0, pitch: 0)

    /// Positive to the right.
    public var yaw: Float
    /// Positive down.
    public var pitch: Float
    /// Around the view direction. A positive roll leans the camera to its right.
    public var roll: Float

    /// Turns the axes of the scene into the camera's right, up and back.
    public var rotation: simd_quatf {
        simd_quatf(angle: -yaw, axis: [0, 1, 0]) * simd_quatf(angle: -pitch, axis: [1, 0, 0])
            * simd_quatf(angle: -roll, axis: [0, 0, 1])
    }

    public init(yaw: Float, pitch: Float, roll: Float = 0) {
        self.yaw = yaw
        self.pitch = pitch
        self.roll = roll
    }

    /// The upright view along a vector.
    public init(toward direction: SIMD3<Float>) {
        let isVertical = direction.x == 0 && direction.z == 0
        self.init(
            yaw: isVertical ? 0 : atan2(direction.x, -direction.z),
            pitch: atan2(-direction.y, hypot(direction.x, direction.z)))
    }

    /// Straight up or down, the whole turn counts as yaw.
    public init(rotation: simd_quatf) {
        let right = rotation.act([1, 0, 0]), up = rotation.act([0, 1, 0]), forward = rotation.act([0, 0, -1])
        let isVertical = hypot(forward.x, forward.z) < Self.level
        self.init(toward: forward)
        yaw = isVertical ? atan2(right.z, right.x) : yaw
        roll = isVertical ? 0 : atan2(-right.y, up.y)
    }
}
