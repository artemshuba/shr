import Foundation
import SH1Assets

/// MAP2_S00 uses +Y down and +Z forward. Keep both the model rotation
/// and the movement heading in turn units, including during landing.
struct GroanerMovement: Sendable {
    var yaw = 0
    var heading = 0
    var speed = 0
    var fallSpeed = 0
    private(set) var turnRate = 0
    private(set) var reacting = false
    private(set) var airborne = false
    private(set) var sliding = false
    private(set) var launched = false

    static func units(_ radians: Float) -> Int { Int((radians * 2048 / .pi).rounded()) }
    static func metres(_ q: Int) -> Float { Float(q) / 4096 }
    static func q(_ value: Float) -> Int { Int((value * 4096).rounded()) }

    // Math_AngleNormalizeSigned maps the half turn to +2048.
    static func signed(_ angle: Int) -> Int {
        let n = angle & 4095
        return n > 2048 ? n - 4096 : n
    }

    static func rotate(_ point: SIMD2<Float>, by angle: Int) -> SIMD2<Float> {
        let s = CombatAngles.sine(angle), c = CombatAngles.sine(angle + 1024)
        let x = q(point.x), z = q(point.y)
        return [metres((x * c + z * s) >> 12), -metres((z * c - x * s) >> 12)]
    }

    static func offset(_ distance: Int, along heading: Int) -> SIMD2<Int> {
        [(distance * CombatAngles.sine(heading)) >> 12, (distance * CombatAngles.sine(heading + 1024)) >> 12]
    }

    mutating func approach(_ target: Int, acceleration: Int, delta: Int) {
        let amount = (delta * acceleration) >> 12
        if speed > target { speed = max(target, speed - amount) } else { speed = min(target, speed + amount) }
    }

    mutating func steer(to target: Int, passes: Int, delta: Int) {
        let threshold = (delta >> 3) + 1
        for _ in 0..<passes {
            let error = Self.signed(target - yaw)
            if abs(error) <= threshold {
                yaw = target
                break
            }
            yaw += error.signum() * (delta >> 2)
        }
    }

    mutating func prepareJump() { launched = false }

    /// Groaner_ControlJumpAttack. A link into the jump already launches
    /// the dog but only active playback receives half gravity.
    mutating func jump(
        _ time: CombatStep, motion: GroanerMotion, key: Int, bearing: Int,
        distance: Int, height: Int, innerRadius: Int
    ) {
        if motion == .windup || (214...222).contains(key) {
            steer(to: bearing, passes: 2, delta: time.delta)
            heading = yaw
        } else {
            heading = min(yaw + 512, heading + ((time.delta * 771) >> 12))
        }
        if motion == .windup {
            approach(0, acceleration: 38912, delta: time.delta)
        } else if motion == .jump && !launched {
            launched = true
            speed = min(18432, (distance - innerRadius - 573) * 2)
            fallSpeed = ((height - 5734) * 9625) >> 12
        }
        if (222...235).contains(key) {
            fallSpeed += time.gravityQ12
            approach(0, acceleration: 1228, delta: time.delta)
        }
        if (236...242).contains(key) {
            approach(0, acceleration: 4915, delta: time.delta)
        }
        if motion == .run {
            yaw += 512
            launched = false
        }
    }

    /// sharedFunc_800E33DC_2_s00. Zero shock uses the player's yaw, which the source keeps within one positive turn.
    /// The velocity divisions truncate toward zero, even on upward hits.
    mutating func hit(from source: Float, impulse: SIMD3<Float>, prone: Bool) -> Groaner.Side {
        let horizontal = SIMD2(impulse.x, impulse.z)
        let magnitude = Self.q(GroanerNavigation.range(horizontal))
        let x = Self.q(impulse.x), z = Self.q(-impulse.z)
        heading = x == 0 && z == 0 ? Self.units(source) & 4095 : CombatAngles.angle(x, z)
        turnRate = prone ? 0 : max(1024, magnitude >> 2)
        reacting = true
        speed = (magnitude * 4096) / 4915
        fallSpeed += (Self.q(-impulse.y) * 4096) / 4915
        let angle = Self.signed(heading - yaw + 2048)
        return abs(angle) < 512 ? .front : angle > 0 ? .right : .left
    }

    /// Groaner_ControlStun writes an extra displacement. Its flag
    /// remains latched past the key window while the dog is airborne.
    mutating func stun(key: Int, side: Groaner.Side, delta: Int, alert: Bool) -> SIMD2<Int> {
        if !reacting { approach(0, acceleration: 7372, delta: delta) }
        if !airborne { sliding = false }
        let front = side == .front
        if front ? (39...48).contains(key) : (134..<157).contains(key) || (288..<311).contains(key) {
            sliding = true
        }
        guard sliding else { return .zero }
        let rate = front ? (alert ? 21845 : 13184) : (alert ? 6944 : 4006)
        let angle = front ? yaw + 2048 : yaw + (side == .right ? -1024 : 1024)
        return Self.offset((delta * rate) >> 12, along: angle)
    }

    // sharedFunc_800E5AA4_2_s00. The flag is cleared on the update
    // after turning finishes, provided horizontal speed is below 0.225.
    private mutating func resolveImpact(delta: Int, running: Bool) {
        if !airborne { approach(0, acceleration: running ? 29488 : 7372, delta: delta) }
        guard turnRate > 0 else {
            if speed < 921 { reacting = false }
            return
        }
        let angle = Self.signed(heading - yaw + 2048)
        let side = abs(angle) < 512 ? -2048 : (angle > 0 ? -1024 : 1024)
        let remaining = Self.signed(heading - yaw - side)
        let step = (delta * turnRate) >> 12
        yaw += remaining > 0 ? step : -step
        let after = Self.signed(heading - yaw - side)
        if remaining > 0 ? after <= 0 : after >= 0 {
            turnRate = 0
            yaw = heading - side
        }
        turnRate = max(0, turnRate - ((delta * 1365) >> 12))
    }

    /// Chara_MovementUpdate1 shifts twice, once before projecting the
    /// speed and again after multiplication by each direction component.
    mutating func displacement(_ time: CombatStep, playback: GroanerPlayback, extra: SIMD2<Int>) -> SIMD3<Int> {
        let jumping = playback.motion == .jump && !playback.linking
        fallSpeed += jumping ? time.gravityQ12 >> 1 : time.gravityQ12
        if reacting {
            resolveImpact(delta: time.delta, running: playback.motion == .run && !playback.linking)
        } else if !jumping {
            heading = yaw
        }
        let move = Self.offset((speed * time.delta) >> 12, along: heading) &+ extra
        return [move.x, (fallSpeed * time.delta) >> 12, move.y]
    }

    mutating func settle(y: Int, floor: Int) -> Int {
        if y > floor { fallSpeed = 0 }
        airborne = y < floor
        return min(y, floor)
    }
}
