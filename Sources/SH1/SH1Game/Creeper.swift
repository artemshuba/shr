import SH1Assets

/// MAP5_S00 COC. Each slot reads the incoming animation, resolves its
/// control and motion, then builds the pose and hull for the next update.
package struct Creeper: Sendable {
    typealias Vector = SIMD3<Int>
    let assets: CreeperAssets
    let difficulty: CombatDifficulty
    var state: CreeperControl
    var hull: CreeperHull
    package private(set) var pose: EnemyPose
    var positionQ12: Vector
    var heading: Int
    var fallSpeed = 0
    var healthQ12 = 200 * 4096
    var down = false, falling = false, recorded = false
    private var sliding = false
    private var extra = SIMD2<Int>.zero
    private var impulse = Vector.zero
    private(set) var damage = 0
    var sweep = MeleeSweep()

    var clock: CreeperPlayback { state.clock }
    var yaw: Int { state.yaw }
    package var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    var cylinder: ActorCylinder { ActorCylinder(position: position,yaw: yaw,shape: hull.shape) }
    var body: BodyVolume { BodyVolume(position: position,yaw: yaw,shape: hull.shape) }

    init(at p: Vector, yaw: Int, difficulty: CombatDifficulty, assets: CreeperAssets,
         step: Int = 3, random: inout CombatRandom) {
        self.assets = assets
        self.difficulty = difficulty
        positionQ12 = p
        heading = yaw
        let base: Int = switch difficulty {
        case .easy: 2867
        case .normal: 3686
        case .hard: 4915
        }
        let limit = (base + random.rand16(.spawn) % (difficulty == .hard ? 1638 : 819)) * 2
        let idle = CreeperPlayback(.idle, tracks: assets.tracks)
        state = CreeperControl(mode: .idle, clock: idle, yaw: yaw, limit: limit)
        state.target = [p.x,p.z]
        if step == 12 || step == 13 { state.home = state.target }
        state.paired = step == 3 || step == 13
        hull = CreeperHull(assets: assets)
        pose = EnemyPose(model: assets.model, sample: idle.sample, position: p, yaw: yaw)
    }

    mutating func hit(_ amount: Int, impulse: SIMD3<Float>) {
        damage += amount
        self.impulse &+= CombatSpace.native(impulse)
    }

    // sharedFunc_800D7EE8_1_s02. A heavy hit survives one update and
    // follows the same branch as a second contact during knockdown.
    mutating func receive(player: Vector, random: inout CombatRandom) -> CombatCue? {
        defer {
            if damage < 200 * 4096 || healthQ12 <= 0 {
                damage = 0
                impulse = .zero
            }
        }
        guard damage > 0 && healthQ12 > 0 else { return nil }
        state.chirpTimer = 0
        impulse.x += (state.speed * CombatAngles.sine(heading)) >> 15
        impulse.z += (state.speed * CombatAngles.sine(heading + 1024)) >> 15
        let push = EnemyBearing(impulse, yaw: yaw)
        state.speed = (push.distance << 12) / 3276
        fallSpeed = (impulse.y << 12) / 3276
        heading = push.heading + (random.rand16(.damage) & 255) - 128
        sliding = true
        switch clock.motion {
        case .knockedFront, .knockedBack:
            healthQ12 = 0
            let front = clock.motion == .knockedFront
            hull.previous = front ? 33 : 35
            state.clock.redirect(front ? .fatalFront : .fatalBack)
        case .proneFront, .proneBack:
            healthQ12 = 0
            state.mode = .damage
            state.clock.link(clock.motion == .proneFront ? .deathFront : .deathBack)
        default:
            healthQ12 = 20 * 4096
            state.mode = .stunned
            down = true
            let target = EnemyBearing(player &- positionQ12,yaw: yaw)
            state.clock.link(abs(target.turn) < 682 ? .knockedFront : .knockedBack)
        }
        return .bugHurt
    }

    mutating func stunned(delta: Int) {
        if clock.active && clock.motion == .knockedFront {
            let turn = GroanerMovement.signed(heading + 2048 - yaw)
            state.yaw += turn.signum() * ((delta * 341) >> 12)
            let step = (assets.tracks[.knockedFront].rate * delta) >> 12
            let distance = (50...59).contains(clock.frame) ? step / 9 : step * 409 / 16384
            extra = GroanerMovement.offset(distance,along: yaw + 2048)
        }
        switch clock.motion {
        case .deathFront, .deathBack, .deadFront, .deadBack: state.mode = .damage
        default: break
        }
    }

    mutating func retire(targeted: Bool, random: inout CombatRandom, spill: BloodLayout.Emit) {
        down = false
        if healthQ12 == 0 && !targeted { healthQ12 = -1 }
        guard state.speed == 0 && !falling && !recorded else { return }
        recorded = true
        _ = difficulty.removesEnemy(random: &random)
        let layout: BloodLayout = clock.active && clock.motion == .deadFront ? .creeperFront : .creeperBack
        spill(layout,positionQ12,yaw,&random)
    }

    mutating func travel(delta: Int, gravity: Int) -> Vector {
        fallSpeed += gravity >> 2
        if sliding { state.approach(0,acceleration: 16384,delta: delta) }
        else { heading = yaw }
        let move = GroanerMovement.offset((state.speed * delta) >> 12, along: heading) &+ extra
        extra = .zero
        return [move.x,(fallSpeed * delta) >> 12,move.y]
    }

    mutating func integrate(_ result: CombatMove) {
        positionQ12 &+= result.offset
        if positionQ12.y > result.height {
            positionQ12.y = result.height
            fallSpeed = 0
        }
        falling = fallSpeed != 0
        state.yaw = GroanerMovement.signed(yaw)
    }

    mutating func animate(delta: Int) {
        state.clock.advance(delta: delta, tracks: assets.tracks)
        pose = EnemyPose(model: assets.model, sample: clock.sample, position: positionQ12, yaw: yaw)
        hull.update(clock, assets: assets)
    }
}
