import SH1Assets

/// A Groaner's model and hit volumes. Tests replace the disc shapes with fixed ones.
struct GroanerForm: Sendable {
    /// A fixed upright body for scenes without disc assets.
    static let upright = GroanerForm { dog in
        BodyVolume(center: [dog.position.x, 0.6, dog.position.z], bottom: 0.3, top: 0.8, radius: 0.25)
    }

    /// The standing key whose lowest vertex touches the ground.
    private static let standingKey = 191

    let model: CharacterModel?
    /// The model origin above the ground, metres.
    let height: Float
    let body: @Sendable (Groaner) -> BodyVolume
    let cylinder: @Sendable (Groaner) -> ActorCylinder

    init(body: @escaping @Sendable (Groaner) -> BodyVolume) {
        model = nil
        height = 0
        self.body = body
        cylinder = { dog in
            ActorCylinder(
                point: dog.point, bottom: dog.position.y, top: dog.position.y + 0.8, radius: 0.14, inner: body(dog))
        }
    }

    init(_ assets: CombatAssets) {
        let shapes = assets.dogCollision
        model = assets.dog
        height = -(assets.dog.positions(frame: Self.standingKey).map(\.y).min() ?? 0) / 256
        body = { BodyVolume($0, shapes: shapes) }
        cylinder = { dog in
            ActorCylinder(position: dog.position, yaw: dog.movement.yaw, shape: shapes.shape(dog.playback.rows))
        }
    }
}
