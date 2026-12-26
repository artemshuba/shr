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
    /// Another pose for the upper half of the body.
    package var torso: PoseSample?
    /// The interchangeable parts of the model that show. Nil for the usual ones.
    package var hands: Set<Int>?
    package var look = BodyLook.solid
    /// How much of the light on the body is gone, from 0 to 1.
    package var fade: Float = 0
    /// Tells figures of the same model apart.
    package var id = 0
    /// How large its bones are along their own axes, by their numbers.
    package var scales = [Int: SIMD3<Float>]()
    /// How far the body leans, in units of the original with 4096 to a turn.
    package var pitch = 0, roll = 0
}

extension StoryFigure {
    package var pose: CharacterPose {
        let pose = model.pose(sample: sample, from: blend.previous, blend: blend.weight, hands: hands, torso: torso)
        return model.tilted(model.scaled(pose, by: scales), pitch: pitch, roll: roll)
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
            blend: PoseBlend(),
            torso: actor.torso.map { PoseSample(frame: $0.from, next: $0.to, fraction: $0.share) },
            hands: actor.parts ?? [], look: Self.look(of: actor, model: model), fade: actor.fade, id: actor.slot,
            scales: actor.scales, pitch: actor.pitch, roll: actor.roll)
    }

    private static func look(of actor: ProgramActor, model: CharacterModel) -> BodyLook {
        guard actor.isTransparent ?? model.isGlow else { return .solid }

        return actor.blendMode == .average ? .blends : .glows
    }
}
