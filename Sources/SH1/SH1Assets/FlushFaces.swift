import simd

/// Finds the faces that lie flat on larger ones, such as posters on a wall.
///
/// The original has no depth buffer. It sorts a face by its farthest corner, `func_80057B7C` and those next to it, so a
/// face within a larger one is never behind it and shows. With a depth buffer the two flicker, so the smaller one gets
/// the depth of a decal.
struct FlushFaces {
    /// Three or four corners of the disc, in the order of a strip.
    struct Face {
        let batch: Int
        /// Its triangles in the batch.
        let triangles: Range<Int>
        /// How many layers lie above it: ``MapScene/Batch/depths``.
        let depth: Int
        let corners: [SIMD3<Float>]
    }

    /// A face in its plane. It has no arrays, because a street has 200,000 of them.
    private struct Outline {
        /// The corners around the face. The last one of a triangle stands twice.
        let ring: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)
        let normal, center: SIMD3<Float>
        let distance, area: Float
        let depth: Int

        /// Nil for a face without an area.
        init?(_ face: Face) {
            let corners = face.corners
            ring = (corners[0], corners[1], corners[corners.count - 1], corners[2])
            let across = simd_cross(ring.2 - ring.0, ring.3 - ring.1), length = simd_length(across)
            guard length > FlushFaces.leastArea else { return nil }

            normal = across / length
            distance = simd_dot(normal, ring.0)
            area = length / 2
            center = corners.reduce(.zero, +) / Float(corners.count)
            depth = face.depth
        }

        var low: SIMD3<Float> { simd_min(simd_min(ring.0, ring.1), simd_min(ring.2, ring.3)) }
        var high: SIMD3<Float> { simd_max(simd_max(ring.0, ring.1), simd_max(ring.2, ring.3)) }

        private func isFlat(_ point: SIMD3<Float>) -> Bool {
            abs(simd_dot(normal, point) - distance) < FlushFaces.thickness
        }

        /// A point on an edge is outside without a margin. The faces next to this one touch it there.
        ///
        /// - Parameter margin: How far outside of an edge still counts as inside, in meters.
        func contains(_ point: SIMD3<Float>, margin: Float) -> Bool {
            func isInside(_ start: SIMD3<Float>, _ end: SIMD3<Float>) -> Bool {
                let edge = end - start, length = simd_length(edge)
                return length == 0 || simd_dot(simd_cross(edge, point - start), normal) > -margin * length
            }
            return isInside(ring.0, ring.1) && isInside(ring.1, ring.2) && isInside(ring.2, ring.3)
                && isInside(ring.3, ring.0)
        }

        /// Whether another face is smaller, lies in the plane of this one and looks the same way.
        func isBelow(_ other: Outline) -> Bool {
            area > other.area * FlushFaces.leastShare && depth == other.depth
                && simd_dot(normal, other.normal) > FlushFaces.sameWay
                && isFlat(other.ring.0) && isFlat(other.ring.1) && isFlat(other.ring.2) && isFlat(other.ring.3)
        }

        /// Whether these faces cover this one. A poster can hang over the seam of two parts of a wall.
        func lies(on others: [Outline]) -> Bool {
            func isCovered(_ corner: SIMD3<Float>) -> Bool {
                others.contains { $0.contains(corner, margin: FlushFaces.margin) }
            }
            return isCovered(ring.0) && isCovered(ring.1) && isCovered(ring.2) && isCovered(ring.3)
        }
    }

    /// The faces by the cubes of space that they touch, so that only neighbors are compared.
    private struct Grid {
        private struct Entry {
            let cell: Int
            let face: Int32
        }

        /// The side of a cube in meters.
        private static let size: Float = 2
        /// More cubes than any map has along one axis.
        private static let width = 1 << 16

        private var entries = [Entry]()

        init(_ outlines: [Outline?]) {
            entries.reserveCapacity(outlines.count * 2)
            for (index, outline) in outlines.enumerated() {
                guard let outline else { continue }

                Self.visit(from: outline.low, to: outline.high) { cell in
                    entries.append(Entry(cell: cell, face: Int32(index)))
                }
            }
            entries.sort { $0.cell < $1.cell }
        }

        private static func visit(from low: SIMD3<Float>, to high: SIMD3<Float>, _ body: (Int) -> Void) {
            let first = place(low), last = place(high)
            for x in first.x...last.x {
                for y in first.y...last.y {
                    for z in first.z...last.z { body(number([x, y, z])) }
                }
            }
        }

        private static func place(_ point: SIMD3<Float>) -> SIMD3<Int> {
            SIMD3<Int>((point / size).rounded(.down))
        }

        private static func number(_ place: SIMD3<Int>) -> Int { (place.x * width + place.y) * width + place.z }

        private func visit(cell: Int, _ body: (Int) -> Void) {
            var low = 0, high = entries.count
            while low < high {
                let middle = (low + high) / 2
                if entries[middle].cell < cell { low = middle + 1 } else { high = middle }
            }
            while low < entries.count, entries[low].cell == cell {
                body(Int(entries[low].face))
                low += 1
            }
        }

        func visit(at point: SIMD3<Float>, _ body: (Int) -> Void) {
            visit(cell: Self.number(Self.place(point)), body)
        }

        func visit(around outline: Outline, _ body: (Int) -> Void) {
            Self.visit(from: outline.low, to: outline.high) { visit(cell: $0, body) }
        }
    }

    /// Half a disc unit. Faces nearer than this share a plane.
    private static let thickness: Float = 0.5 / 256
    /// How far a face may reach over the edge of the others. A poster of the mall does so by five disc units.
    private static let margin: Float = 6.0 / 256
    /// How much larger the face below has to be. Two equal ones have no order.
    private static let leastShare: Float = 1.25
    /// The cosine between the normals of faces that look the same way.
    private static let sameWay: Float = 0.9999
    /// Twice the area of the smallest face, in square meters.
    private static let leastArea: Float = 1e-5

    /// The faces that lie on others of their layer.
    static func find(in faces: [Face]) -> [Face] {
        let outlines = faces.map { Outline($0) }, grid = Grid(outlines)
        return faces.indices.compactMap { index in
            guard let outline = outlines[index] else { return nil }

            // Most faces have nothing below their middle.
            let center = outline.center
            var hasFloor = false
            grid.visit(at: center) { other in
                guard !hasFloor, let below = outlines[other], below.isBelow(outline) else { return }

                hasFloor = below.contains(center, margin: 0)
            }
            guard hasFloor else { return nil }

            var below = [Outline]()
            grid.visit(around: outline) { other in
                if let face = outlines[other], face.isBelow(outline) { below.append(face) }
            }
            return outline.lies(on: below) ? faces[index] : nil
        }
    }
}

extension FlushFaces.Face {
    init(batch: Int, triangles: Range<Int>, in source: MapScene.Batch) {
        // The second triangle has the fourth corner at its end.
        let first = triangles.lowerBound * 3, places = triangles.count == 1 ? [2, 1, 0] : [2, 1, 0, 5]
        self.init(
            batch: batch, triangles: triangles, depth: source.depths[triangles.lowerBound] ?? 0,
            corners: places.map { source.corners[first + $0].position })
    }
}
