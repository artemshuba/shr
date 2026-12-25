import SHCore
import SH1Assets
import simd

extension Puppet: HoldingEnemy {
    /// CHARA_FILE_INFOS rows 16 and 18, -0.9 m in Q8.
    private static let cameraLift = 230 * 16
    /// The original animates enemies within this distance, metres.
    private static let visibleDistance: Float = 15

    var blood: BloodSource? { .puppet }
    var facing: Int { control.yaw }
    var healthQ12: Int { health.amount }
    var collidable: Bool { solid }
    var lowAimPriority: Bool { control.fallen }
    var yieldsCamera: Bool { false }
    /// PuppetNurse_Init sets CharaFlag_Hit.
    var hasDetectedPlayer: Bool { true }
    var isCrossedOff: Bool { health.isCrossedOff }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: Self.cameraLift) }
    var figure: EnemyFigure? { EnemyFigure(model: assets.model(look), pose: pose.characterPose) }

    mutating func take(_ damage: EnemyDamage) {
        hit(damage.amountQ12, attack: damage.attack, push: CombatSpace.native(damage.impulse))
    }

    /// Only a hold on the ground stops its enemy, but the slot has to answer.
    mutating func stop() {}

    func captor(of harry: PlayerPin.Placement) -> PlayerPin.Captor {
        PlayerPin.Captor(point: [positionQ12.x, positionQ12.z], yaw: control.yaw)
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        let view = PuppetView(turn, accompanied: pack.hasPuppet(near: positionQ12, besides: turn.slot), harry: harry)
        // Where the flashlight is not allowed the original measures from the camera.
        let eye = turn.frame.light == .day ? field.listener.camera.position : turn.player.position
        let obstacle = turn.harry(harry)
        let surroundings = Surroundings(
            harry: obstacle.inner, collision: turn.collision, obstacles: turn.obstacles + [obstacle],
            targeted: turn.targeted,
            visible: simd_distance(SIMD2(eye.x, eye.z), SIMD2(position.x, position.z)) <= Self.visibleDistance)
        let trace = PursuitTrace(
            origin: position, collision: turn.collision, actors: turn.obstacles, player: obstacle)
        let aim = hull.shape.aim
        let result = field.act(in: turn.slot, on: turn.collision) { random, spill in
            advance(
                view, in: surroundings, probe: trace,
                hidden: { trace.sightBlocked(to: turn.player.position, eyeHeight: aim, light: view.light) },
                random: &random, spill: spill)
        }
        pack.place(turn.slot, puppetAt: health.amount > 0 && !control.fallen ? positionQ12 : nil)

        if result.caught {
            _ = field.random.damageQ12(PuppetGrab.attack.damage)
            harry.grab(from: turn.slot, .torso)
        }
        for sound in result.sounds {
            let (cue, volume) = assets.voice[sound.cry.rawValue]
            field.play(.cue(cue), at: CombatSpace.world(sound.point), volume: volume)
        }
        return result.strike
    }

    /// Its sounds start inside the update.
    mutating func speak(_ turn: EnemyTurn, field: inout CombatField) {}
}

private extension PuppetView {
    /// The others see a hold once Harry has answered it. An attack counts at once.
    init(_ turn: EnemyTurn, accompanied: Bool, harry: PlayerInjury) {
        self.init(
            point: CombatSpace.native(turn.player.position), yaw: GroanerMovement.units(turn.player.yaw),
            noise: turn.frame.noise, light: turn.frame.light, health: harry.health, protected: !turn.vulnerable,
            held: harry.pin?.holding == true, struck: harry.struck, accompanied: accompanied, step: turn.step)
    }
}
