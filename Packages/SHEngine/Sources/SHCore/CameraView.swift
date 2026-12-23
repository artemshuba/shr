import Foundation
import simd

/// Where the camera is in a rendered scene and how its picture lies there, for whatever has to face it.
public struct CameraView: Sendable {
    public let eye: SIMD3<Float>
    /// To the right in the picture, a unit vector.
    public let right: SIMD3<Float>
    /// Up in the picture, a unit vector.
    public let up: SIMD3<Float>

    /// Into the picture, a unit vector.
    public var forward: SIMD3<Float> { simd_cross(up, right) }

    /// - Parameter origin: The world position that the scene is rendered around.
    public init(_ pose: CameraPose, origin: SIMD3<Float> = .zero) {
        let yaw = pose.yaw, pitch = pose.pitch
        let level = SIMD3<Float>(cos(yaw), 0, sin(yaw))
        let upright = SIMD3(sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch))
        eye = pose.position - origin
        right = level * cos(pose.roll) - upright * sin(pose.roll)
        up = level * sin(pose.roll) + upright * cos(pose.roll)
    }
}
