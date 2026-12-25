import SH1Assets
import SHCore
import simd

/// Somebody other than Harry whom a scene shows.
package struct StoryFigure: Sendable {
    package let model: CharacterModel
    package let position: SIMD3<Float>
    package let yaw: Float
    package let sample: PoseSample
    package let blend: PoseBlend
    /// The interchangeable parts of the model that show. Nil for the usual ones.
    package var hands: Set<Int>?
    package var look = BodyLook.solid
    /// How much of the light on the body is gone, from 0 to 1.
    package var fade: Float = 0
    /// Tells figures of the same model apart.
    package var id = 0
    /// How large the model is along the axes of its root.
    package var scale = SIMD3<Float>.one
}

extension StoryFigure {
    package var pose: CharacterPose {
        let pose = model.pose(sample: sample, from: blend.previous, blend: blend.weight, hands: hands)
        return scale == .one ? pose : pose.scaled(by: scale)
    }

    /// Where its bones are in the world.
    var bones: [BonePlace] {
        let axes = simd_float3x3(diagonal: [1, -1, -1]), unit: Float = 256
        let turn = axes * simd_float3x3(simd_quatf(angle: -yaw, axis: [0, 1, 0]))
        let origin = axes * (position + [0, model.rootHeight, 0])
        return pose.joints.map { joint in
            func column(_ index: Int) -> SIMD3<Float> { [joint[index].x, joint[index].y, joint[index].z] }
            let basis = simd_float3x3(column(0), column(1), column(2)) * unit
            return BonePlace(axes: turn * basis, position: origin + turn * column(3))
        }
    }

    func bone(_ index: Int) -> BonePlace? {
        let bones = bones
        return bones.indices.contains(index) ? bones[index] : nil
    }
}

extension StoryFigure {
    /// Somebody whom the functions of a map move. Their poses name the keys themselves.
    init(_ actor: ProgramActor, model: CharacterModel) {
        self.init(
            model: model, position: actor.position, yaw: Float(actor.yaw) * .pi / 2048,
            sample: PoseSample(frame: actor.pose.from, next: actor.pose.to, fraction: actor.pose.share),
            blend: PoseBlend(), hands: actor.parts ?? [], look: Self.look(of: actor, model: model), fade: actor.fade,
            id: actor.slot, scale: actor.scale)
    }

    private static func look(of actor: ProgramActor, model: CharacterModel) -> BodyLook {
        guard actor.isTransparent ?? model.isGlow else { return .solid }

        return actor.blendMode == .average ? .blends : .glows
    }
}
