import AtomicBase
import SH1Assets
import SH1Rendering
import simd

/// Where rain has washed silt against the curbs. ``LeavesAndLitter`` shows it.
///
/// The road's own shader draws the silt from this map, so that it settles between the stones of the asphalt and is as
/// sharp as they are.
struct StreetGutters {
    /// The foot of a curb, from the side.
    private struct Foot {
        let a, b: SIMD3<Float>
    }

    /// In metres.
    static let cell: Float = 0.125
    /// The farthest silt from a curb in metres.
    static let reach: Float = 1
    /// In metres. The feet of the curbs and the steps up to the sidewalks.
    private static let level: ClosedRange<Float> = -0.05...0.05, step: ClosedRange<Float> = 0.04...0.3
    /// The most upward part of a normal that still counts as the side of a curb.
    private static let steepness: Float = 0.3
    /// How far the road may lie above or below the foot of its curb in metres. The sidewalk lies higher.
    private static let unevenness: Float = 0.04
    /// The sizes in metres of the places that catch silt, and of the irregularities in them. The first ones are the
    /// clusters of ``LitterScatter``, so the leaves lie in the silt.
    private static let sizes: [(size: Float, weight: Float, seed: UInt32)] = [
        (LitterScatter.clusterSize, 0.55, LitterScatter.clusterSeed), (0.8, 0.3, 31), (0.33, 0.15, 37),
    ]
    /// The noise at which silt begins to gather, and at which it lies widest.
    private static let gathering: SIMD2<Float> = [0.24, 0.76]

    let columns, rows: Int
    /// The distance to the nearest curb in metres, up to ``reach``.
    private(set) var distances: [Float]
    /// How much silt a place catches, from 0 to 1.
    private(set) var catches: [Float]
    /// The height of the nearest foot in metres.
    private var heights: [Float]
    /// The corner of the first cell, as x and z in metres.
    private let corner: SIMD2<Float>

    init(_ batches: [MapScene.Batch]) {
        let feet = Self.feet(batches)
        var low = SIMD2<Float>(repeating: .infinity), high = -low
        for point in feet.flatMap({ [$0.a, $0.b] }) {
            low = simd_min(low, [point.x, point.z] - Self.reach)
            high = simd_max(high, [point.x, point.z] + Self.reach)
        }
        let size = feet.isEmpty ? SIMD2(repeating: Self.cell) : high - low
        corner = feet.isEmpty ? .zero : low
        columns = Int((size.x / Self.cell).rounded(.up))
        rows = Int((size.y / Self.cell).rounded(.up))
        distances = Array(repeating: Self.reach, count: columns * rows)
        catches = Array(repeating: 0, count: columns * rows)
        heights = Array(repeating: 0, count: columns * rows)
        for foot in feet { add(foot) }
        for index in distances.indices where distances[index] < Self.reach {
            catches[index] = Self.catches(at: center(index % columns, index / columns))
        }
    }

    /// The distance from a point of the road to its curb in metres, or `nil` beyond ``reach`` and on the sidewalk.
    func distance(at point: SIMD3<Float>) -> Float? {
        let cell = (SIMD2(point.x, point.z) - corner) / Self.cell
        guard cell.min() >= 0, Int(cell.x) < columns, Int(cell.y) < rows else { return nil }

        let index = Int(cell.y) * columns + Int(cell.x)
        guard distances[index] < Self.reach, abs(point.y - heights[index]) < Self.unevenness else { return nil }
        return distances[index]
    }

    /// Red is the distance, green the height of the foot and blue the catch.
    func image() -> TextureAsset {
        var bytes = [UInt8](repeating: 255, count: columns * rows * 4)
        let base = Self.level.lowerBound, range = Self.level.upperBound - base
        for index in distances.indices {
            bytes[index * 4] = UInt8(distances[index] / Self.reach * 255)
            // The higher end of a slanting foot may lie a little above the level.
            bytes[index * 4 + 1] = UInt8(simd_clamp((heights[index] - base) / range, 0, 1) * 255)
            bytes[index * 4 + 2] = UInt8(catches[index] * 255)
        }
        return TextureAsset(width: columns, height: rows, bytes: bytes)
    }

    /// The map and the vectors that `StreetSilt.metal` reads.
    /// - Parameter origin: The origin of the rendered coordinates.
    @MainActor func layer(origin: SIMD3<Float>) -> SurfaceLayer.Content {
        let start = corner - [origin.x, origin.z], size = SIMD2(Float(columns), Float(rows)) * Self.cell
        return SurfaceLayer.Content(
            map: .generated(image(), colorEncoding: .linear),
            first: [start.x, start.y, 1 / size.x, 1 / size.y],
            second: [Self.reach, Self.level.lowerBound - origin.y, Self.level.upperBound - Self.level.lowerBound, 0])
    }

    private static func feet(_ batches: [MapScene.Batch]) -> [Foot] {
        batches.map(\.corners).flatMap { corners in
            stride(from: 0, to: corners.count, by: 3).compactMap { first -> Foot? in
                let points = corners[first..<first + 3].map(\.position)
                let normal = simd_cross(points[1] - points[0], points[2] - points[0])
                guard let low = points.map(\.y).min(), let high = points.map(\.y).max(),
                    level.contains(low), step.contains(high - low), simd_length(normal) > 0,
                    abs(simd_normalize(normal).y) < steepness
                else { return nil }

                // The other triangle of the face stands on one corner.
                let foot = points.filter { $0.y - low < step.lowerBound / 2 }
                return foot.count == 2 ? Foot(a: foot[0], b: foot[1]) : nil
            }
        }
    }

    private static func catches(at point: SIMD2<Float>) -> Float {
        let value = sizes.reduce(Float(0)) { $0 + $1.weight * StreetPatches.noise(point / $1.size, seed: $1.seed) }
        return simd_smoothstep(gathering.x, gathering.y, value)
    }

    func center(_ column: Int, _ row: Int) -> SIMD2<Float> {
        corner + (SIMD2(Float(column), Float(row)) + 0.5) * Self.cell
    }

    private mutating func add(_ foot: Foot) {
        let a = SIMD2(foot.a.x, foot.a.z), line = SIMD2(foot.b.x, foot.b.z) - a
        let first = (simd_min(a, a + line) - Self.reach - corner) / Self.cell
        let last = (simd_max(a, a + line) + Self.reach - corner) / Self.cell
        for row in max(0, Int(first.y))..<min(rows, Int(last.y) + 1) {
            for column in max(0, Int(first.x))..<min(columns, Int(last.x) + 1) {
                let offset = center(column, row) - a
                let t = simd_clamp(simd_dot(offset, line) / max(simd_length_squared(line), 1e-6), 0, 1)
                let distance = simd_length(offset - line * t), index = row * columns + column
                guard distance < distances[index] else { continue }

                distances[index] = distance
                heights[index] = simd_mix(foot.a.y, foot.b.y, t)
            }
        }
    }
}
