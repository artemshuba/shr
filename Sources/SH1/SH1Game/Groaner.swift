import Foundation
import SHCore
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

/// A repeatable sparring partner using a subset of Groaner states.
package struct Groaner: Sendable {
    enum Phase {
        case idle, chase, windup, leap, land, recoil, fall, down

        var clip: CombatClip {
            switch self {
            case .idle: CombatClip(191...206, 7)
            case .chase: CombatClip(363...370, 20)
            case .windup: CombatClip(346...362, 54)
            case .leap: CombatClip(214...225, 24)
            case .land: CombatClip(226...243, 30)
            case .recoil: CombatClip(19...36, 24.8)
            case .fall: CombatClip(134...164, 24)
            case .down: CombatClip(94...110, 3.5)
            }
        }
    }

    package private(set) var position: SIMD3<Float>
    package private(set) var yaw: Float = 0
    private(set) var healthQ12 = 210 * 4096
    var hp: Int { (healthQ12 + 4095) >> 12 }
    private(set) var phase = Phase.idle
    private var ticks = 0
    private var speed: Float = 0
    private var bit = false
    var point: SIMD2<Float> { [position.x, position.z] }
    package var sample: PoseSample { phase.clip.pose(ticks, loop: phase == .idle || phase == .chase) }

    init(_ point: SIMD2<Float>, collision: TownCollision) {
        position = [point.x, collision.ground(point) ?? 0, point.y]
    }

    private mutating func enter(_ next: Phase) {
        phase = next
        ticks = 0
        speed = 0
        bit = false
    }

    mutating func hit(damageQ12: Int) {
        guard hp > 0 else { return }
        healthQ12 = max(0, healthQ12 - damageQ12)
        enter(hp == 0 ? .fall : .recoil)
    }

    mutating func advance(towards target: SIMD2<Float>, awake: Bool, separation: SIMD2<Float>,
                          collision: TownCollision) -> Int {
        let offset = target - point
        let distance = simd_length(offset)
        ticks += 1
        let finished = ticks >= phase.clip.duration
        switch phase {
        case .idle:
            if awake { enter(.chase) }
        case .chase:
            yaw = offset.yaw
            if distance <= 2.2 { enter(.windup) }
            else { speed = min(3.6, speed + 9.5 / 120) }
        case .windup:
            yaw = offset.yaw
            if finished {
                enter(.leap)
                speed = min(4.5, max(0, distance - 0.44) * 2)
            }
        case .leap:
            if finished { enter(.land) }
        case .land, .recoil:
            if finished { enter(.chase) }
        case .fall:
            if finished { enter(.down) }
        case .down: break
        }
        if phase == .chase || phase == .leap {
            var velocity = SIMD2.forward(yaw) * speed + separation
            if distance < 0.55 { velocity -= SIMD2.forward(offset.yaw) * 2 }
            let next = collision.move(point, velocity / 120)
            position = [next.x, collision.ground(next) ?? position.y, next.y]
        }
        // Groaner jump contact is live on two keys. Latch it once per leap.
        if phase == .leap, !bit, (222...223).contains(sample.frame),
           simd_distance(point, target) < 1.16, abs((offset.yaw - yaw).wrapped) < 1.2,
           collision.boomLength(from: position + [0,0.5,0], yaw: offset.yaw + .pi,
                                pitch: 0, length: distance) >= distance {
            bit = true
            return 10
        }
        return 0
    }
}
