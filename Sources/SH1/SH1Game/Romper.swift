import SH1Assets

/// MAP2_S02 JACK. Each slot resolves its control and motion, picks the
/// hull for the incoming animation and then builds the next pose. Hits and
/// defeat are still missing (RO-09).
package struct Romper: Sendable {
    typealias Vector = SIMD3<Int>

    struct Result {
        /// Where the jump caught Harry on this update.
        var contact: SIMD3<Float>?
        var drain: RomperDrain?
    }

    let assets: RomperAssets
    let difficulty: CombatDifficulty
    var state: RomperControl
    package private(set) var pose: EnemyPose
    private(set) var hull: RomperHull
    private(set) var positionQ12: Vector
    let healthQ12: Int
    private var sweep = MeleeSweep()

    package var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    var cylinder: ActorCylinder { ActorCylinder(position: position,yaw: state.yaw,shape: hull.shape) }
    var body: BodyVolume { BodyVolume(position: position,yaw: state.yaw,shape: hull.shape) }

    init(at p: Vector, yaw: Int, difficulty: CombatDifficulty, assets: RomperAssets, random: inout CombatRandom) {
        self.assets = assets
        self.difficulty = difficulty
        healthQ12 = Self.health(difficulty,random: &random)
        positionQ12 = p
        state = RomperControl(at: [p.x,p.z],yaw: yaw,assets: assets)
        hull = RomperHull(state.clock,assets: assets)
        pose = EnemyPose(model: assets.model,sample: state.clock.sample,position: p,yaw: yaw)
    }

    /// Romper_Init. 450 HP, up to 8 less on Easy or more on Normal. The
    /// 15-bit draw never reaches the intended 112.5. Hard gives 675 to 900.
    static func health(_ difficulty: CombatDifficulty, random: inout CombatRandom) -> Int {
        let base = 450*4096, roll = random.rand16(.spawn)
        return switch difficulty {
        case .easy: base - roll
        case .normal: base + roll
        case .hard: ((6144 + roll % 2048) * base) >> 12
        }
    }

    /// `held` is Harry's side of the grab, `harry` his current cylinder.
    mutating func advance(_ view: RomperView, harry: ActorCylinder, held: Bool, collision: TownCollision,
                          others: [ActorCylinder], random: inout CombatRandom) -> Result {
        var result = Result()
        switch state.control {
        case 1...4:
            let trace = PursuitTrace(origin: position,collision: collision,actors: others,player: harry)
            let target = CombatSpace.world(view.player.point), eye = hull.shape.aim
            state.pursue(view,from: positionQ12,probe: trace,assets: assets,random: &random) {
                trace.sightBlocked(to: target,eyeHeight: eye)
            }
            if state.control == 5 { sweep = MeleeSweep() }
        case 5:
            result.contact = leap(view,harry: harry,collision: collision,others: others)
        case 10:
            result.drain = state.pin(at: positionQ12,holding: held,delta: view.step.delta,random: &random)
        case 11 where view.step.control > 0:
            state.release(random: &random)
        default: break
        }

        move(view,harry: harry,collision: collision,others: others)
        return result
    }

    private mutating func leap(_ view: RomperView, harry: ActorCylinder, collision: TownCollision,
                               others: [ActorCylinder]) -> SIMD3<Float>? {
        guard let grab = state.leap(from: positionQ12,to: view.player,delta: view.step.delta),
              let point = grab.contact(&sweep,from: positionQ12,eye: body.center,player: harry.inner,
                                       collision: collision) else { return nil }

        // Harry stops where the street lets him.
        let start = view.player.point, obstacles = [cylinder] + others
        state.catchPlayer(from: positionQ12,player: view.player) { spot in
            let shift = SIMD3(spot.x-start.x,0,spot.y-start.z)
            let move = collision.combatMove(harry,at: CombatSpace.world(start),offset: shift,actors: obstacles,
                                            playerYaw: view.player.yaw)
            return [start.x+move.offset.x,start.z+move.offset.z]
        }
        return point
    }

    private mutating func move(_ view: RomperView, harry: ActorCylinder, collision: TownCollision,
                               others: [ActorCylinder]) {
        let delta = view.step.delta
        let offset = state.travel(delta: delta,gravity: view.step.gravityQ12)
        // Nothing collides with JACK while he holds Harry.
        let actors = state.control == 10 ? [] : [harry] + others
        let step = collision.combatMove(cylinder,at: position,offset: offset,actors: actors)
        positionQ12 = state.integrate(at: positionQ12,move: step,playerHeight: view.player.point.y,delta: delta)
        hull = RomperHull(state.clock,assets: assets)
        state.animate(delta: delta,assets: assets)
        pose = EnemyPose(model: assets.model,sample: state.clock.sample,position: positionQ12,yaw: state.yaw)
    }
}
