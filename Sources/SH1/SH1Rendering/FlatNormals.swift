import AtomicBase
import simd

/// The normals of a map for the lights of Dynamic and Enhanced.
///
/// The disc smooths the corners of benches and boxes, up to 70 degrees away from their flat faces. The original lamp
/// always leaves such a corner some light, `func_80057658`. A light of the engine follows the normal to the letter, and
/// a lamp right in front of the face would leave its corner black.
enum FlatNormals {
    /// The cosine of the largest angle between a normal and its face, 37 degrees. The smoothing still shows.
    static let least: Float = 0.8

    /// - Parameter vertices: Three for each triangle.
    /// - Returns: Nil if all of them are near their faces already.
    static func limit(_ vertices: [Vertex]) -> [Vertex]? {
        var result = vertices, hasChanged = false
        for start in stride(from: 0, to: vertices.count - 2, by: 3) {
            let places = (start..<start + 3).map { vector(vertices[$0].position) }
            let across = simd_cross(places[1] - places[0], places[2] - places[0]), length = simd_length(across)
            guard length > 0 else { continue }

            for index in start..<start + 3 {
                let normal = vector(vertices[index].normal)
                guard let limited = limit(normal, to: across / length) else { continue }

                result[index].normal = Vector3(limited.x, limited.y, limited.z)
                hasChanged = true
            }
        }
        return hasChanged ? result : nil
    }

    /// - Returns: Nil for a normal that stays. The few on the inner side of a face do, and those of a face without light.
    static func limit(_ normal: SIMD3<Float>, to face: SIMD3<Float>) -> SIMD3<Float>? {
        let upright = simd_dot(normal, face)
        guard upright > 0, upright < least else { return nil }

        return least * face + (1 - least * least).squareRoot() * simd_normalize(normal - upright * face)
    }

    private static func vector(_ value: Vector3) -> SIMD3<Float> { [value.x, value.y, value.z] }
}
