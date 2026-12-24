import SH1Assets
import simd

/// Finds the triangles of an atlas that can show a hole of its picture.
///
/// The GPU skips hidden surfaces before it lights them, but only where it knows that nothing in front has a hole.
struct CutoutMap {
    /// Below this opacity a texel is a hole.
    static let threshold: Float = 0.4
    /// Texels around a triangle that the filter of the texture can reach.
    private static let margin: Float = 1

    private let width, height: Int
    /// The number of holes above and to the left of each texel, with one more row and column than the picture.
    private let holes: [Int32]

    init(_ atlas: Atlas) {
        width = atlas.atlasWidth
        height = atlas.atlasHeight
        let limit = UInt8(Self.threshold * 255), stride = width + 1
        var sums = [Int32](repeating: 0, count: stride * (height + 1))
        for y in 0..<height {
            var row: Int32 = 0
            for x in 0..<width {
                if atlas.rgba[(y * width + x) * 4 + 3] <= limit { row += 1 }
                sums[(y + 1) * stride + x + 1] = sums[y * stride + x + 1] + row
            }
        }
        holes = sums
    }

    /// Separates whole triangles. Each part keeps their order.
    func split(_ corners: [MapScene.Corner]) -> (solid: [MapScene.Corner], cutout: [MapScene.Corner]) {
        guard holes.last != 0 else { return (corners, []) }

        var solid = [MapScene.Corner](), cutout = [MapScene.Corner]()
        for first in stride(from: 0, to: corners.count, by: 3) {
            let triangle = corners[first..<first + 3]
            if hasHole(triangle.map(\.uv)) {
                cutout += triangle
            } else {
                solid += triangle
            }
        }
        return (solid, cutout)
    }

    /// Whether the rectangle around some texture coordinates contains a hole.
    private func hasHole(_ uvs: [SIMD2<Float>]) -> Bool {
        let size = SIMD2(Float(width), Float(height)), last = size - 1
        let low = uvs.reduce(SIMD2(repeating: .infinity), simd_min) * size - Self.margin
        let high = uvs.reduce(SIMD2(repeating: -.infinity), simd_max) * size + Self.margin
        let from = simd_clamp(low, .zero, last), to = simd_clamp(high, .zero, last)
        let x0 = Int(from.x), y0 = Int(from.y), x1 = Int(to.x) + 1, y1 = Int(to.y) + 1, stride = width + 1
        return holes[y1 * stride + x1] - holes[y0 * stride + x1] - holes[y1 * stride + x0] + holes[y0 * stride + x0] > 0
    }
}
