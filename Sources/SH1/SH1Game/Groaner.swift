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

    var duration: Int { tick(atOffset: keys.count) }

    func tick(atOffset offset: Int) -> Int { Int(ceil(Float(offset) * 120 / rate)) }

    func pose(_ ticks: Int, loop: Bool = false) -> PoseSample {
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

package struct Groaner: Sendable {
    enum Phase {
        case idle, chase, windup, leap, land, circle, recoil, fall, stunned, flinch, dying, down
    }
    enum Side { case front, right, left }

    package private(set) var position: SIMD3<Float>
    package private(set) var yaw: Float = 0
    private(set) var healthQ12: Int
    var hp: Int { (healthQ12 + 4095) >> 12 }
    private(set) var phase = Phase.idle
    private(set) var side = Side.front
    private var ticks = 0
    private var speed: Float = 0
    private var vertical: Float = 0
    private var strideKey: Float = 0
    package private(set) var flex: Float = 0
    private var bit = false
    private var voiceTicks = 0
    private var voice: CombatCue?
    private var struck = false
    private var previousKey = 191
    private let maxSpeed: Float
    var point: SIMD2<Float> { [position.x, position.z] }
    var attacking: Bool { phase == .windup || phase == .leap || phase == .land }
    var prone: Bool { phase == .fall || phase == .stunned || phase == .flinch || phase == .dying || phase == .down }

    private var clip: CombatClip {
        let front = side == .front, right = side == .right
        switch phase {
        case .idle: return CombatClip(191...206, 7)
        case .chase, .circle: return CombatClip(363...370, 20)
        case .windup: return CombatClip(346...362, 54)
        case .leap: return CombatClip(214...225, 24)
        case .land: return CombatClip(226...243, 30)
        case .recoil:
            if front { return CombatClip(19...36, 24.8) }
            return CombatClip(right ? 114...130 : 268...284, 24.2)
        case .fall:
            if front { return CombatClip(39...77, 32) }
            return CombatClip(right ? 134...164 : 288...318, 30)
        case .stunned:
            if front { return CombatClip(78...93, 4) }
            return CombatClip(right ? 165...190 : 319...345, 6)
        case .flinch, .dying:
            if front { return CombatClip(0...15, phase == .flinch ? 12 : 3) }
            return CombatClip(right ? 94...110 : 244...264, phase == .flinch ? 12 : 3.5)
        case .down:
            let last = front ? 15 : right ? 110 : 264
            return CombatClip(last...last, 1)
        }
    }

    package var sample: PoseSample {
        if phase == .chase || phase == .circle {
            let frame = Int(strideKey) % 8
            return PoseSample(frame: 363 + frame, next: 363 + (frame + 1) % 8, fraction: strideKey - floor(strideKey))
        }
        return clip.pose(ticks, loop: phase == .idle || phase == .stunned)
    }

    init(_ point: SIMD2<Float>, collision: TownCollision, stats: GroanerStats) {
        position = [point.x, collision.ground(point) ?? 0, point.y]
        healthQ12 = stats.healthQ12
        maxSpeed = 3.6 * Float(stats.speedQ12) / 4096
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        ticks = 0
        if next == .circle || next == .chase { strideKey = 0 }
        if next == .leap { bit = false }
        if next == .recoil || next == .fall { speed = 0 }
    }

    mutating func hit(damageQ12: Int, heading: Float) {
        guard healthQ12 > 0 else { return }
        struck = true
        healthQ12 = max(0, healthQ12 - damageQ12)
        // sharedFunc_800E33DC_2_s00. A fallen Groaner retains the side
        // it landed on. A fatal hit must not restart its fall.
        if prone {
            if phase == .stunned { enter(healthQ12 == 0 ? .dying : .flinch) }
            return
        }
        let angle = (heading - yaw + .pi).wrapped
        let previous = side
        side = abs(angle) < .pi / 4 ? .front : angle > 0 ? .right : .left
        if healthQ12 <= 100 * 4096 { enter(.fall) }
        else if phase != .recoil || previous != side { enter(.recoil) }
    }

    private mutating func steer(_ bearing: Float, jumping: Bool) {
        let step = Float.pi / 240
        let threshold = jumping ? Float.pi / 180 : Float.pi / 480 + Float.pi / 2048
        for _ in 0..<(jumping || phase == .circle ? 2 : 3) {
            let delta = (bearing - yaw).wrapped
            if abs(delta) <= threshold { yaw = bearing; break }
            yaw = (yaw + (delta > 0 ? step : -step)).wrapped
        }
    }

    mutating func advance(towards player: SIMD3<Float>, awake: Bool, canAttack: Bool,
                          collision: TownCollision, random: inout ShotSpread) {
        var previousYaw = yaw
        let target = SIMD2(player.x, player.z)
        let offset = target - point
        let distance = simd_length(offset)
        ticks += 1
        let finished = ticks >= clip.duration
        var velocity = SIMD2<Float>.zero
        switch phase {
        case .idle:
            if awake {
                yaw = offset.yaw
                previousYaw = yaw
                enter(.chase)
            }
        case .chase, .circle:
            steer(offset.yaw, jumping: false)
            let delta = (offset.yaw - yaw).wrapped
            let limit = maxSpeed * (1 - 1.5 * max(0, delta / (2 * .pi) - 20 / 360))
            speed += (limit - speed).clamped(-9.5/120...9.5/120)
            strideKey = (strideKey + (previousYaw == yaw ? speed : max(1, speed)) / maxSpeed * 20 / 120)
                .truncatingRemainder(dividingBy: 8)
            velocity = SIMD2.forward(yaw) * speed
            if phase == .circle {
                let elapsed = Float(ticks) / 120
                let timeChance: Float = elapsed > 7.5 ? 0.5 : elapsed > 6 ? 0.25 + 0.375 * (elapsed - 6) : 0
                let rangeChance: Float = distance > 5.25 ? 0.5 : distance > 3.5 ? 0.25 + 1.75 * (distance - 3.5) / 4 : 0
                if Float(random.rand16() & 4095) < 4096 * (timeChance + rangeChance) { enter(.chase) }
            } else if canAttack && distance <= 3 && abs(delta) < .pi / 6 && abs(position.y - player.y) < 0.8 &&
                        (distance < 1.5 || (random.rand16() & 4095) > Int(distance * 4096 / 3) >> 2) &&
                        !collision.obstructed(from: position + [0,0.6,0], to: player + [0,0.6,0]) {
                enter(.windup)
            }
        case .windup:
            steer(offset.yaw, jumping: true)
            speed = max(0, speed - 9.5 / 120)
            velocity = SIMD2.forward(yaw) * speed
            if finished {
                enter(.leap)
                speed = min(4.5, (distance - 0.23 - 0.14) * 2)
                vertical = (player.y - position.y + 1.4) * 2.35
            }
        case .leap, .land:
            if sample.frame <= 222 { steer(offset.yaw, jumping: true) }
            let turn = min(.pi / 4, max(0, Float(phase == .land ? ticks + 15 : ticks - 45)) * (67.8 * .pi / 180 / 120))
            velocity = SIMD2.forward(yaw + turn) * speed
            if sample.frame >= 222 && sample.frame <= 235 { speed = max(0, speed - 0.3 / 120) }
            if sample.frame >= 236 && sample.frame <= 242 { speed = max(0, speed - 1.2 / 120) }
            if finished {
                if phase == .leap { enter(.land) }
                else {
                    yaw = (yaw + .pi / 4).wrapped
                    previousYaw += .pi / 4
                    enter(.circle)
                }
            }
        case .recoil:
            if finished { enter(.chase) }
        case .fall:
            if side == .front && sample.frame < 49 { velocity = -SIMD2.forward(yaw) * 5.3333 }
            if (134..<157).contains(sample.frame) || (288..<311).contains(sample.frame) {
                velocity = SIMD2.forward(yaw + (side == .right ? -.pi/2 : .pi/2)) * 1.6954
            }
            if finished { enter(hp == 0 ? .dying : .stunned) }
        case .stunned, .down: break
        case .flinch:
            if finished { enter(hp == 0 ? .dying : .stunned) }
        case .dying:
            if finished { enter(.down) }
        }
        // Groaner_AnimUpdate saves the previous heading after applying
        // the flex, including the 45 degree landing correction.
        let lag = (previousYaw - yaw).wrapped
        let range = attacking || phase == .chase || phase == .circle ? Float.pi * 0.3125 : 0
        let goal = lag == 0 ? 0 : lag > 0 ? range : -range
        let step = Float.pi * 0.75 / 120
        flex += (goal - flex).clamped(-step...step)
        let next = collision.move(point, velocity / 120)
        let floor = collision.ground(next) ?? 0
        let jumping = phase == .leap || phase == .land
        let gravity: Float = jumping ? ((222...235).contains(sample.frame) ? 14.7 : 4.9) : 9.8
        vertical -= gravity / 120
        let y = max(floor, position.y + vertical / 120)
        if y == floor { vertical = 0 }
        position = [next.x, y, next.y]
    }

    var collidable: Bool { phase != .dying && phase != .down }

    mutating func resolveContact(_ shape: ActorCylinder, with obstacle: ActorCylinder, collision: TownCollision) {
        let correction = shape.push(from: obstacle)
        guard correction != .zero else { return }
        let next = collision.move(point, correction)
        position.x = next.x
        position.z = next.y
    }

    // Each paw contact fires on entry, even when both windows overlap.
    // The negative timer delays the jump cue by 0.3 seconds.
    mutating func audio(random: inout ShotSpread, emit: (CombatCue, Float, Int) -> Void) {
        let key = sample.frame
        defer { previousKey = key; struck = false }
        if voiceTicks > 0 {
            voiceTicks -= 1
            if voiceTicks == 0 { voice = nil }
        } else if voiceTicks < 0 {
            voiceTicks += 1
            if voiceTicks == 0 {
                emit(.leap, 0.5, 0)
                voiceTicks = 240
            }
        }
        if struck && voice != .hurt {
            emit(prone && phase == .flinch ? .hurt : .fall, 0.5, 0)
            voice = .hurt
            voiceTicks = 120
        } else if phase == .leap && ticks == 0 && voice != .hurt {
            voice = .leap
            voiceTicks = -36
        } else if voice == nil && hp > 0 && !attacking {
            if phase == .chase || phase == .circle {
                emit(.chase, 0.25, 0)
                voice = .chase
                voiceTicks = 60 + random.rand16() % 12
            } else if random.rand16() & 15 == 0 {
                emit(.growl, Float(32 + healthQ12 / (280 * 128)) / 256, 0)
                voice = .growl
                voiceTicks = 576 + random.rand16() % 384
            }
        }
        for window in [366...369, 368...372] where window.contains(key) && !window.contains(previousKey) {
            let ratio = max(0, speed / maxSpeed)
            emit(.step, (64 + floor(64 * ratio)) / 256, Int(32 * ratio) + (random.rand16() & 7))
        }
    }

    // Groaner_ControlJumpAttack and the Groaner ATTACK_FIGHT entry.
    mutating func bite(player: SIMD3<Float>, cylinder: ActorCylinder, collision: TownCollision) -> SIMD3<Float>? {
        guard phase == .leap, !bit, (222...223).contains(sample.frame) else { return nil }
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
