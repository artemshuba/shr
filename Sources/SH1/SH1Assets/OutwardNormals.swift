import simd

/// Turns the normals of a character that point into the body.
///
/// The disc stores some that way, such as Harry's at the waist. The original hardly shows it, but a bright sky lights
/// those corners as spots.
struct OutwardNormals {
    /// What one normal of the disc belongs to. Its triangles share the result, so the shading stays smooth.
    private struct Slot: Hashable {
        let joint: Int
        let local, normal: SIMD3<Float>
    }

    /// A normal that leans this far out of any of its triangles is left alone, as a cosine.
    private static let fit: Float = 0.3

    /// The normals of the points in their joints' spaces.
    let normals: [SIMD3<Float>]

    /// - Parameter pose: Any pose of the body. It brings triangles that span two joints together.
    init(_ points: [CharacterModel.Point], pose: [Transform]) {
        var slots = [Slot: (sum: SIMD3<Float>, best: Float)]()
        for start in stride(from: 0, to: points.count, by: 3) {
            let triangle = points[start..<start + 3]
            let corners = triangle.map { pose[$0.joint].point($0.local) }
            let side = simd_cross(corners[1] - corners[0], corners[2] - corners[0]), area = simd_length(side)
            guard area > 0 else { continue }

            for point in triangle {
                let old = slots[Self.slot(point), default: (.zero, -1)]
                let lean = simd_dot(pose[point.joint].basis * point.normal, side) / area
                slots[Self.slot(point)] = (old.sum + side, max(old.best, lean))
            }
        }

        normals = points.map { point in
            guard let slot = slots[Self.slot(point)], slot.best < Self.fit, simd_length(slot.sum) > 0 else {
                return point.normal
            }

            let outward = simd_normalize(pose[point.joint].basis.transpose * slot.sum)
            // Mirroring keeps the normal's lean along the surface.
            return simd_normalize(point.normal - 2 * min(simd_dot(point.normal, outward), 0) * outward)
        }
    }

    private static func slot(_ point: CharacterModel.Point) -> Slot {
        Slot(joint: point.joint, local: point.local, normal: point.normal)
    }
}
