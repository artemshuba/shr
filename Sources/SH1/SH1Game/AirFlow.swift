import simd

/// The velocity of the air in metres per second at x and z in the coordinates of the disc, close to
/// the ground.
package typealias AirFlow = @Sendable (SIMD2<Float>) -> SIMD2<Float>
