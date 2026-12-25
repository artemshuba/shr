import SH1Assets
import simd

/// One copy of a part of the map that the game moves, in the space of the world.
package struct MovingPart: Sendable {
    package let kind: MapProp.Kind
    package let position: SIMD3<Float>
    /// Counterclockwise around the vertical, in radians.
    package let turn: Float

    package var rotation: simd_quatf { simd_quatf(angle: turn, axis: [0, 1, 0]) }

    /// - Parameters:
    ///   - point: Native Q12.
    ///   - yaw: 4096 units a turn.
    init(_ kind: MapProp.Kind, at point: SIMD3<Int>, yaw: Int) {
        self.kind = kind
        position = CombatSpace.world(point)
        turn = -Float(yaw & 4095) * .pi / 2048
    }
}
