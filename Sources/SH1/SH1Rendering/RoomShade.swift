import simd

/// A person in the light of a room, as an upright pillar. ``LitRoom`` darkens what stands behind it.
struct RoomShade {
    /// How many the shader has room for.
    static let limit = 4

    /// X and Z in the renderer, the lowest and the highest point.
    let vector: SIMD4<Float>

    /// Nobody. The shader stops at a pillar without height.
    static let none = SIMD4<Float>.zero

    /// - Parameters:
    ///   - joints: Around the origin of the body.
    ///   - place: Where that origin is in the renderer.
    init?(joints: [simd_float4x4], place: SIMD3<Float>, yaw: Float) {
        guard !joints.isEmpty else { return nil }

        let turn = simd_quatf(angle: -yaw, axis: [0, 1, 0])
        let points = joints.map { place + turn.act(simd_make_float3($0.columns.3)) }
        let middle = points.reduce(.zero, +) / Float(points.count)
        vector = [middle.x, middle.z, points.map(\.y).min() ?? 0, points.map(\.y).max() ?? 0]
    }
}
