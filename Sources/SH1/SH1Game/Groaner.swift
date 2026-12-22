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

/// Normal difficulty, MAP2_S00 before event 134. Rng_Rand16 actually
/// yields 15 bits, so the Q12 health bonus is less than eight hit points.
struct GroanerStats: Sendable {
    let healthQ12: Int
    let speedQ12: Int

    init(random: inout ShotSpread) {
        let base = 210 * 4096 + random.rand16() % (70 * 4096)
        healthQ12 = random.rand16() % 8 == 0 ? base * 2 : base
        speedQ12 = ((3840 + random.rand16() % 512) * 3276) >> 12
    }

    init(healthQ12: Int, speedQ12: Int) {
        self.healthQ12 = healthQ12
        self.speedQ12 = speedQ12
    }
}

/// MAP2_S00 Groaner controls. Sample random decisions at nominal PAL
/// cadence and integrate the resulting motion on the host simulation clock.
struct GroanerNavigation: Sendable {
    var target = SIMD2<Float>.zero
    var bearing: Float = 0
    var timer = 0
    var walkingTurn = false

    // Math_Vector2MagCalcSafeQ6 shifts both components before squaring.
    static func range(_ offset: SIMD2<Float>) -> Float {
        let x = Int((offset.x * 4096).rounded()) >> 6
        let z = Int((-offset.y * 4096).rounded()) >> 6
        return floor(sqrt(Float(x*x + z*z))) / 64
    }

    // +0x25820 holds three (minimum, bonus) Q12 pairs. Daylight uses
    // entry 2. func_8006FD90 squares the directional weight for count 1.
    static func detects(distance: Float, relative: Float, noise: Int, wall: Bool) -> Bool {
        let d = Int(distance * 4096)
        if ((2457 * noise) >> 12) > (d >> 8) { return true }
        let units = min(2048, Int((abs(relative.wrapped) * 2048 / .pi).rounded()))
        let weight = 4096 - 2 * units
        return !wall && d <= 3 * 4096 + 4 * ((weight * weight) >> 12)
    }

    mutating func plan(trace: PursuitTrace, point: SIMD2<Float>, yaw: Float, offset: SIMD2<Float>,
                       distance: Float, wall: Bool, circling: Bool, random: inout ShotSpread) {
        if !circling && distance * 4096 < Float(16384 + random.rand16() % 16384) && !wall {
            bearing = offset.yaw
            return
        }
        let probe = 3686 - random.rand16() % 921
        let hit = trace.blocked(yaw: yaw, distance: probe)
        if circling {
            guard timer == 0 || random.rand16() & 31 == 0 || (hit && timer >= 0) else { return }
        } else {
            guard timer == 0 || (timer > 0 && hit && (wall || distance * 4096 < Float(probe))) ||
                random.rand16() & 31 == 0 else { return }
        }
        let reach: Int
        if circling { reach = 6144 - random.rand16() % 1536 }
        else if hit { reach = probe + random.rand16() % (probe >> 2) }
        else { reach = 6144 + random.rand16() % 1536 }
        let angle = trace.heading(to: target - point, distance: reach, approach: !circling, random: &random)
            ?? trace.fallback(yaw: yaw, distance: (circling ? reach : probe) * 3 / 4, random: &random)
        bearing = Float(angle ?? 0) * .pi / 2048
        if hit { timer = -(1536 + random.rand16() % 1536) }
        else if circling { timer = 3072 + random.rand16() % 3072 }
        else { timer = 1536 + random.rand16() % 4608 }
    }

    mutating func patrol(trace: PursuitTrace, point: SIMD2<Float>, yaw: Float, random: inout ShotSpread) {
        guard !walkingTurn else { return }
        let angle: Int?
        if trace.blocked(yaw: yaw, distance: 3481) {
            angle = trace.fallback(yaw: yaw, distance: 3481, random: &random)
        } else {
            let away = point - target
            // The original compares signed PS1 X/Z before weighting the shorter axis.
            let d = away.x > -away.y ? abs(away.x) + abs(away.y)/2 : abs(away.x)/2 + abs(away.y)
            guard d * 4096 > Float(8192 + random.rand16() % 16384),
                  abs((yaw - away.yaw).wrapped) < Float(512 + random.rand16() % 64) * .pi / 2048 else { return }
            let jitter = SIMD2(Float(random.rand16() % 4096 - 2048), Float(2048 - random.rand16() % 4096)) / 4096
            angle = trace.heading(to: jitter - away, distance: 3481, approach: true, random: &random)
        }
        bearing = angle.map { Float($0) * .pi / 2048 } ?? -yaw
        walkingTurn = true
    }

    mutating func elapse(_ step: Int) {
        timer = timer < 0 ? min(timer + step, 0) : max(timer - step, 0)
    }
}

package struct Groaner: Sendable {
    enum Phase {
        case idle, patrol, chase, windup, leap, land, circle, recoil, fall, stunned, flinch, dying, down
    }
    enum Side { case front, right, left }

    package private(set) var position: SIMD3<Float>
    package private(set) var yaw: Float = 0
    private(set) var healthQ12: Int
    var hp: Int { (healthQ12 + 4095) >> 12 }
    private(set) var phase = Phase.idle
    private(set) var side = Side.front
    private var ticks = 0.0
    private var navigation = GroanerNavigation()
    private var runningAlert = false  // GroanerFlag_10, persists through the jump
    private(set) var hasDetectedPlayer = false
    private var impactYaw: Float = 0
    private var impactTurn: Float = 0
    private var reacting = false
    private var airborne = false
    private var speed: Float = 0
    private var vertical: Float = 0
    private(set) var playback = GroanerPlayback()
    private var launched = false
    private var jumpCue = false
    private var landingTurn: Float = 0
    package private(set) var flex: Float = 0
    private var bit = false
    private var voice = GroanerVoice()
    private var struck = false
    private let speedLimitQ12: Int
    private let maxSpeed: Float
    var point: SIMD2<Float> { [position.x, position.z] }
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

    init(_ point: SIMD2<Float>, collision: TownCollision, stats: GroanerStats, spawn: Spawn = .practice) {
        position = [point.x, collision.ground(point) ?? 0, point.y]
        healthQ12 = stats.healthQ12
        speedLimitQ12 = (stats.speedQ12 * 14745) >> 12
        maxSpeed = Float(speedLimitQ12) / 4096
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
        ticks = 0
        switch next {
        case .patrol:
            navigation.walkingTurn = false
            runningAlert = false
            playback.begin(.walk, relative: previous == .chase ? 100 : nil)
        case .chase:
            if previous == .idle || previous == .patrol {
                runningAlert = true
                playback.begin(.run, direct: previous == .idle)
            }
        case .circle:
            navigation.timer = 0
            if previous == .land { playback.begin(.run, direct: true) }
        case .windup:
            playback.begin(.windup)
            bit = false
            launched = false
            landingTurn = 0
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
        hasDetectedPlayer = true
        let horizontal = SIMD2(impulse.x,impulse.z)
        let magnitude = GroanerNavigation.range(horizontal)
        impactYaw = horizontal == .zero ? heading : horizontal.yaw
        impactTurn = prone ? 0 : max(1, magnitude) * .pi / 2
        reacting = true
        speed = magnitude * 4096 / 4915
        vertical += impulse.y * 4096 / 4915
        healthQ12 = max(0, healthQ12 - damageQ12)
        // sharedFunc_800E33DC_2_s00. A fallen Groaner retains the side
        // it landed on. A fatal hit must not restart its fall.
        if prone {
            if phase == .stunned && healthQ12 > 0 { enter(.flinch) }
            return
        }
        if healthQ12 > 100 * 4096 && runningAlert { return }
        let angle = (impactYaw - yaw + .pi).wrapped
        let previous = side
        side = abs(angle) < .pi / 4 ? .front : angle > 0 ? .right : .left
        if healthQ12 <= 100 * 4096 { enter(.fall) }
        else if phase != .recoil || previous != side || playback.motion == .idle { enter(.recoil) }
    }

    // sharedFunc_800E5AA4_2_s00. The movement heading follows the push
    // while the model turns toward the nearest front or side reaction.
    private mutating func resolveImpact(_ dt: Float) -> SIMD2<Float> {
        if !airborne {
            let running = phase == .chase || phase == .circle
            speed = max(0, speed - (running ? 29488.0 : 7372.0) / 4096 * dt)
        }
        if impactTurn > 0 {
            let angle = (impactYaw - yaw + .pi).wrapped
            let side: Float = abs(angle) < .pi / 4 ? -.pi : (angle > 0 ? -.pi/2 : .pi/2)
            let remaining = (impactYaw - yaw - side).wrapped
            let step = impactTurn * dt
            yaw = (yaw + remaining.clamped(-step...step)).wrapped
            impactTurn = abs(remaining) <= step ? 0 : max(0, impactTurn - 2 * .pi / 3 * dt)
        } else if speed < 921.0 / 4096 {
            reacting = false
        }
        return SIMD2.forward(impactYaw) * speed
    }

    private mutating func steer(_ bearing: Float, jumping: Bool, dt: Float) {
        let step = Float.pi * dt / 2
        let threshold = jumping ? Float.pi / 180 : Float.pi * dt / 4 + Float.pi / 2048
        for _ in 0..<(jumping || phase == .circle ? 2 : 3) {
            let delta = (bearing - yaw).wrapped
            if abs(delta) <= threshold { yaw = bearing; break }
            yaw = (yaw + (delta > 0 ? step : -step)).wrapped
        }
    }

    @discardableResult
    mutating func advance(_ time: CombatStep, towards player: SIMD3<Float>, awake: Bool, canAttack: Bool,
                          collision: TownCollision, random: inout ShotSpread, actors: [ActorCylinder] = [],
                          noise: Int = 0, targeted: Bool = false, cylinder: ActorCylinder? = nil) -> SIMD3<Float>? {
        guard time.delta > 0 else { return nil }
        let dt = time.seconds
        if (phase == .dying || phase == .down) && healthQ12 == 0 && !targeted {
            healthQ12 = -1
        }
        var previousYaw = yaw
        let target = SIMD2(player.x, player.z)
        if struck { navigation.target = target }
        let offset = target - point
        let distance = GroanerNavigation.range(offset)
        let decide = planning(time)
        ticks += time.frames
        let key = playback.key
        var contact: SIMD3<Float>?
        var velocity = SIMD2<Float>.zero
        switch control {
        case nil:
            if awake {
                navigation.target = target
                // The arena gives both dogs an initial destination. Only a
                // confirmed sighting or sound latches CharaFlag_Hit.
                navigation.bearing = offset.yaw
                yaw = offset.yaw
                previousYaw = yaw
                enter(.chase)
            }
        case .walk, .run, .circle:
            if reacting { break }
            let walking = phase == .patrol
            let circling = phase == .circle
            var detected = false
            var wall = false
            if decide {
                let trace = PursuitTrace(origin: position, collision: collision, actors: actors + [.harry(player)])
                wall = trace.wallToPlayer(offset)
                detected = GroanerNavigation.detects(distance: distance, relative: offset.yaw - yaw,
                                                      noise: noise, wall: wall)
                if detected {
                    hasDetectedPlayer = true
                    navigation.target = target
                }
                if walking {
                    navigation.patrol(trace: trace, point: point, yaw: yaw, random: &random)
                } else {
                    navigation.plan(trace: trace, point: point, yaw: yaw, offset: offset, distance: distance,
                                    wall: wall, circling: circling, random: &random)
                }
            }
            if walking {
                if navigation.walkingTurn {
                    let delta = (navigation.bearing - yaw).wrapped
                    let step = Float.pi * dt / 3
                    yaw = (yaw + delta.clamped(-step...step)).wrapped
                    if abs(delta) <= step { navigation.walkingTurn = false }
                }
                speed += (maxSpeed * (0.5 / 3.6) - speed).clamped(-6 * dt ... 6 * dt)
                velocity = SIMD2.forward(yaw) * speed
                if detected && !playback.linking { enter(.chase) }
                break
            }
            navigation.elapse(time.delta)
            steer(navigation.bearing, jumping: false, dt: dt)
            let delta = (navigation.bearing - yaw).wrapped
            let turn = delta / (2 * .pi) - 227.0 / 4096
            let penalty: Float = circling ? (navigation.timer < 0 ? turn : 0) : max(0, turn)
            let limit = maxSpeed * (1 - 1.5 * penalty)
            speed += (limit - speed).clamped(-9.5 * dt ... 9.5 * dt)
            velocity = SIMD2.forward(yaw) * speed
            guard decide else { break }
            if circling {
                let elapsed = Float(ticks) / 120
                let timeChance: Float = elapsed > 7.5 ? 0.5 : elapsed > 6 ? 0.25 + 0.375 * (elapsed - 6) : 0
                let rangeChance: Float = distance > 5.25 ? 0.5 : distance > 3.5 ? 0.25 + 1.75 * (distance - 3.5) / 4 : 0
                if Float(random.rand16() & 4095) < 4096 * (timeChance + rangeChance) { enter(.chase) }
            } else {
                let attackRoll = distance <= 3 &&
                    (distance < 1.5 || (random.rand16() & 4095) > Int(distance * 4096 / 3) >> 2)
                if attackRoll && !wall && canAttack && abs((offset.yaw - yaw).wrapped) < .pi / 6 &&
                    abs(position.y - player.y) < 0.8 {
                    enter(.windup)
                } else if distance < 1.2 && (!canAttack || random.rand16() & 15 == 0) {
                    enter(.circle)
                } else if !detected && (distance > 12 || (random.rand16() & 127 == 0 && distance > 6)) {
                    enter(.patrol)
                }
            }
        case .jump:
            if playback.motion == .windup || (214...222).contains(key) {
                steer(offset.yaw, jumping: true, dt: dt)
                landingTurn = 0
            } else {
                landingTurn = min(.pi / 4, landingTurn + dt * 67.8 * .pi / 180)
            }
            if playback.motion == .windup {
                speed = max(0, speed - 9.5 * dt)
            } else if playback.motion == .jump && !launched {
                launched = true
                jumpCue = true
                speed = min(4.5, (distance - 0.23 - 0.14) * 2)
                vertical = (player.y - position.y + 1.4) * 2.35
            }
            // Incoming cylinder and position, after applying steering.
            if let cylinder { contact = bite(player: player, cylinder: cylinder, collision: collision) }
            if (222...235).contains(key) { speed = max(0, speed - 0.3 * dt) }
            if (236...242).contains(key) { speed = max(0, speed - 1.2 * dt) }
            if playback.motion == .run {
                yaw = (yaw + .pi / 4).wrapped
                previousYaw += .pi / 4
                landingTurn = 0
                enter(.circle)
            }
            velocity = SIMD2.forward(yaw + landingTurn) * speed
        case .recoil:
            if playback.motion == .idle && !playback.linking && !reacting && decide && random.rand16() & 7 == 0 {
                enter(.patrol)
            }
        case .stunFront, .stunRight, .stunLeft:
            if !airborne {
                if (39...48).contains(key) { velocity = -SIMD2.forward(yaw) * 5.3333 }
                if (134..<157).contains(key) || (288..<311).contains(key) {
                    velocity = SIMD2.forward(yaw + (side == .right ? -.pi/2 : .pi/2)) * 1.6954
                }
                if phase == .stunned && hp == 0 { enter(.dying) }
            }
        case .death:
            if !reacting {
                speed = max(0, speed - 1.8 * dt)
                velocity = SIMD2.forward(yaw) * speed
            }
        }
        if reacting {
            if attacking {
                // Jump control writes its own heading before the movement pass.
                impactYaw = yaw
                velocity = .zero
            }
            velocity += resolveImpact(dt)
        }
        // Groaner_AnimUpdate saves the previous heading after applying
        // the flex, including the 45 degree landing correction.
        let lag = (previousYaw - yaw).wrapped
        let range: Float = phase == .patrol ? .pi * 0.1875 :
            (attacking || phase == .chase || phase == .circle ? .pi * 0.3125 : 0)
        let goal = lag == 0 ? 0 : lag > 0 ? range : -range
        let step = Float.pi * (phase == .patrol ? 0.5 : 0.75) * dt
        flex += (goal - flex).clamped(-step...step)
        let next = collision.move(point, velocity * dt)
        let floor = collision.ground(next) ?? 0
        let jumping = playback.motion == .jump && !playback.linking
        let scale: Float = jumping ? ((222...235).contains(key) ? 1.5 : 0.5) : 1
        vertical -= time.gravity * scale
        let y = max(floor, position.y + vertical * dt)
        airborne = y > floor
        if !airborne { vertical = 0 }
        position = [next.x, y, next.y]

        let stride = previousYaw == yaw ? speed : max(1, speed)
        let rate = Int((stride * 4096).rounded()) * 20 * 4096 / speedLimitQ12
        playback.advance(delta: time.delta, stride: rate)
        switch playback.motion {
        case .jump:
            if phase == .windup { enter(.leap) }
            if playback.key >= 226 && !playback.linking && phase == .leap { enter(.land) }
        case .stunnedFront, .stunnedRight, .stunnedLeft:
            if phase != .stunned { enter(.stunned) }
        case .downFront, .downRight, .downLeft:
            if phase != .down { enter(.down) }
        default: break
        }
        return contact
    }

    func planning(_ time: CombatStep) -> Bool {
        guard phase == .patrol || phase == .chase || phase == .circle || phase == .recoil else { return false }
        return ticks == 0 || time.control > 0
    }

    var collidable: Bool { phase != .dying && phase != .down }

    mutating func resolveContact(_ shape: ActorCylinder, with obstacle: ActorCylinder, collision: TownCollision) {
        let correction = shape.push(from: obstacle)
        guard correction != .zero else { return }
        let next = collision.move(point, correction)
        position.x = next.x
        position.z = next.y
    }

    mutating func audio(delta: Int, random: inout ShotSpread, emit: (CombatCue, Int, Int?) -> Void) {
        let motion: GroanerVoice.Motion = switch playback.motion {
        case .run where !playback.linking: .running
        case .windup, .jump: .jumping
        default: .other
        }
        let request: GroanerVoice.Request? = jumpCue ? .jump : (struck ? .hit : nil)
        voice.update(delta: delta, request: request, motion: motion, health: healthQ12, prone: prone,
                     key: playback.key, speed: Int((speed * 4096).rounded()), limit: speedLimitQ12,
                     random: &random, emit: emit)
        struck = false
        jumpCue = false
    }

    // Groaner_ControlJumpAttack and the Groaner ATTACK_FIGHT entry.
    mutating func bite(player: SIMD3<Float>, cylinder: ActorCylinder, collision: TownCollision) -> SIMD3<Float>? {
        guard phase == .leap, !bit, (222...223).contains(playback.key) else { return nil }
        let start = cylinder.point
        let axis = SIMD2.forward(yaw)
        let mouth = SIMD3(start.x, position.y + 0.8, start.y)
        let line = MeleeLine(hand: mouth, direction: [axis.x,0,axis.y])
        let target = BodyVolume(center: player + [0,1.1,0], bottom: player.y, top: player.y + 1.6, radius: 0.23)
        guard let contact = line.strike(target, previous: nil, attack: .bite),
              !collision.obstructed(from: mouth, to: target.center) else { return nil }
        bit = true
        return contact
    }
}
