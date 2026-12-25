import SH1Assets
import simd

/// One copy of a part of the map that the game moves, in the space of the world.
package struct MovingPart: Sendable {
    package let kind: MapProp.Kind
    package let position: SIMD3<Float>
    package let rotation: simd_quatf

    /// - Parameters:
    ///   - point: Native Q12.
    ///   - yaw: 4096 units a turn.
    init(_ kind: MapProp.Kind, at point: SIMD3<Int>, yaw: Int) {
        self.kind = kind
        position = CombatSpace.world(point)
        rotation = simd_quatf(angle: -Float(yaw & 4095) * .pi / 2048, axis: [0, 1, 0])
    }

    /// Where the track of a scene puts it. The original turns by the roll first, then by the pitch and the yaw.
    init(_ kind: MapProp.Kind, at place: SceneTrack.Place) {
        self.kind = kind
        position = place.position
        rotation =
            simd_quatf(angle: -place.yaw, axis: [0, 1, 0]) * simd_quatf(angle: place.pitch, axis: [1, 0, 0])
            * simd_quatf(angle: -place.roll, axis: [0, 0, 1])
    }
}
