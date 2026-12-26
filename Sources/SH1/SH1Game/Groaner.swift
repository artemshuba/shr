import Foundation
import SHCore
import SH1Assets
import simd

/// Original animation keys sampled on the world's 120 Hz clock.
struct CombatClip {
    let keys: ClosedRange<Int>
    let rate: Float

    init(_ keys: ClosedRange<Int>, _ rate: Float) {
        self.keys = keys
        self.rate = rate
    }

    var duration: Double { tick(atOffset: keys.count) }

    func tick(atOffset offset: Int) -> Double { Double(offset) * 120 / Double(rate) }

    func pose(_ ticks: Double, loop: Bool = false) -> PoseSample {
        let t = Float(ticks) * rate / 120
        let index = loop ? Int(t) % keys.count : min(keys.count - 1, Int(t))
        let frame = keys.lowerBound + index
        let next = frame < keys.upperBound ? frame + 1 : (loop ? keys.lowerBound : frame)
        return PoseSample(frame: frame, next: next, fraction: t - floor(t))
    }
}

/// Groaner_Init. Rng_Rand16 actually
/// yields 15 bits, so the Q12 health bonus is less than eight hit points.
struct GroanerStats: Sendable {
    let healthQ12: Int
    let speedQ12: Int

    init(random: inout CombatRandom, rules: CombatRules = CombatRules(), map: GroanerMap = .map2S00) {
        let base = 210 * 4096 + random.rand16(.spawn) % (70 * 4096)
        switch rules.difficulty {
        case .easy: healthQ12 = base
        case .normal: healthQ12 = random.rand16(.spawn) % 8 == 0 ? base * 2 : base
        case .hard: healthQ12 = random.rand16(.spawn) % 4 == 0 ? base * 2 : base
        }
        let speed = 3840 + random.rand16(.spawn) % 512
        if rules.difficulty == .hard {
            speedQ12 = speed + (speed >> 3)
        } else {
            let adjusted = rules.difficulty == .easy ? speed - (speed >> 4) : speed
            speedQ12 = map.early ? (adjusted * (rules.laterTown ? 3686 : 3276)) >> 12 : adjusted
        }
    }

    init(healthQ12: Int, speedQ12: Int) {
        self.healthQ12 = healthQ12
        self.speedQ12 = speedQ12
    }
}

package struct Groaner: Sendable {
    enum Phase {
        case idle, patrol, chase, windup, leap, land, circle, recoil, fall, stunned, flinch, dying, down
    }
    enum Side { case front, right, left }

    package private(set) var position: SIMD3<Float>
    private(set) var movement = GroanerMovement()
    package var yaw: Float { Float(GroanerMovement.signed(movement.yaw)) * .pi / 2048 }
    private(set) var healthQ12: Int
    private(set) var phase = Phase.idle
    private(set) var side = Side.front
    private var firstUpdate = true
    private(set) var isCrossedOff = false
    private(set) var navigation = GroanerNavigation()
    private(set) var hasDetectedPlayer = false
    private(set) var playback = GroanerPlayback()
    private var jumpCue = false
    private var flexAngle = 0
    package var flex: Float { Float(flexAngle) * .pi / 2048 }
    private(set) var biteSweep = MeleeSweep()
    private var voice = GroanerVoice()
    private var struck = false
    private var spilled = false
    private let speedLimitQ12: Int
    private let baseSpeedQ12: Int
    let form: GroanerForm
    var attacking: Bool { phase == .windup || phase == .leap || phase == .land }
    // groaner.c sets CharaFlag_Unk2 on knockdown and clears it on
    // grounded death, before ControlDeath retires the target slot.
    var lowAimPriority: Bool { phase == .fall || phase == .stunned || phase == .flinch }
    var prone: Bool { phase == .fall || phase == .stunned || phase == .flinch || phase == .dying || phase == .down }

    package var sample: PoseSample { playback.sample }

    // MAP2_S00 +0x257f8. The practice wait is outside the dispatch
    // table. Slot zero is null and is never called.
    enum Control: Int, CaseIterable {
        case walk = 1, run, jump, circle, recoil, stunFront, stunRight, stunLeft, death
    }

    var control: Control? {
        switch phase {
        case .idle: nil
        case .patrol: .walk
        case .chase: .run
        case .windup, .leap, .land: .jump
        case .circle: .circle
        case .recoil: .recoil
        case .fall, .stunned, .flinch: side == .front ? .stunFront : side == .right ? .stunRight : .stunLeft
        case .dying, .down: .death
        }
    }

    private func directed(_ front: GroanerMotion, _ right: GroanerMotion, _ left: GroanerMotion) -> GroanerMotion {
        side == .front ? front : side == .right ? right : left
    }

    enum Spawn { case practice, patrol }

    init(
        _ point: SIMD2<Float>, yaw: Int = 0, collision: TownCollision, stats: GroanerStats,
        spawn: Spawn = .practice, form: GroanerForm = .upright
    ) {
        self.form = form
        movement.yaw = yaw
        position = [point.x, collision.ground(point) ?? 0, point.y]
        healthQ12 = stats.healthQ12
        speedLimitQ12 = (stats.speedQ12 * 14745) >> 12
        baseSpeedQ12 = stats.speedQ12
        if spawn == .patrol {
            // Groaner_Init, stateStep 3. Start directly on the walk loop.
            phase = .patrol
            navigation.target = point
            playback.begin(.walk, direct: true)
        }
    }

    private mutating func enter(_ next: Phase) {
        let previous = phase
        phase = next
        firstUpdate = true
        navigation.changedControl()
        switch next {
        case .patrol:
            navigation.running = false
            playback.begin(.walk, relative: previous == .chase ? 100 : nil)
        case .chase:
            if previous == .idle || previous == .patrol {
                navigation.running = true
                playback.begin(.run, direct: previous == .idle)
            }
        case .circle:
            if previous == .land { playback.begin(.run, direct: true) }
        case .windup:
            playback.begin(.windup)
            biteSweep = MeleeSweep()
            movement.prepareJump()
        case .recoil:
            playback.begin(directed(.recoilFront, .recoilRight, .recoilLeft))
        case .fall:
            voice.firstFall = true
            playback.begin(directed(.fallFront, .fallRight, .fallLeft))
        case .flinch:
            let relative = playback.linking ? 0 : playback.key - playback.motion.track.keys.lowerBound
            playback.begin(directed(.flinchFront, .flinchRight, .flinchLeft), relative: relative)
        case .dying:
            playback.begin(directed(.dieFront, .dieRight, .dieLeft), relative: 0)
        case .idle, .leap, .land, .stunned, .down: break
        }
    }

    mutating func hit(damageQ12: Int, heading: Float, impulse: SIMD3<Float> = .zero) {
        guard healthQ12 > 0 else { return }
        struck = true
        let reaction = movement.hit(from: heading, impulse: impulse, prone: prone)
        healthQ12 = max(0, healthQ12 - damageQ12)
        // sharedFunc_800E33DC_2_s00. A fallen Groaner retains the side
        // it landed on. A fatal hit must not restart its fall.
        if prone {
            if phase == .stunned && healthQ12 > 0 { enter(.flinch) }
            return
        }
        if healthQ12 > 100 * 4096 && navigation.running { return }
        let previous = side
        side = reaction
        if healthQ12 <= 100 * 4096 {
            enter(.fall)
        } else if phase != .recoil || previous != side || playback.motion == .idle {
            enter(.recoil)
        }
    }

    /// Sample the incoming pose for perception and bites, resolve movement,
    /// then advance the animation. Direction changes affect the stride rate.
    @discardableResult
    mutating func advance(
        _ time: CombatStep, towards player: SIMD3<Float>, awake: Bool, canAttack: Bool,
        collision: TownCollision, random: inout CombatRandom, actors: [ActorCylinder] = [],
        noise: Int = 0, targeted: Bool = false, cylinder: ActorCylinder? = nil,
        playerCylinder: ActorCylinder? = nil, difficulty: CombatDifficulty = .normal,
        light: EnemyLight = .day, spill: BloodLayout.Emit = BloodLayout.ignore
    ) -> MeleeSweep.Impact? {
        guard time.delta > 0 else { return nil }
        updateLife(targeted: targeted, collision: collision, difficulty: difficulty, random: &random)
        var previousYaw = movement.yaw
        let target = SIMD2(player.x, player.z)
        if struck { navigation.target = target }
        let offset = target - point
        let distance = GroanerMovement.q(GroanerNavigation.range(offset))
        let bearing = CombatAngles.angle(GroanerMovement.q(offset.x), GroanerMovement.q(-offset.y))
        let decide = planning(time)
        firstUpdate = false
        let trace = PursuitTrace(
            origin: position, collision: collision, actors: actors, player: playerCylinder ?? .harry(player))
        sense(
            player, distance: distance, bearing: bearing, noise: noise, cylinder: cylinder, trace: trace, light: light)
        let key = playback.key
        var contact: MeleeSweep.Impact?
        var extra = SIMD2<Int>.zero
        switch control {
        case nil:
            if awake {
                navigation.target = target
                // The arena gives both dogs an initial destination. Only a
                // confirmed sighting or sound latches CharaFlag_Hit.
                navigation.bearing = bearing
                movement.yaw = bearing
                previousYaw = movement.yaw
                enter(.chase)
            }
        case .walk:
            navigation.walk(
                &movement, trace: trace, speed: baseSpeedQ12, delta: time.delta, decide: decide, random: &random)
            if decide && !playback.linking && navigation.tracksPlayer && navigation.detecting { enter(.chase) }
        case .run, .circle:
            pursue(
                player, trace: trace, distance: distance, bearing: bearing, canAttack: canAttack,
                delta: time.delta, decide: decide, random: &random)
        case .jump:
            let motion = playback.motion
            let launching = motion == .jump && !movement.launched
            movement.jump(
                time, motion: motion, key: key, bearing: bearing, distance: distance,
                height: GroanerMovement.q(position.y) - GroanerMovement.q(player.y), innerRadius: 942)
            if launching { jumpCue = true }
            if let cylinder {
                contact = bite(player: player, cylinder: cylinder, collision: collision, volume: playerCylinder?.inner)
            }
            if motion == .run {
                previousYaw += 512
                enter(.circle)
            }
        case .recoil:
            if playback.motion == .idle && !playback.linking && !movement.reacting && decide
                && random.rand16(.decision) & 7 == 0
            {
                enter(.patrol)
            }
        case .stunFront, .stunRight, .stunLeft:
            extra = movement.stun(key: key, side: side, delta: time.delta, alert: true)
            if !movement.airborne && phase == .stunned && hp == 0 { enter(.dying) }
        case .death:
            advanceDeath(delta: time.delta, random: &random, spill: spill)
        }
        move(
            time, extra: extra, previousYaw: previousYaw, collision: collision, actors: actors,
            cylinder: cylinder, playerCylinder: playerCylinder)
        animate(delta: time.delta, previousYaw: previousYaw)
        return contact
    }

    private mutating func updateLife(
        targeted: Bool, collision: TownCollision, difficulty: CombatDifficulty, random: inout CombatRandom
    ) {
        if (phase == .dying || phase == .down) && healthQ12 == 0 && !targeted {
            healthQ12 = -1
        }
        if healthQ12 > 0 {
            let at = SIMD2(GroanerMovement.q(position.x), GroanerMovement.q(-position.z))
            if collision.streetSurface(at).material == 12,
                16384 + random.rand16(.floor) % 12288 < GroanerMovement.q(-position.y)
            {
                hit(damageQ12: 1000 * 4096, heading: 0)
            }
        }
        // The player can hit multiple slots in one update. Spend the save
        // draw in NPC order, after the floor check and before navigation.
        if firstUpdate && phase == .fall && difficulty.removesEnemy(random: &random) {
            isCrossedOff = true
        }
    }

    private mutating func sense(
        _ player: SIMD3<Float>, distance: Int, bearing: Int, noise: Int,
        cylinder: ActorCylinder?, trace: PursuitTrace, light: EnemyLight
    ) {
        guard control != nil else { return }
        let eye = (cylinder?.inner?.center.y ?? (position.y + 0.5)) - position.y
        navigation.sense(
            player: player, distance: distance, angle: bearing - movement.yaw,
            noise: noise, eye: eye, trace: trace, map: form.map, light: light)
        if navigation.detecting { hasDetectedPlayer = true }
    }

    private mutating func pursue(
        _ player: SIMD3<Float>, trace: PursuitTrace, distance: Int, bearing: Int,
        canAttack: Bool, delta: Int, decide: Bool, random: inout CombatRandom
    ) {
        guard !movement.reacting else { return }
        let wall = decide && phase == .chase && trace.wallToPlayer(SIMD2(player.x, player.z) - point)
        navigation.run(
            &movement, trace: trace, circle: phase == .circle, toPlayer: bearing, distance: distance,
            wall: wall, speedLimit: speedLimitQ12, delta: delta, decide: decide, random: &random)
        if decide,
            let next = navigation.next(
                distance: distance, angle: GroanerMovement.signed(bearing - movement.yaw),
                height: GroanerMovement.q(player.y - position.y), wall: wall,
                canAttack: canAttack, random: &random)
        {
            enter(next)
        }
    }

    private mutating func advanceDeath(delta: Int, random: inout CombatRandom, spill: BloodLayout.Emit) {
        if !movement.reacting { movement.approach(0, acceleration: 7372, delta: delta) }
        // Groaner_ControlDeath reads the incoming animation, after
        // braking and independently of lock-on or target removal.
        if !spilled && !movement.airborne && movement.speed == 0 {
            let layout: BloodLayout? =
                switch playback.motion {
                case .downFront: .groanerFront
                case .downRight: .groanerRight
                case .downLeft: .groanerLeft
                default: nil
                }
            if let layout {
                spill(layout, ParticlePoint(particle: position), movement.yaw, &random)
                spilled = true
            }
        }
    }

    private mutating func move(
        _ time: CombatStep, extra: SIMD2<Int>, previousYaw: Int, collision: TownCollision,
        actors: [ActorCylinder], cylinder: ActorCylinder?, playerCylinder: ActorCylinder?
    ) {
        let offsetQ12 = movement.displacement(time, playback: playback, extra: extra)
        // Groaner_AnimUpdate saves the previous heading after applying
        // the flex, including the 45 degree landing correction.
        let lag = GroanerMovement.signed(previousYaw - movement.yaw)
        let walk = playback.motion == .walk
        let flexing = playback.motion == .run || playback.motion == .windup || playback.motion == .jump
        let goal = lag.signum() * (walk ? 384 : flexing ? 640 : 0)
        let step = (time.delta * (walk ? 1024 : 1536)) >> 12
        flexAngle += min(step, max(-step, goal - flexAngle))
        let next: SIMD2<Float>
        let floor: Int
        if let cylinder, let playerCylinder {
            let obstacles = collidable ? actors + [playerCylinder] : []
            let move = collision.combatMove(
                cylinder, at: position, offset: offsetQ12, actors: obstacles, staysOnFloor: true)
            next = point + SIMD2(Float(move.offset.x), -Float(move.offset.z)) / 4096
            floor = move.height
        } else {
            // Isolated control/animation replays omit actor contacts.
            let deltaXZ = SIMD2(Float(offsetQ12.x), -Float(offsetQ12.z)) / 4096
            next = collision.move(point, deltaXZ)
            floor = GroanerMovement.q(-(collision.ground(next) ?? 0))
        }
        let y = movement.settle(y: GroanerMovement.q(-position.y) + offsetQ12.y, floor: floor)
        position = [next.x, -GroanerMovement.metres(y), next.y]
    }

    private mutating func animate(delta: Int, previousYaw: Int) {
        let stride = previousYaw == movement.yaw ? movement.speed : max(4096, movement.speed)
        let rate = stride * 20 * 4096 / speedLimitQ12
        playback.advance(delta: delta, stride: rate)
        movement.yaw = GroanerMovement.signed(movement.yaw)
        switch playback.motion {
        case .jump:
            if phase == .windup { enter(.leap) }
            if playback.key >= GroanerPlayback.landingKey && !playback.linking && phase == .leap { enter(.land) }
        case .stunnedFront, .stunnedRight, .stunnedLeft:
            if phase != .stunned { enter(.stunned) }
        case .downFront, .downRight, .downLeft:
            if phase != .down { enter(.down) }
        default: break
        }
    }

    func planning(_ time: CombatStep) -> Bool {
        guard phase == .patrol || phase == .chase || phase == .circle || phase == .recoil else { return false }
        return firstUpdate || time.control > 0
    }

    mutating func audio(delta: Int, random: inout CombatRandom, emit: (CombatCue, Int, Int?) -> Void) {
        let motion: GroanerVoice.Motion =
            switch playback.motion {
            case .run where !playback.linking: .running
            case .windup, .jump: .jumping
            default: .other
            }
        let request: GroanerVoice.Request? = jumpCue ? .jump : (struck ? .hit : nil)
        voice.update(
            delta: delta, request: request, motion: motion, health: healthQ12, prone: prone,
            key: playback.key, speed: movement.speed, limit: speedLimitQ12,
            random: &random, emit: emit)
        struck = false
        jumpCue = false
    }

    func mouth(at cylinder: ActorCylinder) -> SIMD3<Float> {
        [cylinder.point.x, position.y + 3276.0 / 4096, cylinder.point.y]
    }

    private mutating func bite(
        player: SIMD3<Float>, cylinder: ActorCylinder, collision: TownCollision,
        volume: BodyVolume?
    ) -> MeleeSweep.Impact? {
        guard phase == .leap else { return nil }
        let origin = mouth(at: cylinder)
        let eye = SIMD3(position.x, cylinder.top, position.z)
        return biteSweep.bite(
            key: playback.key, mouth: origin, yaw: movement.yaw, eye: eye,
            player: player, collision: collision, volume: volume)
    }
}
