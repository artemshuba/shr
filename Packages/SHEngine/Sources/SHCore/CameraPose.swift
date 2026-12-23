import Foundation
import simd

public struct CameraPose: Sendable {
    public var position: SIMD3<Float>
    /// Radians. A positive pitch looks down.
    public var yaw, pitch: Float
    /// Radians around the view direction. A positive roll leans the camera to its right.
    public var roll: Float

    public var angles: ViewAngles { ViewAngles(yaw: yaw, pitch: pitch, roll: roll) }

    /// The way across the ground to the top of the picture. The yaw, unless the camera leans.
    public var heading: Float {
        guard roll != 0 else { return yaw }

        let right = angles.rotation.act([1, 0, 0])
        return atan2(right.z, right.x)
    }

    public init(position: SIMD3<Float>, yaw: Float, pitch: Float, roll: Float = 0) {
        self.position = position
        self.yaw = yaw
        self.pitch = pitch
        self.roll = roll
    }

    public init(position: SIMD3<Float>, angles: ViewAngles) {
        self.init(position: position, yaw: angles.yaw, pitch: angles.pitch, roll: angles.roll)
    }

    public func interpolated(to next: Self, fraction t: Float) -> Self {
        let point = position + (next.position - position) * t
        guard roll != 0 || next.roll != 0 else {
            let angle = next.yaw - yaw
            return Self(
                position: point, yaw: yaw + atan2(sin(angle), cos(angle)) * t, pitch: pitch + (next.pitch - pitch) * t)
        }

        // Near the vertical, yaw and roll run against each other while the picture barely turns.
        return Self(
            position: point,
            angles: ViewAngles(rotation: simd_slerp(angles.rotation, next.angles.rotation, t)))
    }
}
