import SHCore
import simd

/// What the renderer needs to show a model in one pose.
package struct CharacterPose: Sendable {
    /// Each joint's space to the model's, in metres with Y up.
    package let joints: [simd_float4x4]
    /// The interchangeable hands to show, by their ILM numbers.
    package let variants: Set<Int>
}

extension CharacterPose {
    init(_ skeleton: [Transform], variants: Set<Int> = []) {
        self.init(joints: skeleton.map { .metres(columns: $0.basis, offset: $0.offset) }, variants: variants)
    }

    /// Bones keep the work matrices' rounding, but the vertices they move are no longer cut down to 1/256 m one
    /// by one as ``CombatBone/point(_:)`` does.
    init(_ bones: [CombatBone]) {
        self.init(joints: bones.map(\.matrix), variants: [])
    }
}

private extension CombatBone {
    /// What cutting a vertex down to a whole unit takes off it on average. Without it the mesh would sit half a
    /// unit away from the contact points on the same bones.
    static let meanRounding: Float = 0.5

    var matrix: simd_float4x4 {
        .metres(
            columns: simd_float3x3(rows: [SIMD3<Float>(x), SIMD3<Float>(y), SIMD3<Float>(z)]) * (1.0 / 4096),
            offset: SIMD3<Float>(offset) - Self.meanRounding)
    }
}

private extension simd_float4x4 {
    /// Turns the disc's axes (Y down, Z backwards) and its 1/256 m into the renderer's.
    static func metres(columns basis: simd_float3x3, offset: SIMD3<Float>) -> Self {
        let scale = SIMD3<Float>(1, -1, -1) / 256
        return Self(
            SIMD4(basis.columns.0 * scale, 0), SIMD4(basis.columns.1 * scale, 0),
            SIMD4(basis.columns.2 * scale, 0), SIMD4(offset * scale, 1))
    }
}
