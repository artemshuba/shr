import simd

/// What the functions of a map do to a whole body after its bones have their pose.
extension CharacterModel {
    /// Chara_ModelBoneScaleSet. The bones that hang from another one grow and move with it.
    ///
    /// - Parameter scales: How large the bones are along their own axes, by their numbers.
    package func scaled(_ pose: CharacterPose, by scales: [Int: SIMD3<Float>]) -> CharacterPose {
        let changes = scales.reduce(into: [Int: simd_float4x4]()) { changes, entry in
            guard pose.joints.indices.contains(entry.key), entry.value != .one else { return }

            let joint = pose.joints[entry.key]
            changes[entry.key] = joint * simd_float4x4(diagonal: SIMD4(entry.value, 1)) * joint.inverse
        }
        guard !changes.isEmpty else { return pose }

        let joints = pose.joints.enumerated().map { index, joint in
            var result = joint, bone = index
            while motion.joints.indices.contains(bone) {
                if let change = changes[bone] { result = change * result }
                bone = motion.joints[bone].parent
            }
            return result
        }
        return CharacterPose(joints: joints, variants: pose.variants)
    }

    /// Math_MatrixTransform without the turn around the vertical axis, which comes later. The body turns around the
    /// point on the floor below it.
    ///
    /// - Parameters:
    ///   - pitch: Around X, in units of the original with 4096 to a turn.
    ///   - roll: The same around Z.
    package func tilted(_ pose: CharacterPose, pitch: Int, roll: Int) -> CharacterPose {
        guard pitch != 0 || roll != 0 else { return pose }

        // A model has Y up, so that it rolls the other way than on the disc.
        let unit = Float.pi / 2048, floor = SIMD3<Float>(0, rootHeight, 0)
        let turn = simd_float4x4(
            simd_quatf(angle: Float(pitch) * unit, axis: [1, 0, 0])
                * simd_quatf(angle: Float(-roll) * unit, axis: [0, 0, 1]))
        let change = Self.shift(-floor) * turn * Self.shift(floor)
        return CharacterPose(joints: pose.joints.map { change * $0 }, variants: pose.variants)
    }

    private static func shift(_ offset: SIMD3<Float>) -> simd_float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(offset, 1)
        return matrix
    }
}
