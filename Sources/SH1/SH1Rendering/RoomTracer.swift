import SH1Assets
import simd

/// Follows light through the triangles of a room.
struct RoomTracer: Sendable {
    struct Hit {
        let distance: Float
        /// Square to the triangle, on the side that is drawn.
        let normal: SIMD3<Float>
        /// Whether the ray met the side that is drawn.
        let isFront: Bool
    }

    private struct Triangle {
        let corner, edge1, edge2: SIMD3<Float>

        var middle: SIMD3<Float> { corner + (edge1 + edge2) / 3 }
        var low: SIMD3<Float> { simd_min(corner, simd_min(corner + edge1, corner + edge2)) }
        var high: SIMD3<Float> { simd_max(corner, simd_max(corner + edge1, corner + edge2)) }
    }

    /// A box around some triangles. An inner one has two boxes in it, at `first` and `first + 1`.
    private struct Box {
        var low = SIMD3<Float>(repeating: .infinity), high = SIMD3<Float>(repeating: -.infinity)
        var first = 0, count = 0
    }

    /// The most triangles in a box without others.
    private static let leaf = 4
    /// Boxes that wait during one search. The tree halves its triangles, so this is far more than it needs.
    private static let depth = 64

    private var triangles = [Triangle]()
    private var boxes = [Box]()

    /// - Parameter corners: Three for each triangle, in metres.
    init(_ corners: [SIMD3<Float>]) {
        triangles = stride(from: 0, to: corners.count - 2, by: 3).map {
            Triangle(corner: corners[$0], edge1: corners[$0 + 1] - corners[$0], edge2: corners[$0 + 2] - corners[$0])
        }
        boxes = [Box()]
        divide(0, triangles.indices)
    }

    /// - Parameter ray: Its length is where the search ends.
    func first(from origin: SIMD3<Float>, along ray: SIMD3<Float>) -> Hit? {
        search(from: origin, along: ray, stopsAtAny: false)
    }

    func isBlocked(from origin: SIMD3<Float>, along ray: SIMD3<Float>) -> Bool {
        search(from: origin, along: ray, stopsAtAny: true) != nil
    }

    private mutating func divide(_ index: Int, _ range: Range<Int>) {
        var box = Box()
        for triangle in triangles[range] {
            box.low = simd_min(box.low, triangle.low)
            box.high = simd_max(box.high, triangle.high)
        }
        box.first = range.lowerBound
        box.count = range.count
        defer { boxes[index] = box }
        guard range.count > Self.leaf else { return }

        let size = box.high - box.low
        let axis = size.x > size.y && size.x > size.z ? 0 : size.y > size.z ? 1 : 2
        triangles[range].sort { $0.middle[axis] < $1.middle[axis] }
        let middle = range.lowerBound + range.count / 2, child = boxes.count
        boxes.append(contentsOf: [Box(), Box()])
        divide(child, range.lowerBound..<middle)
        divide(child + 1, middle..<range.upperBound)
        box.first = child
        box.count = 0
    }

    private func search(from origin: SIMD3<Float>, along ray: SIMD3<Float>, stopsAtAny: Bool) -> Hit? {
        guard !triangles.isEmpty else { return nil }

        let inverse = 1 / ray
        var nearest: Float = 1, found: Hit?
        withUnsafeTemporaryAllocation(of: Int.self, capacity: Self.depth) { waiting in
            var count = 1
            waiting[0] = 0
            while count > 0 {
                count -= 1
                let box = boxes[waiting[count]]
                guard Self.meets(box, origin, inverse, before: nearest) else { continue }

                if box.count == 0 {
                    waiting[count] = box.first
                    waiting[count + 1] = box.first + 1
                    count += 2
                    continue
                }
                for triangle in triangles[box.first..<box.first + box.count] {
                    guard let hit = Self.crossing(triangle, origin, ray), hit.distance < nearest else { continue }

                    nearest = hit.distance
                    found = hit
                    if stopsAtAny { return }
                }
            }
        }
        return found
    }

    private static func meets(
        _ box: Box, _ origin: SIMD3<Float>, _ inverse: SIMD3<Float>, before end: Float
    ) -> Bool {
        let a = (box.low - origin) * inverse, b = (box.high - origin) * inverse
        return max(simd_reduce_max(simd_min(a, b)), 0) <= min(simd_reduce_min(simd_max(a, b)), end)
    }

    /// Möller and Trumbore's test, see ``RayCrossing``.
    private static func crossing(_ triangle: Triangle, _ origin: SIMD3<Float>, _ ray: SIMD3<Float>) -> Hit? {
        let p = simd_cross(ray, triangle.edge2), size = simd_dot(triangle.edge1, p)
        guard abs(size) > 1e-9 else { return nil }

        let offset = origin - triangle.corner, u = simd_dot(offset, p) / size
        guard u >= 0, u <= 1 else { return nil }

        let q = simd_cross(offset, triangle.edge1), v = simd_dot(ray, q) / size
        let distance = simd_dot(triangle.edge2, q) / size
        guard v >= 0, u + v <= 1, distance > 0 else { return nil }

        let normal = simd_normalize(simd_cross(triangle.edge1, triangle.edge2))
        return Hit(distance: distance, normal: normal, isFront: size > 0)
    }
}
