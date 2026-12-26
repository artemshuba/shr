import SH1Assets

/// An SLT slot. Damage, the incoming control, movement, animation,
/// collision and audio are applied in HangedScratcher_Update order.
package struct HangedScratcher: Sendable {
    typealias Vector = SIMD3<Int>
    let assets: ScratcherAssets
    let difficulty: CombatDifficulty
    let runLimit, walkLimit: Int
    var state: ScratcherControl
    var hull: ScratcherHull
    package private(set) var pose: EnemyPose
    var positionQ12: Vector
    var roll: Int
    var fallSpeed = 0, fallRate = 0, lastYaw = 0
    var targetHeading = 0
    private var frontRate: Int
    var airborne = false, drop = false, down = false, recorded = false
    private(set) var isCrossedOff = false
    /// Set with the hull at the end of an update. The next one moves with it.
    private var priority = CollisionPriority.low
    var healthQ12: Int
    private var damage = 0
    private var impulse = Vector.zero
    private var extra = SIMD2<Int>.zero
    var sweep = MeleeSweep()
    var voice = ScratcherVoice()
    private var hurt = false, struck = false
    private var landing: (id: Int, volume: Int)?
    /// Where the ceiling of its map ends. Nil on the street of the Combat Test.
    var ceiling: ScratcherCeiling?
    /// How it comes in while a scene shows it.
    var entrance = ScratcherEntrance()
    private(set) var entranceSounds = [ScratcherEntrance.Sound]()

    var control: ScratcherState { state.control }
    var yaw: Int { state.yaw }
    var clock: ScratcherPlayback { state.clock }
    package var position: SIMD3<Float> { CombatSpace.world(positionQ12) }
    var cylinder: ActorCylinder { hull.cylinder(at: position, yaw: yaw, priority: priority) }
    var body: BodyVolume { BodyVolume(position: position, yaw: yaw, shape: hull.shape) }
    var lowAimPriority: Bool { down && healthQ12 > 0 }

    init(
        overhead: Bool, at p: Vector, yaw: Int, difficulty: CombatDifficulty,
        assets: ScratcherAssets, random: inout CombatRandom
    ) {
        self.init(
            overhead ? .overheadIdle : .groundIdle, at: p, yaw: yaw, difficulty: difficulty, assets: assets,
            random: &random)
    }

    /// HangedScratcher_Init
    init(
        _ spawn: ScratcherSpawn, at p: Vector, yaw: Int, difficulty: CombatDifficulty,
        assets: ScratcherAssets, random: inout CombatRandom
    ) {
        self.assets = assets
        self.difficulty = difficulty
        frontRate = assets.tracks[.fallingFront].rate
        healthQ12 = 350 * (difficulty == .hard ? 5529 : 4096)
        positionQ12 = [p.x, spawn.isOverhead ? -14745 : 0, p.z]
        roll = spawn.isOverhead ? 2048 : 0
        let idle = ScratcherPlayback(spawn.motion, tracks: assets.tracks)
        state = ScratcherControl(control: spawn.control, clock: idle, yaw: yaw, timer: spawn.timer)
        hull = ScratcherHull(idle, assets: assets)
        pose = EnemyPose(model: assets.model, sample: idle.sample, position: positionQ12, yaw: yaw, roll: roll)
        let radii: (Int, Int)
        switch difficulty {
        case .easy: radii = (11059, 9830)
        case .normal: radii = (12288, 11468)
        case .hard: radii = (15564, 14745)
        }
        runLimit = random.rand16(.spawn) % (radii.0 >> 2) + ((radii.0 * 3) >> 2)
        walkLimit = random.rand16(.spawn) % (radii.1 >> 2) + ((radii.1 * 3) >> 2)
    }

    mutating func hit(_ amount: Int, impulse: SIMD3<Float>) {
        damage += amount
        self.impulse &+= CombatSpace.native(impulse)
    }

    // sharedFunc_800CFF74. The knockback vector determines speed.
    // sharedFunc_800D26D8 restores heading to yaw before movement.
    @discardableResult
    mutating func takeDamage(player: Vector, material: Int, random: inout CombatRandom) -> Bool {
        guard damage > 0 else { return false }
        defer {
            damage = 0
            impulse = .zero
        }
        guard healthQ12 > 0 else { return false }
        healthQ12 = max(0, healthQ12 - damage)
        let previous = state.speed
        impulse.x += (previous * CombatAngles.sine(yaw)) >> 14
        impulse.z += (previous * CombatAngles.sine(yaw + 1024)) >> 14
        state.speed = ScratcherControl.Target(impulse, yaw: yaw).distance >> 2
        if control == .overheadStrike || control == .groundStrike { state.locked = false }
        switch control {
        case .overheadWait, .overheadIdle, .overheadChase, .overheadStrike, .overheadRecoil:
            if healthQ12 == 0 && material == 7 {
                healthQ12 = 1
                if random.rand16(.decision) & 15 < 12 {
                    state.speed = previous
                    return false
                }
            }
            if abs(positionQ12.x - player.x) > 819 && abs(positionQ12.z - player.z) > 819 && material != 7
                && random.rand16(.decision) & 15 < 4
            {
                drop = true
            }
            state.control = .overheadRecoil
            state.clock.link(.overheadRecoil)
        case .groundPatrol, .groundIdle, .groundChase, .groundRecoil, .groundStrike:
            state.control = healthQ12 > 409600 ? .groundRecoil : .collapse
            state.clock.link(healthQ12 > 409600 ? .groundRecoil : .collapse)
        case .drop, .fallBack:
            if control == .fallBack && clock.active && clock.motion == .downBack { state.clock.link(.downHitBack) }
            fallSpeed += impulse.y / 4
        case .collapse:
            if clock.active && clock.motion == .downFront { state.clock.link(.downHitFront) }
        default: break
        }
        state.timer = 0
        return true
    }

    mutating func approach(_ target: Int, by step: Int) {
        state.speed += max(-step, min(step, target - state.speed))
    }

    // Controls 8–13 consume the previous collision/animation state. A
    // downed actor stays targetable through its last damage reaction.
    mutating func recover(
        delta: Int, gravity: Int, material: Int, targeted: Bool,
        random: inout CombatRandom
    ) {
        switch control {
        case .drop: dropToFloor(delta: delta, gravity: gravity)
        case .overheadRecoil: recoilOverhead(delta: delta, material: material, random: &random)
        case .groundRecoil:
            approach(0, by: delta * 4)
            if clock.motion == .groundIdle && state.speed == 0 && random.rand16(.decision) & 7 == 0 {
                state.control = .groundChase
                state.clock.link(.walk)
            }
        case .fallBack: fallBack(delta: delta, gravity: gravity)
        case .collapse: collapse(delta: delta)
        case .death:
            approach(0, by: delta * 4)
            if healthQ12 == 0 && !targeted {
                healthQ12 = -1
                down = false
            }
            if state.speed == 0 && !airborne { recorded = true }
        default: break
        }
    }

    private mutating func dropToFloor(delta: Int, gravity: Int) {
        let frame = clock.frame
        if airborne {
            fallSpeed += gravity >> 1
            fallRate = frame == 259 ? 0 : 15 << 12
        } else {
            fallRate = 12 << 12
        }
        if (245...256).contains(frame) { roll = max(0, roll - (45 * delta) / 68) }
        guard clock.motion == .groundIdle else { return }

        state.speed = 0
        if healthQ12 > 409600 {
            state.control = .groundIdle
            state.timer = 2048
        } else {
            state.control = .collapse
            state.clock.link(.fallingFront)
            hull.previous = 31
        }
    }

    private mutating func recoilOverhead(delta: Int, material: Int, random: inout CombatRandom) {
        approach(0, by: delta * 4)
        guard clock.motion == .overheadIdle, state.speed == 0 else { return }

        if healthQ12 <= 409600 && material != 7 {
            state.control = .fallBack
            state.clock.link(.fallingBack)
        } else if drop {
            state.control = .drop
            state.clock.link(.drop)
        } else if random.rand16(.decision) & 7 == 0 {
            state.control = .overheadChase
            state.clock.link(.run)
        }
    }

    private mutating func fallBack(delta: Int, gravity: Int) {
        let frame = clock.frame
        if airborne {
            fallSpeed += gravity >> 1
            fallRate = (176...184).contains(frame) ? 40960 : 0
        } else {
            approach(0, by: delta * 4)
            if clock.motion == .fallingBack {
                if (176...185).contains(frame) {
                    state.clock = ScratcherPlayback(.fallingBack, tracks: assets.tracks, key: 186)
                }
                fallRate = 32768
            }
        }

        if (191...193).contains(frame) {
            state.clock = ScratcherPlayback(.downBack, tracks: assets.tracks)
            roll = 0
        } else if clock.active && clock.motion == .downBack {
            prone(.deathBack)
        }
    }

    private mutating func collapse(delta: Int) {
        approach(0, by: delta * 4)
        if (192...199).contains(clock.frame) {
            let row = assets.tracks[clock.motion]
            // Control reads the rate the previous animation call wrote
            // into status 23, including its initial zero on the first fall.
            let rate = clock.active ? frontRate : row.link
            let travel = (((rate * delta) >> 12) * 2867) / 28672
            extra &+= GroanerMovement.offset(travel, along: yaw)
        }

        if clock.active && clock.motion == .downFront { prone(.deathFront) }
    }

    private mutating func prone(_ death: ScratcherMotion) {
        down = true
        if healthQ12 <= 0 {
            state.control = .death
            state.clock.link(death)
        }
    }

    mutating func travel(delta: Int, gravity: Int) -> Vector {
        state.yaw = GroanerMovement.signed(yaw)
        switch control {
        case .groundPatrol, .groundIdle, .groundChase, .groundRecoil, .collapse, .death: fallSpeed += gravity
        default: break
        }
        let displacement = (state.speed * delta) >> 12
        let offset = GroanerMovement.offset(displacement, along: yaw) &+ extra
        extra = .zero
        return [offset.x, (fallSpeed * delta) >> 12, offset.y]
    }

    // Chara_MovementUpdate1 clamps only on a strict overshoot.
    mutating func integrate(_ result: CombatMove) -> (id: Int, volume: Int)? {
        positionQ12 &+= result.offset
        if positionQ12.y > result.height {
            positionQ12.y = result.height
            fallSpeed = 0
        }
        let wasAirborne = airborne
        airborne = positionQ12.y != result.height
        guard wasAirborne, !airborne, clock.active,
            clock.motion == .drop || clock.motion == .fallingBack
        else { return nil }
        return (result.material == 11 ? 1582 : 1581, clock.motion == .drop ? 64 : 128)
    }

    mutating func animate(delta: Int) {
        let driver = ScratcherDriver(
            control: control, difficulty: difficulty, speed: state.speed,
            turned: yaw != lastYaw, fallRate: fallRate, triggered: entrance.isReleased)
        if clock.active && clock.motion == .fallingFront {
            frontRate = clock.rate(driver, tracks: assets.tracks)
        }
        state.clock.advance(delta: delta, driver: driver, tracks: assets.tracks)
        lastYaw = yaw
        pose = EnemyPose(model: assets.model, sample: clock.sample, position: positionQ12, yaw: yaw, roll: roll)
        hull.update(clock, assets: assets)
        priority = drop && airborne && !down && healthQ12 > 0 ? .high : .low
    }
}

extension HangedScratcher {
    struct Contact {
        let kind: ScratcherStrike.Kind
        let point: SIMD3<Float>
    }

    mutating func advance(
        _ time: CombatStep, player: Vector, box: SIMD2<Int>, canAttack: Bool, targeted: Bool,
        collision: TownCollision, others: [ActorCylinder], senses: ScratcherSenses = ScratcherSenses(),
        random: inout CombatRandom, spill: BloodLayout.Emit = BloodLayout.ignore
    ) -> Contact? {
        let surface = collision.streetSurface([positionQ12.x, positionQ12.z])
        let target = ActorCylinder.harry(CombatSpace.world(player), box: box)
        let wasRecorded = recorded
        let delta = time.delta
        hurt = takeDamage(player: player, material: surface.material, random: &random)
        struck = false
        entranceSounds = []
        var contact: Contact?
        switch control {
        case .overheadStrike, .groundStrike:
            if let strike = state.strike(from: positionQ12, at: player, delta: delta, random: &random),
                let volume = target.inner
            {
                struck = true
                let eye = position + [0, hull.shape.top, 0]
                if let hit = strike.contact(&sweep, eye: eye, player: volume, collision: collision),
                    let point = hit.contacts.first?.point
                {
                    contact = Contact(kind: strike.kind, point: point)
                }
            }
        case .drop, .overheadRecoil, .groundRecoil, .fallBack, .collapse, .death:
            recover(
                delta: delta, gravity: time.gravityQ12, material: surface.material,
                targeted: targeted, random: &random)
        case .triggeredEntry:
            entranceSounds = entrance.advance(key: clock.frame, at: positionQ12) {
                collision.streetSurface($0).material
            }
        default:
            let mover = cylinder
            let trace = PursuitTrace(
                origin: position, collision: collision, actors: others.filter(mover.meets),
                player: mover.meets(target) ? target : nil)
            let offset = CombatSpace.world(player &- positionQ12)
            let blocked = control == .groundChase && trace.wallToPlayer([offset.x, offset.z])
            navigate(
                player: player, trace: trace, blocked: blocked, canAttack: canAttack,
                exit: ceiling?.ends(at: positionQ12, material: surface.material) ?? false, senses: senses,
                delta: delta, random: &random)
        }
        if recorded && !wasRecorded {
            spill(.scratcher, positionQ12, yaw, &random)
            isCrossedOff = difficulty.removesEnemy(random: &random)
        }
        let actors = healthQ12 < 0 ? [] : others + [target]
        let offset = travel(delta: delta, gravity: time.gravityQ12)
        let result = collision.combatMove(cylinder, at: position, offset: offset, actors: actors)
        landing = integrate(result)
        animate(delta: delta)
        return contact
    }

    mutating func audio(
        delta: Int, player: Vector, random: inout CombatRandom,
        play: (CombatCue, Int, Int?) -> Void
    ) {
        if let landing { play(landing.id == 1582 ? .clawSplash : .clawLanding, landing.volume, nil) }
        let target = ScratcherControl.Target(player &- positionQ12, yaw: yaw)
        voice.update(
            delta: delta, control: control, clock: clock, speed: state.speed, distance: target.distance,
            airborne: airborne, struck: struck, hurt: hurt, random: &random, play: play)
    }
}
