import Foundation
import simd

/// Where Harry stands after another room or map has loaded, from the destination map point.
package struct RoomEntry: Equatable, Sendable {
    package let position: SIMD2<Float>
    /// Zero faces -Z in the renderer.
    package let yaw: Float
    /// Whether the camera waits in the doorway first. SysFlag_SetCameraRail.
    package let hasDoorCamera: Bool
    /// The point that Harry left through, if he keeps his distance from it on the other side.
    private let origin: SIMD2<Float>?

    /// The second parameter of a point that keeps Harry's offset from the trigger he has left through.
    private static let keepsOffset = 1
    /// Points with a second parameter above ``keepsOffset`` are door segments. Harry starts in front of them.
    private static let doorstep: Float = 0.4

    /// - Parameters:
    ///   - point: The offset of the destination.
    ///   - origin: The offset of the point that Harry leaves through.
    init(_ data: Data, point: Int, origin: Int? = nil, hasDoorCamera: Bool = false) throws {
        try data.check(point, 12)
        let segment = data.u8(point + 7), yaw = Float(data.u8(point + 6)) * .pi / 128
        let door = Self.place(data, at: point)
        position = door + SIMD2(sin(yaw), -cos(yaw)) * (segment > Self.keepsOffset ? Self.doorstep : 0)
        self.yaw = yaw
        self.hasDoorCamera = hasDoorCamera

        guard segment == Self.keepsOffset, let origin else {
            self.origin = nil
            return
        }

        try data.check(origin, 12)
        self.origin = Self.place(data, at: origin)
    }

    /// Where Harry stands who has left from a position.
    package func position(from departure: SIMD2<Float>) -> SIMD2<Float> {
        origin.map { position + departure - $0 } ?? position
    }

    private static func place(_ data: Data, at point: Int) -> SIMD2<Float> {
        SIMD2(Float(data.i32(point)), -Float(data.i32(point + 8))) / 4096
    }
}
