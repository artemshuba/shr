import simd

/// Where a bone of a character is in the world. Metres on the axes of the original, with Y down.
package struct BonePlace: Sendable, Equatable {
    /// The directions of the bone's own axes.
    package let axes: simd_float3x3
    package let position: SIMD3<Float>

    package init(axes: simd_float3x3, position: SIMD3<Float>) {
        self.axes = axes
        self.position = position
    }

    /// - Parameters:
    ///   - joint: One of ``CharacterPose/joints``.
    ///   - origin: The model's in the world, in metres on the axes of the renderer.
    package init(_ joint: simd_float4x4, origin: SIMD3<Float>, yaw: Float) {
        let native = SIMD3<Float>(1, -1, -1), turn = simd_float3x3(simd_quatf(angle: -yaw, axis: [0, 1, 0]))
        func turned(_ column: SIMD4<Float>) -> SIMD3<Float> { turn * SIMD3(column.x, column.y, column.z) * native }
        let columns = joint.columns
        self.init(
            axes: simd_float3x3(
                simd_normalize(turned(columns.0)), simd_normalize(turned(columns.1)),
                simd_normalize(turned(columns.2))),
            position: origin * native + turned(columns.3))
    }
}
