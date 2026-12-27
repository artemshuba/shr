import SHCore
import SH1Assets

extension Stalker: HoldingEnemy {
    /// CHARA_FILE_INFOS rows 7 and 9, -0.8 m in Q8.
    private static let cameraLift = 204 * 16

    var blood: BloodSource? { assets.map.species == .stalker ? .stalker : .mumbler }
    var facing: Int { state.yaw }
    var collidable: Bool { solid }
    var lowAimPriority: Bool { state.helpless }
    var yieldsCamera: Bool { false }
    var hasDetectedPlayer: Bool { detected }
    var isSilentOnRadio: Bool { assets.map.isSilentOnRadio }
    var isCrossedOff: Bool { health.isCrossedOff }
    var leaping: Bool { false }
    var cameraAnchor: CameraAnchor { CameraAnchor(lift: Self.cameraLift) }
    var figure: EnemyFigure? {
        health.gone ? nil : EnemyFigure(model: assets.model, pose: pose.characterPose, fade: health.fade)
    }

    mutating func take(_ damage: EnemyDamage) {
        hit(damage.amountQ12, push: CombatSpace.native(damage.impulse))
    }

    /// Only a hold on the ground stops its enemy, but the slot has to answer.
    mutating func stop() {
        state.speed = 0
    }

    func captor(of harry: PlayerPin.Placement) -> PlayerPin.Captor {
        PlayerPin.Captor(point: [positionQ12.x, positionQ12.z], yaw: state.yaw)
    }

    mutating func update(
        _ turn: EnemyTurn, pack: inout EnemyPack, harry: inout PlayerInjury, field: inout CombatField
    ) -> EnemyStrike? {
        let view = StalkerView(turn, lead: pack.foresight.lead, grabbed: pack.grabbed, harry: harry)
        let scene = Surroundings(
            harry: turn.harry(harry), collision: turn.collision, others: turn.obstacles,
            camera: field.listener.camera, targeted: turn.targeted)
        let result = field.act(in: turn.slot, on: turn.collision) { random, spill in
            advance(view, in: scene, random: &random, spill: spill)
        }
        pack.mark(turn.slot, grabbing: state.grabbing)

        switch result.grip {
        case .caught: harry.grab(from: turn.slot, .legs)
        case .drained(let amount): harry.drain(amount)
        case nil: break
        }
        return result.strike
    }

    mutating func speak(_ turn: EnemyTurn, field: inout CombatField) {
        let point = position, listener = field.listener
        cry(delta: turn.step.delta, random: &field.random) { sample, volume, pitch in
            field.sounds.append(listener.sound(sample, at: point, volume: volume, pitch: pitch))
        }
    }
}

private extension StalkerView {
    init(_ turn: EnemyTurn, lead: SIMD2<Int>, grabbed: Bool, harry: PlayerInjury) {
        self.init(
            point: CombatSpace.native(turn.player.position), yaw: GroanerMovement.units(turn.player.yaw), lead: lead,
            noise: turn.frame.noise, light: turn.frame.light, alive: !harry.dead, protected: !turn.vulnerable,
            held: harry.held || grabbed, grabbed: grabbed, struck: harry.struck, step: turn.step)
    }
}
