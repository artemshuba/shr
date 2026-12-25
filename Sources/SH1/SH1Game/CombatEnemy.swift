import SH1Assets
import simd

/// One enemy in an encounter slot.
///
/// A new kind implements this protocol and gets a row in ``CombatOpponents``.
/// Targeting, traces, effects, rendering and the player's code only use these
/// requirements. Each kind keeps the update order of its own map function.
protocol CombatEnemy: Sendable {
    /// Nil for what does not bleed.
    var blood: BloodSource? { get }
    /// What a hit sounds like. Nil for the sound of the weapon.
    var hitCue: CombatCue? { get }
    /// How close Harry has to be for a kick or a stomp, Q12 metres.
    var finishRadius: Int { get }

    var position: SIMD3<Float> { get }
    /// The body's Q12 yaw, which can differ from the direction of travel.
    var facing: Int { get }
    /// Negative once the slot is retired.
    var healthQ12: Int { get }
    /// Whether it still counts as an opponent.
    var isAlive: Bool { get }
    /// The inner volume for shots, swings and aim.
    var body: BodyVolume { get }
    /// The outer volume for movement.
    var cylinder: ActorCylinder { get }
    var collidable: Bool { get }
    /// The further bodies that keep others out, such as the length of a worm. Rays pass through them.
    var limbs: [ActorCylinder] { get }
    /// Whether ``cylinder`` stops the others. A boss may have another way to keep them out.
    var isSolid: Bool { get }
    /// CharaFlag_Unk2, a knocked down enemy. Aim prefers the others.
    var lowAimPriority: Bool { get }
    /// The camera prefers an enemy that stands. A Stalker keeps it while it lies.
    var yieldsCamera: Bool { get }
    /// An unaware enemy takes four times the melee damage.
    var hasDetectedPlayer: Bool { get }
    /// Whether the game has crossed it off the enemies of its map, so that it never comes back:
    /// Savegame_EnemyStateUpdate.
    var isCrossedOff: Bool { get }
    /// CharaFlag_NoRadioStatic, an enemy that the radio does not hear.
    var isSilentOnRadio: Bool { get }
    /// charaGroupFlags[3]. One enemy at a time holds it during its attack.
    var leaping: Bool { get }
    /// Where the camera looks when this is the nearest enemy.
    var cameraAnchor: CameraAnchor { get }
    /// What the renderer draws. Nil without disc assets.
    var figure: EnemyFigure? { get }
    /// Whether it needs to know where ``EnemyFrame/chest`` is.
    var aimsAtChest: Bool { get }
    /// What the music of a map listens to. Nil for everyone but a boss.
    var musicBoss: MusicScene.Boss? { get }

    /// How much blood a hit draws, from the usual size of the attack. Combat_HitApply
    func bloodSize(ofHit size: Int, from weapon: Weapon) -> Int
    mutating func take(_ damage: EnemyDamage)

    /// Runs one NPC update. The returned strike is applied before ``speak(_:field:)``.
    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike?

    /// Sounds that the original draws and plays after the motion.
    mutating func speak(_ turn: EnemyTurn, field: inout CombatField)

    /// A call from another slot in the same pass.
    mutating func hear(_ call: EnemyPack.Call, pack: inout EnemyPack)
}

extension CombatEnemy {
    var hitCue: CombatCue? { nil }
    var finishRadius: Int { 3481 }
    var collidable: Bool { healthQ12 >= 0 }
    var isSolid: Bool { collidable }
    var limbs: [ActorCylinder] { [] }
    /// Everything that others bump into, in the order in which the original looks at it.
    var obstacles: [ActorCylinder] { [cylinder] + limbs }
    var yieldsCamera: Bool { lowAimPriority }
    var isAlive: Bool { healthQ12 > 0 }
    var musicBoss: MusicScene.Boss? { nil }
    var aimsAtChest: Bool { false }
    var isCrossedOff: Bool { false }
    var isSilentOnRadio: Bool { false }
    var hp: Int { (healthQ12 + 4095) >> 12 }
    var point: SIMD2<Float> { [position.x, position.z] }

    func bloodSize(ofHit size: Int, from weapon: Weapon) -> Int { size }
    mutating func speak(_ turn: EnemyTurn, field: inout CombatField) {}
    mutating func hear(_ call: EnemyPack.Call, pack: inout EnemyPack) {}
}
