import SHCore
import simd

/// A thing that a function of the map puts into the world, by the name of its model.
package struct PlacedObject: Sendable, Hashable {
    package let model: String
    /// In metres with Y down, as in the original.
    package let position: SIMD3<Float>
    /// Around X, Y and Z in Q12, a turn being 4096.
    package let turn: SIMD3<Int32>

    /// Math_RotMatrixZxyNeg. In metres with Y down.
    var transform: Transform {
        func rotation(_ angle: Int32, _ axis: SIMD3<Float>) -> simd_quatf {
            simd_quatf(angle: Float(angle) * .pi / 2048, axis: axis)
        }

        let turned = rotation(turn.y, [0, 1, 0]) * rotation(turn.x, [1, 0, 0]) * rotation(turn.z, [0, 0, 1])
        return Transform(basis: simd_float3x3(turned), offset: position)
    }
}
