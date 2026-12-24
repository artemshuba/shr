import simd

/// One snowflake on its way down or on the ground.
package struct SnowFlake: Equatable, Sendable {
    package let point: SIMD3<Float>
    /// The share of the snow color, 1 in the air. A flake on the ground fades.
    package let brightness: Float

    package init(point: SIMD3<Float>, brightness: Float) {
        self.point = point
        self.brightness = brightness
    }
}
