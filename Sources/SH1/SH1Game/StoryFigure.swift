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
