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
        let limit = UInt8(Self.threshold * 255), width = width, height = height, stride = width + 1
        var sums = [Int32](repeating: 0, count: stride * (height + 1))
        // Loading a place goes through every texel of its pictures, where array subscripts and ranges cost far more than
        // the sums in a debug build.
        atlas.unpacked().withUnsafeBufferPointer { pixels in
            sums.withUnsafeMutableBufferPointer { sums in
                guard var texel = pixels.baseAddress, var above = sums.baseAddress else { return }

                for _ in 0..<height {
                    let below = above + stride
                    var row: Int32 = 0, x = 0
                    while x < width {
                        if texel[3] <= limit { row += 1 }
                        x += 1
                        below[x] = above[x] + row
                        texel += 4
                    }
                    above = below
                }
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
