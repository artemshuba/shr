import simd

/// Corrects the normals of a character that point into the body or along its surface.
///
/// The disc stores some that way, such as Harry's at the waist and one between his back pockets. The original blends
/// the light of the corners, which hides most of it. A light for every pixel draws those corners as spots.
struct OutwardNormals {
    /// What one normal of the disc belongs to. Its triangles share the result, so the shading stays smooth.
    private struct Slot: Hashable {
        let joint: Int
        let local, normal: SIMD3<Float>
    }

    /// The triangles around a slot, in the space of its joint.
    private struct Surface {
        /// The sum of the triangles' directions, weighted by their areas.
        var sum = SIMD3<Float>.zero
        /// The unit direction of each triangle.
        var sides = [SIMD3<Float>]()

        /// Whether `normal` leans far enough out of one of the triangles.
        func fits(_ normal: SIMD3<Float>) -> Bool {
            sides.contains { simd_dot($0, normal) >= OutwardNormals.fit }
        }

        func corrected(_ normal: SIMD3<Float>) -> SIMD3<Float> {
            guard !fits(normal), simd_length(sum) > 0 else { return normal }

            let outward = simd_normalize(sum)
            // Mirroring keeps the normal's lean along the surface.
            let mirrored = simd_normalize(normal - 2 * min(simd_dot(normal, outward), 0) * outward)
            // One that lies along the surface has no side to turn to. The triangles of a thin edge cancel out.
            return fits(mirrored) || !fits(outward) ? mirrored : outward
        }
    }

    /// A normal that leans this far out of any of its triangles is left alone, as a cosine.
    private static let fit: Float = 0.3

    /// The normals of the points in their joints' spaces.
    let normals: [SIMD3<Float>]

    /// - Parameter pose: Any pose of the body. It brings triangles that span two joints together.
    init(_ points: [CharacterModel.Point], pose: [Transform]) {
        var surfaces = [Slot: Surface]()
        for start in stride(from: 0, to: points.count, by: 3) {
            let triangle = points[start..<start + 3]
            let corners = triangle.map { pose[$0.joint].point($0.local) }
            let side = simd_cross(corners[1] - corners[0], corners[2] - corners[0]), area = simd_length(side)
            guard area > 0 else { continue }

            for point in triangle {
                let local = pose[point.joint].basis.transpose * side
                surfaces[Self.slot(point), default: Surface()].sum += local
                surfaces[Self.slot(point), default: Surface()].sides.append(local / area)
            }
        }

        let corrected = Dictionary(
            uniqueKeysWithValues: surfaces.map { slot, surface in (slot, surface.corrected(slot.normal)) })
        normals = points.map { corrected[Self.slot($0)] ?? $0.normal }
    }

    private static func slot(_ point: CharacterModel.Point) -> Slot {
        Slot(joint: point.joint, local: point.local, normal: point.normal)
    }
}
