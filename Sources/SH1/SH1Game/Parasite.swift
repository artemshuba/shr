import SH1Assets

/// Parasite_Update, what has had Cybil in its power. It has no will of its own: the track of the scene moves it.
struct Parasite: Sendable {
    /// Metres that the picture of it needs, though nothing can touch it.
    private static let size: Float = 0.1

    let assets: CarouselRescue
    private(set) var positionQ12: SIMD3<Int>
    private(set) var yaw: Int
    private var playback: EnemyPlayback<ParasiteMotion>
    private(set) var pose: EnemyPose
    /// Chara_ModelCharaIdClear. The blood from it still has to know where it was.
    private(set) var isGone = false

    init(at position: SIMD3<Int>, yaw: Int, assets: CarouselRescue) {
        self.assets = assets
        positionQ12 = position
        self.yaw = yaw
        playback = EnemyPlayback(.writhe, tracks: assets.parasiteTracks)
        pose = EnemyPose(model: assets.parasite, sample: playback.sample, position: position, yaw: yaw)
    }

    /// Dms_CharacterTransformGet
    mutating func place(at position: SIMD3<Int>, yaw: Int) {
        positionQ12 = position
        self.yaw = yaw
        updatePose()
    }

    /// ModelAnim_StatusIncrement
    mutating func dissolve() { playback.link(.dissolve) }

    mutating func leave() { isGone = true }

    private mutating func updatePose() {
        pose = EnemyPose(model: assets.parasite, sample: playback.sample, position: positionQ12, yaw: yaw)
    }
}

extension Parasite: CombatEnemy {
    /// Chara_Spawn gives it no blood of its own, and func_8005F55C has only one for that.
    var blood: BloodSource? { .harry }
    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    var facing: Int { yaw }
    /// Nothing aims at it, and nothing bumps into it.
    var healthQ12: Int { -1 }
    var body: BodyVolume {
        BodyVolume(center: position, bottom: position.y, top: position.y + Self.size, radius: 0)
    }
    var cylinder: ActorCylinder {
        ActorCylinder(point: [position.x, position.z], bottom: position.y, top: position.y + Self.size, radius: 0)
    }
    var lowAimPriority: Bool { false }
    var hasDetectedPlayer: Bool { false }
    var isSilentOnRadio: Bool { true }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: 0) }
    var figure: EnemyFigure? { isGone ? nil : EnemyFigure(model: assets.parasite, pose: pose.characterPose) }

    mutating func take(_ damage: EnemyDamage) {}

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        guard !isGone else { return nil }

        playback.advance(delta: turn.step.delta, tracks: assets.parasiteTracks)
        updatePose()
        return nil
    }
}
