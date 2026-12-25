import SHCore
import SH1Assets

/// A Larval Stalker. The order is that of LarvalStalker_Update: control, movement, playback, the hull that the
/// next update reads, and the fade.
///
/// It harms nobody and nothing harms it. LarvalStalker_Init sets CharaCollisionState_Ignore for good, so shots,
/// swings, aim and other bodies pass through it, and its own rays and steps only see the street.
struct LarvalStalker: Sendable {
    typealias Vector = SIMD3<Int>

    /// Everything around it that one update reads.
    struct Surroundings<Probe: PursuitProbe> {
        let probe: Probe
        /// Whether the street hides Harry from its eyes.
        let hidden: () -> Bool
        /// Collision_WallDetect without other characters.
        let move: (_ offset: Vector) -> CombatMove
    }

    private static let fullHealth = 300 * 4096
    /// The body is gone once ``rest`` passes this. The original drops the remainder of every step, so it takes
    /// 4.1 s at 25 Hz and 4.3 s at 120 Hz.
    private static let remains = 4096

    let assets: LarvalStalkerAssets
    private(set) var control: LarvalStalkerControl
    private(set) var positionQ12: Vector
    /// Stays full until the slot of a vanished body is released, then -1.
    private(set) var healthQ12 = Self.fullHealth
    /// timer_C6, the time since it started to fade. Q12 units of 4 s.
    private(set) var rest = 0
    private(set) var isCrossedOff = false
    private(set) var shape: EnemyShape
    /// The yaw that the offsets of ``shape`` were turned by.
    private(set) var shapeYaw: Int

    /// How much of the body is gone, from 0 to 1. WorldGfx_CharaDraw takes it off the tint.
    var fade: Float { Float(rest) / Float(Self.remains) }
    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    var pose: EnemyPose {
        EnemyPose(model: assets.model, sample: control.playback.sample, position: positionQ12, yaw: control.yaw)
    }

    /// The spawn step of the map does not matter. Every one starts on its feet and knows where Harry is.
    init(at p: Vector, yaw: Int, player: Vector, assets: LarvalStalkerAssets) {
        self.assets = assets
        control = LarvalStalkerControl(at: [p.x, p.z], yaw: yaw, player: [player.x, player.z], assets: assets)
        positionQ12 = p
        shape = LarvalStalkerHull.shape(control.playback, assets: assets)
        shapeYaw = yaw
    }

    /// Returns the point of a cry.
    mutating func advance(
        _ view: LarvalStalkerView, in scene: Surroundings<some PursuitProbe>, random: inout CombatRandom
    ) -> Vector? {
        guard healthQ12 >= 0 else { return nil }

        let step = view.step, start = positionQ12
        let cries = control.act(
            view, from: start, radius: GroanerMovement.q(shape.outerRadius), assets: assets, probe: scene.probe,
            hidden: scene.hidden, random: &random)
        if control.state == .vanished && step.control > 0 && random.rand16(.decision).isMultiple(of: 32) {
            healthQ12 = -1
        }

        let offset = control.travel(delta: step.delta, gravity: step.gravityQ12)
        positionQ12 = control.integrate(
            at: start, move: scene.move(offset), step: step, probe: scene.probe, random: &random)
        control.animate(delta: step.delta, assets: assets)
        shape = LarvalStalkerHull.shape(control.playback, assets: assets)
        shapeYaw = control.yaw
        dissolve(step, random: &random)
        return cries ? start : nil
    }

    private mutating func dissolve(_ step: CombatStep, random: inout CombatRandom) {
        guard control.spent else { return }

        rest += step.delta >> 2
        guard rest > Self.remains else { return }

        rest = Self.remains
        control.state = .vanished
        // One chance in four that it never comes back to the map.
        if step.control > 0 && random.rand16(.decision).isMultiple(of: 4) { isCrossedOff = true }
    }
}
