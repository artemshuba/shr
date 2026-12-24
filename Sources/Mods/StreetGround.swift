import Foundation
import SH1Assets
import simd

/// The height of the street on a grid, to find the ground and the walls around it.
struct StreetGround {
    /// Metres. Fine enough to place litter.
    static let usualCell: Float = 0.25
    /// Metres. Fine enough for litter in motion, which shows where a curb begins.
    static let fineCell: Float = 0.1
    /// Metres. Excludes awnings, signs and the roofs of cars.
    private static let ceiling: Float = 0.7
    /// The least upward part of a normal that still counts as ground.
    private static let flatness: Float = 0.95

    /// Metres.
    let cell: Float
    let columns, rows: Int
    /// The corner of the first cell.
    private let origin: SIMD2<Float>
    /// Infinite where there is no ground.
    private var heights: [Float]

    init(_ batches: [MapScene.Batch], cell: Float = usualCell) {
        self.cell = cell
        var triangles = [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)]()
        var low = SIMD2<Float>(repeating: .infinity), high = -low
        for corners in batches.map(\.corners) {
            for i in stride(from: 0, to: corners.count, by: 3) {
                let a = corners[i].position, b = corners[i + 1].position, c = corners[i + 2].position
                let normal = simd_cross(b - a, c - a), area = simd_length(normal)
                guard max(a.y, b.y, c.y) < Self.ceiling, normal.y > Self.flatness * area, area > 0 else { continue }

                triangles.append((a, b, c))
                for p in [a, b, c] {
                    low = simd_min(low, [p.x, p.z])
                    high = simd_max(high, [p.x, p.z])
                }
            }
        }
        let size = triangles.isEmpty ? .zero : (high - low) / cell
        origin = low
        columns = Int(size.x.rounded(.up))
        rows = Int(size.y.rounded(.up))
        heights = Array(repeating: .infinity, count: columns * rows)
        for (a, b, c) in triangles { add(a, b, c) }
    }

    /// The center of a cell, as x and z in metres.
    func center(_ column: Int, _ row: Int) -> SIMD2<Float> {
        origin + (SIMD2(Float(column), Float(row)) + 0.5) * cell
    }

    func height(_ column: Int, _ row: Int) -> Float? {
        guard (0..<columns).contains(column), (0..<rows).contains(row) else { return nil }
        let height = heights[row * columns + column]
        return height.isFinite ? height : nil
    }

    /// The height at x and z in metres.
    func height(at point: SIMD2<Float>) -> Float? {
        let place = (point - origin) / cell
        guard place.x >= 0, place.y >= 0, place.x < Float(columns), place.y < Float(rows) else { return nil }

        return height(Int(place.x), Int(place.y))
    }

    /// Whether the ground ends within two cells, at a wall or the edge of the map.
    func endsBeside(_ column: Int, _ row: Int) -> Bool {
        height(column, row) != nil
            && [(1, 0), (-1, 0), (0, 1), (0, -1)].contains { x, z in
                (1...2).contains { height(column + x * $0, row + z * $0) == nil }
            }
    }

    /// Fills the cells whose centers lie in the triangle. The highest surface wins.
    private mutating func add(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
        let first = (SIMD2(min(a.x, b.x, c.x), min(a.z, b.z, c.z)) - origin) / cell - 0.5
        let last = (SIMD2(max(a.x, b.x, c.x), max(a.z, b.z, c.z)) - origin) / cell - 0.5
        let e1 = SIMD2(b.x - a.x, b.z - a.z), e2 = SIMD2(c.x - a.x, c.z - a.z)
        let determinant = simd_cross(e1, e2).z
        guard abs(determinant) > 1e-9 else { return }

        for row in max(0, Int(floor(first.y)))...max(0, min(rows - 1, Int(ceil(last.y)))) {
            for column in max(0, Int(floor(first.x)))...max(0, min(columns - 1, Int(ceil(last.x)))) {
                let p = center(column, row) - SIMD2(a.x, a.z)
                let u = simd_cross(p, e2).z / determinant, v = simd_cross(e1, p).z / determinant
                guard u >= -1e-4, v >= -1e-4, u + v <= 1.0001 else { continue }

                let height = a.y + u * (b.y - a.y) + v * (c.y - a.y), index = row * columns + column
                heights[index] = heights[index].isFinite ? max(heights[index], height) : height
            }
        }
    }
}
