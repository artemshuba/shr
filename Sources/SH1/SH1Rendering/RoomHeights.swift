import SH1Assets
import simd

/// What the snow of a ``RoomDraft`` lands on: the highest surface at each place below the openings.
struct RoomHeights {
    /// Metres between two places.
    private static let spacing: Float = 0.05
    /// Metres into the room, and to both sides of an opening. No flake drifts farther.
    static let reach: Float = 4
    private static let margin: Float = 1
    /// The least upright part of a normal. Steeper surfaces hold no snow.
    private static let flatness: Float = 0.7

    private let corner: SIMD2<Float>
    private let columns, rows: Int
    private var heights: [Float]

    /// - Parameters:
    ///   - batches: The room with its furniture.
    ///   - opening: Only places around it count, and only surfaces below it.
    init(_ batches: [MapScene.Batch], around opening: RoomDraft.Opening, direction: SIMD3<Float>) {
        let far = opening.high + direction * Self.reach,
            near = simd_min(opening.low, opening.low + direction * Self.reach)
        let low = SIMD2(near.x, near.z) - Self.margin
        let high = simd_max(SIMD2(opening.high.x, opening.high.z), SIMD2(far.x, far.z)) + Self.margin
        corner = low
        columns = Int(((high.x - low.x) / Self.spacing).rounded(.up))
        rows = Int(((high.y - low.y) / Self.spacing).rounded(.up))
        heights = [Float](repeating: 0, count: columns * rows)
        for batch in batches {
            for start in stride(from: 0, to: batch.corners.count, by: 3) {
                let points = batch.corners[start..<start + 3].map(\.position)
                if points.allSatisfy({ $0.y < opening.low.y }) { cover(points[0], points[1], points[2]) }
            }
        }
    }

    /// - Parameter place: X and Z on the map.
    func height(at place: SIMD2<Float>) -> Float {
        let cell = (place - corner) / Self.spacing
        guard cell.x >= 0, cell.y >= 0, Int(cell.x) < columns, Int(cell.y) < rows else { return 0 }
        return heights[Int(cell.y) * columns + Int(cell.x)]
    }

    /// Raises the places below a triangle to it, whichever way it faces.
    mutating func cover(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) {
        let normal = simd_cross(b - a, c - a), length = simd_length(normal)
        guard length > 0, abs(normal.y) / length > Self.flatness else { return }

        let low = (simd_min(simd_min(a, b), c) - SIMD3(corner.x, 0, corner.y)) / Self.spacing
        let high = (simd_max(simd_max(a, b), c) - SIMD3(corner.x, 0, corner.y)) / Self.spacing
        let columns = Self.cells(from: low.x, to: high.x, of: self.columns)
        for row in Self.cells(from: low.z, to: high.z, of: rows) {
            for column in columns {
                let place = corner + (SIMD2(Float(column), Float(row)) + 0.5) * Self.spacing
                guard Self.contains(place, a, b, c) else { continue }

                let height = a.y - (normal.x * (place.x - a.x) + normal.z * (place.y - a.z)) / normal.y
                heights[row * self.columns + column] = max(heights[row * self.columns + column], height)
            }
        }
    }

    /// The cells between two places that the grid has.
    private static func cells(from low: Float, to high: Float, of count: Int) -> Range<Int> {
        (Int(low.rounded(.down))..<Int(high.rounded(.down)) + 1).clamped(to: 0..<count)
    }

    private static func contains(
        _ place: SIMD2<Float>, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>
    ) -> Bool {
        func side(_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> Float {
            (to.x - from.x) * (place.y - from.z) - (to.z - from.z) * (place.x - from.x)
        }
        let sides = [side(a, b), side(b, c), side(c, a)]
        return sides.allSatisfy { $0 <= 0 } || sides.allSatisfy { $0 >= 0 }
    }
}
