import simd

/// Decides which of two ground tiles is on top where they overlap.
///
/// The tiles of a street reach a few centimeters past their borders, so two of them cover the same strip at the same
/// height. The original paints one over the other. With a depth buffer such a strip flickers between the two, so the
/// second tile dips under the first. Only the picture changes, not the floor that the game walks on.
struct GroundSeams {
    /// One side of a tile: every vertex of a placed model on this line. The curb below it shares the vertices.
    private struct Edge: Hashable {
        let model: Int
        let axis: Int
        /// In disc units, so that rounding in a turned model does not split an edge.
        let place, height: Int32

        init(model: Int, axis: Int, position: SIMD3<Float>) {
            self.model = model
            self.axis = axis
            place = Int32((position[axis] * 256).rounded())
            height = Int32((position.y * 256).rounded())
        }
    }

    /// The box of a level triangle.
    private struct Face {
        let model: Int
        let low, high: SIMD3<Float>
    }

    /// The size of a cell in the search for neighbors, in meters.
    private static let cell: Float = 4
    /// The widest strip that two tiles share is 25 disc units. Wider ones are not seams.
    private static let widest: Float = 25.5 / 256
    /// How far a tile dips, one disc unit. The slope over a tile of a meter is too small to see.
    private static let dip: Float = 1 / 256
    /// Half a disc unit. Coordinates closer than this are equal.
    private static let tolerance: Float = 0.5 / 256
    /// From the café's sunken street to the lawns.
    private static let heights = SIMD2<Float>(-38, 75) / 256

    private var dipping = Set<Edge>()

    /// - Parameter models: The placed model of each triangle, by batch.
    init(_ batches: [MapScene.Batch], models: [[Int]]) {
        var cells = [SIMD2<Int32>: [Face]]()
        for (batch, owners) in zip(batches, models) {
            for (index, model) in owners.enumerated() {
                let points = batch.corners[index * 3..<index * 3 + 3].map(\.position)
                guard let face = Self.face(points, model: model) else { continue }

                for cell in Self.cells(of: face) { cells[cell, default: []].append(face) }
            }
        }

        for faces in cells.values {
            for (index, face) in faces.enumerated() {
                for other in faces[(index + 1)...] { overlap(face, other) }
            }
        }
    }

    func apply(to batches: inout [MapScene.Batch], models: [[Int]]) {
        for (index, owners) in models.enumerated() {
            for corner in batches[index].corners.indices {
                let position = batches[index].corners[corner].position
                let dips = [0, 2].count {
                    dipping.contains(Edge(model: owners[corner / 3], axis: $0, position: position))
                }
                if dips > 0 { batches[index].dips[corner] = Float(dips) * Self.dip }
            }
        }
    }

    private static func face(_ points: [SIMD3<Float>], model: Int) -> Face? {
        let low = points.reduce(points[0], simd_min), high = points.reduce(points[0], simd_max)
        guard low.y > heights.x - tolerance, high.y < heights.y + tolerance, high.y - low.y < tolerance else {
            return nil
        }

        return Face(model: model, low: low, high: high)
    }

    private static func cells(of face: Face) -> [SIMD2<Int32>] {
        let low = SIMD2<Int32>((SIMD2(face.low.x, face.low.z) / cell).rounded(.down))
        let high = SIMD2<Int32>((SIMD2(face.high.x, face.high.z) / cell).rounded(.down))
        return (low.x...high.x).flatMap { x in (low.y...high.y).map { SIMD2(x, $0) } }
    }

    private mutating func overlap(_ first: Face, _ second: Face) {
        guard abs(first.low.y - second.low.y) < Self.tolerance else { return }

        let low = simd_max(first.low, second.low), high = simd_min(first.high, second.high)
        for (axis, along) in [(0, 2), (2, 0)] {
            let width = high[axis] - low[axis]
            guard width > Self.tolerance, width < Self.widest, high[along] - low[along] > Self.widest else { continue }

            // Always the one that starts here, never the one that ends. Otherwise both sides of a seam could dip.
            let (before, after) = first.low[axis] < second.low[axis] ? (first, second) : (second, first)
            guard before.high[axis] == high[axis], after.low[axis] - before.low[axis] > Self.tolerance else { continue }

            dipping.insert(Edge(model: after.model, axis: axis, position: after.low))
        }
    }
}
