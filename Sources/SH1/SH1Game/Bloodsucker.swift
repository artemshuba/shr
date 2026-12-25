import SHCore
import SH1Assets
import simd

/// One of the three worms that stick out of a wall in the hospital's storeroom. Bloodsucker_Update.
///
/// It never leaves its place. Whoever touches the head is bitten and thrown back along the way that it faces.
/// Its code never looks at the damage it takes, so no weapon kills it. A blood pack is what calms it.
struct Bloodsucker: Sendable {
    typealias Vector = SIMD3<Int>

    /// Row 69 of g_Items_WeaponAttackInfos. The window covers every key.
    static let bite = MeleeSweep.Attack(
        69, 0...99, damage: 6, blood: 2, shock: 0, range: 0...409, size: [409, 409, 0])

    /// Half the height of the volume and both of its radii, Q12 0.05 m.
    private static let thickness = 204
    /// Where the bite starts from the head's joint, Q8.
    private static let mouth: Vector = [0, -22, 0]

    let assets: BloodsuckerAssets
    let positionQ12: Vector
    let yaw: Int
    /// The original gives the first worm the smallest unit there is, and the others none.
    let healthQ12: Int
    private(set) var control: BloodsuckerControl
    private(set) var pose: EnemyPose
    private(set) var voice = BloodsuckerVoice()

    var worm: Int { control.worm }
    var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    /// The native joint that the volume surrounds.
    var head: Vector { pose.joint(BloodsuckerAssets.head) }
    var top: Int { head.y - Self.thickness }
    var body: BodyVolume {
        let center = CombatSpace.world(head), half = GroanerMovement.metres(Self.thickness)
        return BodyVolume(
            center: center, bottom: center.y - half, top: center.y + half, radius: half, baseY: position.y)
    }
    var cylinder: ActorCylinder {
        let body = body
        return ActorCylinder(
            point: [body.center.x, body.center.z], bottom: body.bottom, top: body.top, radius: body.radius,
            inner: body, priority: .high)
    }

    init(_ worm: Int, spawn: BloodsuckerSpawn, at p: Vector, yaw: Int, assets: BloodsuckerAssets) {
        self.assets = assets
        positionQ12 = p
        self.yaw = yaw
        healthQ12 = worm == 0 ? 1 : 0
        control = BloodsuckerControl(worm: worm, spawn: spawn, tracks: assets.tracks)
        pose = EnemyPose(model: assets.model, sample: control.playback.sample, position: p, yaw: yaw)
    }

    /// The event with the blood pack.
    mutating func drink() {
        control.receiveBlood()
    }

    /// Control, playback and the pose that this update's bite starts from.
    mutating func advance(player: Vector, delta: Int) {
        let offset = player &- positionQ12
        let ahead = offset.x * CombatAngles.sine(yaw) + offset.z * CombatAngles.sine(yaw + 1024)
        control.act(distance: ahead >> 12)
        control.animate(delta: delta, tracks: assets.tracks)
        pose = EnemyPose(model: assets.model, sample: control.playback.sample, position: positionQ12, yaw: yaw)
    }

    /// The code requests a new attack on every update, so the sweep has no history. An animation link pauses it.
    func bite(_ harry: BodyVolume, collision: TownCollision) -> MeleeSweep.Impact? {
        guard control.playback.active else { return nil }

        var sweep = MeleeSweep()
        return sweep.strike(
            Self.bite, offset: 0, origin: pose.joint(BloodsuckerAssets.head, point: Self.mouth),
            angles: CombatAngles(yaw: yaw, pitch: 1024),
            eye: CombatSpace.world([positionQ12.x, top, positionQ12.z]), target: harry, collision: collision)
    }

    mutating func interruptVoice() { voice.interrupt() }

    /// The volume of the hum and what happens to the second sound, which the first worm makes while it sways or feeds.
    mutating func sing(delta: Int) -> (hum: Int, gurgle: BloodsuckerVoice.Request?) {
        let hum = voice.hum(toward: control.loudness, delta: delta)
        return (hum, voice.gurgle(control.isAt(.sway) || control.isAt(.feed), delta: delta))
    }
}
