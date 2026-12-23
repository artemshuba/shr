import SH1Assets
import SHCore
import simd

/// Finds whether anything covers the flashlight. The original draws a white pixel there and reads it back.
struct LampOcclusion {
    /// A character in the pose of the frame.
    struct Body {
        /// Nobody reaches further from the place where they stand.
        private static let reach: Float = 3

        let skin: CharacterSkin
        let pose: CharacterPose
        let position: SIMD3<Float>
        let yaw: Float

        func covers(from eye: SIMD3<Float>, along ray: SIMD3<Float>) -> Bool {
            let nearest = simd_clamp(simd_dot(position - eye, ray) / simd_length_squared(ray), 0, 1)
            guard simd_distance(eye + ray * nearest, position) < Self.reach else { return false }

            // Into the body's space, where the joints are.
            let turn = simd_quatf(angle: yaw, axis: [0, 1, 0])
            let origin = turn.act(eye - position), way = turn.act(ray)
            return skin.parts.contains { part in
                guard part.variant.map(pose.variants.contains) ?? true else { return false }

                let points = part.corners.map { corner -> SIMD3<Float> in
                    let point = pose.joints[corner.joint] * SIMD4(corner.point, 1)
                    return [point.x, point.y, point.z]
                }
                return stride(from: 0, to: points.count, by: 3).contains { first in
                    LampOcclusion.crosses(points[first..<(first + 3)], from: origin, along: way)
                }
            }
        }
    }

    /// The ray ends this far before the lamp. The original compares steps of 1/32 m.
    private static let gap: Float = 1 / 32

    private let street: StreetRay
    private let origin: SIMD3<Float>

    /// - Parameter origin: Where the renderer's space begins on the street.
    init(street: MapScene, origin: SIMD3<Float>) {
        self.street = StreetRay(street.batches)
        self.origin = origin
    }

    func hides(_ lamp: SIMD3<Float>, from eye: SIMD3<Float>, bodies: [Body]) -> Bool {
        let ray = lamp - eye, length = simd_length(ray)
        guard length > Self.gap else { return false }

        let way = ray * (1 - Self.gap / length)
        return bodies.contains { $0.covers(from: eye, along: way) }
            || street.first(from: eye + origin, along: way) != nil
    }

    /// Möller and Trumbore's test, from either side.
    private static func crosses(
        _ corners: ArraySlice<SIMD3<Float>>, from origin: SIMD3<Float>, along ray: SIMD3<Float>
    ) -> Bool {
        let a = corners[corners.startIndex]
        let edge1 = corners[corners.startIndex + 1] - a, edge2 = corners[corners.startIndex + 2] - a
        let p = simd_cross(ray, edge2), size = simd_dot(edge1, p)
        guard abs(size) > 1e-9 else { return false }

        let offset = origin - a, u = simd_dot(offset, p) / size
        let q = simd_cross(offset, edge1), v = simd_dot(ray, q) / size
        return u >= 0 && v >= 0 && u + v <= 1 && (0...1).contains(simd_dot(edge2, q) / size)
    }
}
