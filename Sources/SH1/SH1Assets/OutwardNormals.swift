import Foundation
import simd

/// Corrects the normals of a character that do not fit its shape.
///
/// The disc stores some that point into the body or along its surface, such as Harry's at the waist, and smooths others
/// around hems and folds until they turn away from one of their triangles. The original blends the light of the corners,
/// which hides most of it. A light for every pixel draws those corners as black spots.
struct OutwardNormals {
    /// A vertex of the body. All triangles with a corner there share it.
    private struct Vertex: Hashable {
        let joint: Int
        let local: SIMD3<Float>
    }

    /// A triangle at a vertex.
    private struct Side {
        /// The unit direction that it faces.
        let direction: SIMD3<Float>
        /// The angle between its edges at the vertex, in radians. It weighs the triangle in the mean.
        let angle: Float
    }

    /// A normal this close to the shape is left alone, as a cosine. It keeps the smooth look that the artists gave it.
    private static let fit: Float = 0.6

    /// The normals of the points in their joints' spaces.
    let normals: [SIMD3<Float>]

    /// - Parameters:
    ///   - pose: Of the body. It brings triangles that span two joints together, which turn with its limbs.
    ///   - sheets: The joints whose triangles have no thickness. The disc lights both of their sides alike, so they keep
    ///     its normals.
    init(_ points: [CharacterModel.Point], pose: [Transform], sheets: Set<Int> = []) {
        var sides = [Vertex: [Side]](), directions = [SIMD3<Float>?]()
        for start in stride(from: 0, to: points.count, by: 3) {
            let triangle = Array(points[start..<start + 3])
            let corners = triangle.map { pose[$0.joint].point($0.local) }
            let cross = simd_cross(corners[1] - corners[0], corners[2] - corners[0]), area = simd_length(cross)
            directions.append(area > 0 ? cross / area : nil)
            guard area > 0 else { continue }

            for (i, point) in triangle.enumerated() {
                let side = Side(direction: cross / area, angle: Self.angle(at: i, of: corners))
                sides[Self.vertex(of: point), default: []].append(side)
            }
        }

        normals = points.indices.map { index in
            let point = points[index]
            guard !sheets.contains(point.joint), let direction = directions[index / 3],
                let around = sides[Self.vertex(of: point)]
            else {
                return point.normal
            }

            let basis = pose[point.joint].basis, authored = basis * point.normal
            let shape = Self.shape(of: around, seenFrom: direction)
            let lean = simd_dot(authored, direction)
            let fits = lean >= Self.fit || lean > 0 && simd_dot(authored, shape) >= Self.fit
            // A joint's axes are whole numbers on the disc, so its turn is not quite one.
            return fits ? point.normal : simd_normalize(basis.transpose * shape)
        }
    }

    /// The mean direction of the triangles that face the same half of space as one of them. The far side of a thin edge
    /// has no part in it.
    private static func shape(of sides: [Side], seenFrom direction: SIMD3<Float>) -> SIMD3<Float> {
        let sum = sides.reduce(into: SIMD3<Float>.zero) { sum, side in
            if simd_dot(side.direction, direction) > 0 { sum += side.direction * side.angle }
        }
        return simd_normalize(sum)
    }

    private static func angle(at index: Int, of corners: [SIMD3<Float>]) -> Float {
        let next = simd_normalize(corners[(index + 1) % 3] - corners[index])
        let last = simd_normalize(corners[(index + 2) % 3] - corners[index])
        return acos(simd_clamp(simd_dot(next, last), -1, 1))
    }

    private static func vertex(of point: CharacterModel.Point) -> Vertex {
        Vertex(joint: point.joint, local: point.local)
    }
}
