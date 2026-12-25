import Foundation
import simd

/// A light that belongs to a map and not to Harry, as `g_SysWork.lightPosition` and `lightRotation` place it.
package struct MapLamp: Equatable, Sendable {
    /// Map_WorldObjectsInit of MAP1_S05. It hangs over the pit and shines straight down.
    static let boilerRoom = Self(position: [19.7, 3, 19.1], direction: [0, -1, 0], environment: .fire)

    /// In metres, with Y up.
    package let position: SIMD3<Float>
    package let direction: SIMD3<Float>
    package let environment: LightEnvironment
    /// `g_SysWork.lightIntensity`, Q12. Nil for a fire that never burns the same.
    package let intensity: Int?

    package init(
        position: SIMD3<Float>, direction: SIMD3<Float>, environment: LightEnvironment, intensity: Int? = nil
    ) {
        self.position = position
        self.direction = direction
        self.environment = environment
        self.intensity = intensity
    }

    /// Where a light shines that `func_8003F4DC` turns by two angles, in radians.
    package static func direction(pitch: Float, yaw: Float) -> SIMD3<Float> {
        [cos(pitch) * sin(yaw), sin(pitch), -cos(pitch) * cos(yaw)]
    }

    /// The same lamp under another light of the map.
    package func shining(in environment: LightEnvironment) -> Self {
        Self(position: position, direction: direction, environment: environment, intensity: intensity)
    }
}

extension MapLamp {
    /// HarryBone_Root and HarryBone_Torso.
    private static let root = 0, torso = 1
    /// In the torso's space, in 1/256 m with Y down.
    private static let offset = SIMD4<Float>(-0.08 * 256, -0.28 * 256, 0.12 * 256, 1)
    /// 15 degrees down in the root's space.
    private static let beam = SIMD4<Float>(0, sin(.pi / 12), cos(.pi / 12), 0)

    /// The flashlight on Harry's chest.
    /// - Parameters:
    ///   - pose: Harry's joints.
    ///   - place: Where the pose stands on the street.
    package init(pose: CharacterPose, at place: SIMD3<Float>, yaw: Float, environment: LightEnvironment) {
        let turn = simd_quatf(angle: -yaw, axis: [0, 1, 0])
        let point = pose.joints[Self.torso] * Self.offset, way = pose.joints[Self.root] * Self.beam
        self.init(
            position: place + turn.act([point.x, point.y, point.z]),
            direction: simd_normalize(turn.act([way.x, way.y, way.z])), environment: environment)
    }
}
