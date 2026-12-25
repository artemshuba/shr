import SHCore
import SH1Assets

extension MonsterIncubator: CombatEnemy {
    /// CHARA_FILE_INFOS row 36, half a metre above its feet.
    private static let cameraLift = 128 * 16
    /// What a hit draws while its guard is down.
    private static let openWound = 7, openPelletWound = 4

    var blood: BloodSource? { .monsterIncubator }
    var facing: Int { control.yaw }
    var healthQ12: Int { control.health }
    /// It ends as CharaFlag_Unk2.
    var lowAimPriority: Bool { control.isBeaten }
    /// CharaFlag_Hit goes while it attacks.
    var hasDetectedPlayer: Bool { control.isGuarded }
    /// MonsterIncubator_Init sets CharaFlag_NoRadioStatic.
    var isSilentOnRadio: Bool { true }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: Self.cameraLift) }
    var aimsAtChest: Bool { true }
    var musicBoss: MusicScene.Boss? { MusicScene.Boss(health: healthQ12, height: positionQ12.y) }
    var figure: EnemyFigure? {
        EnemyFigure(
            model: assets.model, pose: shownPose.characterPose, fade: Float(fall?.fade ?? 0) / 4096)
    }

    func bloodSize(ofHit size: Int, from weapon: Weapon) -> Int {
        guard !control.isGuarded else { return size }

        return weapon == .shotgun ? Self.openPelletWound : Self.openWound
    }

    mutating func take(_ damage: EnemyDamage) { hit(damage.amountQ12) }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        advance(view(turn, of: harry, camera: field.listener.camera), random: &field.random)
        for event in events {
            switch event {
            case .play(let cue, let point, let volume):
                field.play(.cue(cue), at: CombatSpace.world(point), volume: volume)
            case .push(let heading): harry.repel(from: turn.slot, heading: heading)
            case .shock(let damage): harry.shock(damage, from: turn.slot)
            }
        }
        harry.isImmune = control.isBeaten
        return nil
    }

    private func view(_ turn: EnemyTurn, of harry: PlayerInjury, camera: CameraPose) -> MonsterIncubatorView {
        let place = CombatSpace.native(turn.player.position)
        return MonsterIncubatorView(
            step: turn.step,
            harry: .init(position: place, chest: turn.frame.chest ?? place &>> 4, isDead: harry.dead),
            difficulty: turn.frame.difficulty, hasRounds: turn.frame.hasRounds,
            isAhead: { PALCamera.isAhead(Self.world($0), of: camera) },
            project: { point, place, yaw in
                let across = SIMD3(
                    (point.x * CombatAngles.sine(yaw + 1024)) >> 12, point.y,
                    -((point.x * CombatAngles.sine(yaw)) >> 12))
                return PALCamera.project(Self.world(place &+ across), from: camera)
            })
    }

    /// - Parameter point: Native Q8.
    private static func world(_ point: SIMD3<Int>) -> SIMD3<Float> { CombatSpace.world(point &<< 4) }
}
