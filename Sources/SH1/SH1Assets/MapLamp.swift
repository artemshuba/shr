/// A light that belongs to a map and not to Harry, as `g_SysWork.lightPosition` and `lightRotation` place it.
package struct MapLamp: Equatable, Sendable {
    /// Map_WorldObjectsInit of MAP1_S05. It hangs over the pit and shines straight down.
    static let boilerRoom = Self(position: [19.7, 3, 19.1], direction: [0, -1, 0], environment: .fire)

    /// In metres, with Y up.
    package let position: SIMD3<Float>
    package let direction: SIMD3<Float>
    package let environment: LightEnvironment

    package init(position: SIMD3<Float>, direction: SIMD3<Float>, environment: LightEnvironment) {
        self.position = position
        self.direction = direction
        self.environment = environment
    }
}
