import SHCore
import SH1Assets

extension Incubus: CombatEnemy {
    /// What a hit draws while its guard is down.
    private static let openWound = 7, openPelletWound = 4

    var blood: BloodSource? { .incubus }
    var facing: Int { control.yaw }
    var healthQ12: Int { control.health }
    var lowAimPriority: Bool { false }
    /// CharaFlag_Hit goes while it attacks.
    var hasDetectedPlayer: Bool { control.isGuarded }
    /// Incubus_Init sets CharaFlag_NoRadioStatic.
    var isSilentOnRadio: Bool { true }
    var leaping: Bool { false }
    /// CHARA_FILE_INFOS row 22, `CameraAnchor_Camera`. The camera looks as high as the boss says.
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: 0, floor: lookHeight) }
    var aimsAtChest: Bool { true }
    var musicBoss: MusicScene.Boss? { MusicScene.Boss(isHit: control.isGuarded) }
    var figure: EnemyFigure? {
        EnemyFigure(
            model: assets.model, pose: shownPose.characterPose, fade: Float(fade) / 4096,
            look: isGlowing ? .glows : .solid)
    }

    func bloodSize(ofHit size: Int, from weapon: Weapon) -> Int {
        guard !control.isGuarded else { return size }

        return weapon == .shotgun ? Self.openPelletWound : Self.openWound
    }

    mutating func take(_ damage: EnemyDamage) { hit(damage.amountQ12) }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        advance(FinaleView(turn, of: harry, camera: field.listener.camera), random: &field.random)
        for event in events {
            switch event {
            case .play(let cue, let point, let volume), .lightning(.play(let cue, let point, let volume)):
                field.play(.cue(cue), at: CombatSpace.world(point), volume: volume)
            case .lightning(.shock(let damage)): harry.shock(damage, from: turn.slot)
            }
        }
        return nil
    }
}
