import Foundation
import simd

/// Where the camera is in a rendered scene and how its picture lies there, for whatever has to face it.
public struct CameraView: Sendable {
    public let eye: SIMD3<Float>
    /// To the right in the picture, a unit vector. Always level.
    public let right: SIMD3<Float>
    /// Up in the picture, a unit vector.
    public let up: SIMD3<Float>

    /// Into the picture, a unit vector.
    public var forward: SIMD3<Float> { simd_cross(up, right) }

    /// - Parameter origin: The world position that the scene is rendered around.
    public init(_ pose: CameraPose, origin: SIMD3<Float> = .zero) {
        let yaw = pose.yaw, pitch = pose.pitch
        eye = pose.position - origin
        right = [cos(yaw), 0, sin(yaw)]
        up = [sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch)]
    }
}
