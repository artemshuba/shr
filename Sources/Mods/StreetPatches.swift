import AtomicBase
import simd

/// Broad patches of lighter and darker road, several metres across, as seen from the height of the game camera.
///
/// They live in the vertices of the road, which are one metre apart, so unlike a texture they never repeat.
/// Only the physically based materials read vertex colors on the street.
package enum StreetPatches {
    /// In metres. The sizes share no common multiple.
    private static let sizes: [Float] = [11, 4.7]
    private static let weights: [Float] = [0.65, 0.35]
    /// The brightness of the darkest and the lightest patches, in display values.
    private static let brightness: ClosedRange<Float> = 0.86...1

    /// - Parameter position: In metres in the coordinates of the disc.
    static func color(at position: SIMD3<Float>) -> Vector3 {
        var value: Float = 0
        for (index, size) in sizes.enumerated() {
            value += weights[index] * noise(SIMD2(position.x, position.z) / size, seed: UInt32(index))
        }

        // The sum gathers around the middle. Spread it over the whole range.
        let level = simd_smoothstep(0.25, 0.75, value)
        let shade = simd_mix(brightness.lowerBound, brightness.upperBound, level)
        return Vector3(shade, shade, shade)
    }

    /// Smooth noise from 0 to 1 with one random value per unit.
    package static func noise(_ point: SIMD2<Float>, seed: UInt32) -> Float {
        let cell = point.rounded(.down)
        let t = point - cell
        let s = t * t * (3 - 2 * t)
        func corner(_ x: Float, _ y: Float) -> Float { random(Int32(cell.x + x), Int32(cell.y + y), seed: seed) }
        return simd_mix(
            simd_mix(corner(0, 0), corner(1, 0), s.x), simd_mix(corner(0, 1), corner(1, 1), s.x), s.y)
    }

    /// An integer hash, so that the street looks the same on every run.
    private static func random(_ x: Int32, _ y: Int32, seed: UInt32) -> Float {
        var hash = UInt32(bitPattern: x) &* 0x8da6_b343 ^ UInt32(bitPattern: y) &* 0xd816_3841 ^ seed &* 0xcb1a_b31f
        hash = (hash ^ hash >> 13) &* 0x5bd1_e995
        return Float((hash ^ hash >> 15) >> 8) / Float(1 << 24)
    }
}
