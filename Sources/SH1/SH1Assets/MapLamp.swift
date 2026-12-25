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
