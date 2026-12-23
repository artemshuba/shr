import Foundation
import simd

/// Where Harry stands after SysState_LoadRoom, from the destination map point.
package struct RoomEntry: Equatable, Sendable {
    package let position: SIMD2<Float>
    /// Zero faces -Z in the renderer.
    package let yaw: Float
    /// Whether the camera waits in the doorway first. SysFlag_SetCameraRail.
    package let hasDoorCamera: Bool

    /// Points with a larger second parameter are door segments. Harry starts in front of them.
    private static let firstSegment = 2
    private static let doorstep: Float = 0.4
    /// SFX_PAIRS[4] opens with sound 1354 and closes in silence. MAP0_S00 uses no other pair.
    private static let gateSoundPair = 4

    init(_ data: Data, point: Int, sound: Int, hasDoorCamera: Bool = false) throws {
        try data.check(point, 12)
        let segment = data.u8(point + 7)
        // A value of 1 keeps the offset from the previous trigger instead. No row here needs it.
        guard segment >= Self.firstSegment, sound == Self.gateSoundPair else {
            throw FormatError("Unsupported room transition.")
        }

        func coordinate(_ p: Int) -> Float { Float(Int32(bitPattern: UInt32(data.u32(p)))) / 4096 }
        let yaw = Float(data.u8(point + 6)) * .pi / 128
        let door = SIMD2(coordinate(point), -coordinate(point + 8))
        position = door + SIMD2(sin(yaw), -cos(yaw)) * Self.doorstep
        self.yaw = yaw
        self.hasDoorCamera = hasDoorCamera
    }
}
