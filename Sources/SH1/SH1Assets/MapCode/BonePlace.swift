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
}
