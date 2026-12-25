import SHCore
import simd

/// The camera as the functions of a map look for it. Metres on the axes of the original, with Y down.
package struct ProgramView: Sendable, Equatable {
    /// The console makes the picture so much higher, because its pixels are lower than wide.
    package static let stretch = ConsoleLayout.View.stretch

    let position: SIMD3<Float>
    /// Of length one.
    let right, down, forward: SIMD3<Float>
    /// How far away the screen is, in pixels.
    package var projection = 240
    /// Whether the picture has jumped since the last one: `vcRetCamMvSmoothF`.
    package var hasCut = false

    /// `vwGetViewAngle`: up and to the side, with 4096 units to a turn.
    var angles: SIMD2<Int> {
        func units(_ angle: Float) -> Int { Int((angle * 2048 / .pi).rounded()) }
        return [units(-asin(simd_clamp(forward.y, -1, 1))), units(atan2(forward.x, forward.z))]
    }

    /// The camera of the opening, before anything has moved it.
    package init() { self.init(CameraPose(position: .zero, yaw: 0, pitch: 0)) }

    package init(_ camera: CameraPose) {
        let axes = SIMD3<Float>(1, -1, -1), turn = camera.angles.rotation
        position = camera.position * axes
        right = turn.act([1, 0, 0]) * axes
        down = turn.act([0, -1, 0]) * axes
        forward = turn.act([0, 0, -1]) * axes
    }
}

extension ConsoleMemory {
    private typealias View = ConsoleLayout.View

    /// vwSetViewInfo and vbSetRefView
    mutating func write(_ view: ProgramView) {
        let place = view.position, angles = view.angles
        for axis in 0..<3 { write(Self.fixed(place[axis]), at: View.position &+ 4 * UInt32(axis)) }
        write(Self.fixed(place.y + view.forward.y), at: ConsoleLayout.Address.targetHeight)
        write(UInt16(truncatingIfNeeded: angles.x), at: View.angles)
        write(UInt16(truncatingIfNeeded: angles.y), at: View.angles &+ 2)

        let toWorld = simd_float3x3(view.right, view.down, view.forward)
        write(matrix: toWorld, offset: place, at: View.cameraToWorld)

        // The picture has fewer lines than a square pixel needs.
        let stretch = simd_float3x3(diagonal: [1, View.stretch, 1]), toCamera = toWorld.transpose
        write(matrix: toCamera * stretch, offset: .zero, at: View.turnToScreen)
        write(matrix: toCamera * stretch, offset: -(toCamera * stretch * place), at: View.worldToScreen)
    }

    /// A `MATRIX` with its rows of Q12 halves, and an offset in Q8 metres.
    mutating func write(matrix: simd_float3x3, offset: SIMD3<Float>, at address: UInt32) {
        for row in 0..<3 {
            for column in 0..<3 {
                let value = Int((matrix[column][row] * 4096).rounded())
                write(UInt16(truncatingIfNeeded: value), at: address &+ 2 * UInt32(3 * row + column))
            }
            let place = Int32((offset[row] * 256).rounded(.down))
            write(UInt32(bitPattern: place), at: address &+ View.matrixOffset &+ 4 * UInt32(row))
        }
    }
}
