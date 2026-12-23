import simd

/// Where a ray meets a triangle.
struct RayCrossing {
    /// The shares of the second and the third corner.
    let shares: SIMD2<Float>
    /// From 0 at the start of the ray to 1 at its end.
    let distance: Float
    /// Whether the renderer draws this side when it leaves out the back of a body.
    let isFront: Bool

    /// Möller and Trumbore's test, from either side.
    init?(_ corners: ArraySlice<SIMD3<Float>>, from origin: SIMD3<Float>, along ray: SIMD3<Float>) {
        let a = corners[corners.startIndex]
        let edge1 = corners[corners.startIndex + 1] - a, edge2 = corners[corners.startIndex + 2] - a
        let p = simd_cross(ray, edge2), size = simd_dot(edge1, p)
        guard abs(size) > 1e-9 else { return nil }

        let offset = origin - a, u = simd_dot(offset, p) / size
        let q = simd_cross(offset, edge1), v = simd_dot(ray, q) / size, distance = simd_dot(edge2, q) / size
        guard u >= 0, v >= 0, u + v <= 1, (0...1).contains(distance) else { return nil }

        shares = [u, v]
        self.distance = distance
        isFront = size > 0
    }

    /// The value at this place, from those at the corners.
    func blend<Value: SIMD>(_ values: [Value]) -> Value where Value.Scalar == Float {
        values[0] + (values[1] - values[0]) * shares.x + (values[2] - values[0]) * shares.y
    }
}
