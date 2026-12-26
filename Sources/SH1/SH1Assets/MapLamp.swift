import Foundation
import simd

/// A light that belongs to a map and not to Harry, as `g_SysWork.lightPosition` and `lightRotation` place it.
package struct MapLamp: Equatable, Sendable {
    /// Map_WorldObjectsInit of MAP1_S05. It hangs over the pit and shines straight down.
    static let boilerRoom = Self(position: [19.7, 3, 19.1], direction: [0, -1, 0], environment: .fire)

    /// The light of the last fights in MAP7_S03. LAST5.DMS leaves it so at picture 68, when the scene before the
    /// Incubator ends: LIGHT and L_INT.
    static let nowhere = Self(from: [140.648, 1.602, 103.203], to: [138.051, 0.898, 100.801])

    /// The same for the fight with the Incubus. LAST3.DMS leaves it so with its last picture, 670.
    package static let incubus = Self(from: [139.699, 6.969, 100.258], to: [139.625, 4.012, 101.086])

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

    private init(from position: SIMD3<Float>, to target: SIMD3<Float>) {
        self.init(
            position: position, direction: simd_normalize(target - position), environment: .nowhere, intensity: 4096)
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

extension CharacterPose {
    /// HarryBone_Torso
    private static let torso = 1

    /// The joint of Harry's chest.
    package func torso(at place: SIMD3<Float>, yaw: Float) -> SIMD3<Float> {
        let point = joints[Self.torso].columns.3
        return place + simd_quatf(angle: -yaw, axis: [0, 1, 0]).act([point.x, point.y, point.z])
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
