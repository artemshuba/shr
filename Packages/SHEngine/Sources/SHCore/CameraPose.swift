import Foundation

public struct CameraPose: Sendable {
    public var position: SIMD3<Float>
    public var yaw, pitch: Float

    public init(position: SIMD3<Float>, yaw: Float, pitch: Float) {
        self.position = position
        self.yaw = yaw
        self.pitch = pitch
    }

    public func interpolated(to next: Self, fraction t: Float) -> Self {
        let angle = next.yaw - yaw
        return Self(position: position + (next.position - position) * t,
                    yaw: yaw + atan2(sin(angle), cos(angle)) * t,
                    pitch: pitch + (next.pitch - pitch) * t)
    }
}
