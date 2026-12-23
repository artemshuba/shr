import Foundation
import SH1Assets

/// MAP2_S00 patrol, pursuit and circling. Flags 5, 7, 8 and 10
/// have different lifetimes from the permanent CharaFlag_Hit latch.
struct GroanerNavigation: Sendable {
    let tracksPlayer: Bool  // 5, stateStep 3
    private(set) var detecting = false  // 7, current sight or noise
    private(set) var circling = false  // 8, initialized inside Control4
    var running = false  // 10, survives jumps
    var target = SIMD2<Float>.zero
    var bearing = 0
    private(set) var timer = 0
    private(set) var elapsed = 0
    private var walkingTurn = false

    init(tracksPlayer: Bool = true) { self.tracksPlayer = tracksPlayer }

    // Math_Vector2MagCalcSafeQ6 shifts both components before squaring.
    static func range(_ offset: SIMD2<Float>) -> Float {
        let x = GroanerMovement.q(offset.x) >> 6
        let z = GroanerMovement.q(-offset.y) >> 6
        return Float(Int(sqrt(Double(x * x + z * z)))) / 64
    }

    // func_80070360 and func_8006FD90. For MAP2_S00 daylight, row 2
    // at +0x25830 adds up to 4 m to 3 m, with a squared angle weight.
    static func detects(distance: Int, relative: Int, noise: Int, wall: @autoclosure () -> Bool) -> Bool {
        if ((2457 * noise) >> 12) > (distance >> 8) { return true }
        let weight = 4096 - 2 * abs(GroanerMovement.signed(relative))
        return distance <= 12288 + 4 * ((weight * weight) >> 12) && !wall()
    }

    mutating func sense(
        player: SIMD3<Float>, distance: Int, angle: Int, noise: Int, eye: Float,
        trace: PursuitTrace
    ) {
        detecting = Self.detects(
            distance: distance, relative: angle, noise: noise,
            wall: trace.sightBlocked(to: player, eyeHeight: eye))
        if tracksPlayer && detecting { target = [player.x, player.z] }
    }

    mutating func changedControl() {
        circling = false
        walkingTurn = false
    }

    private mutating func plan(
        trace: PursuitTrace, point: SIMD2<Float>, yaw: Int, toPlayer: Int,
        distance: Int, wall: Bool, random: inout CombatRandom
    ) {
        if !circling && distance < 16384 + random.rand16(.steering) % 16384 && !wall {
            bearing = toPlayer
            return
        }
        let probe = 3686 - random.rand16(.steering) % 921
        let hit = trace.blocked(yaw: yaw, distance: probe)
        if circling {
            guard timer == 0 || random.rand16(.steering) & 31 == 0 || (hit && timer >= 0) else { return }
        } else {
            guard timer == 0 || (timer > 0 && hit && (wall || distance < probe)) || random.rand16(.steering) & 31 == 0
            else { return }
        }
        let reach: Int
        if circling {
            reach = 6144 - random.rand16(.steering) % 1536
        } else if hit {
            reach = probe + random.rand16(.steering) % (probe >> 2)
        } else {
            reach = 6144 + random.rand16(.steering) % 1536
        }
        // On complete obstruction the controller retains the 360 degree
        // sentinel until the next angle normalization.
        bearing =
            trace.heading(to: target - point, distance: reach, approach: !circling, random: &random)
            ?? trace.fallback(yaw: yaw, distance: (circling ? reach : probe) * 3 / 4, random: &random)
            ?? 4096
        if hit {
            timer = -(1536 + random.rand16(.steering) % 1536)
        } else if circling {
            timer = 3072 + random.rand16(.steering) % 3072
        } else {
            timer = 1536 + random.rand16(.steering) % 4608
        }
    }

    private mutating func patrol(trace: PursuitTrace, point: SIMD2<Float>, yaw: Int, random: inout CombatRandom) {
        let angle: Int?
        if trace.blocked(yaw: yaw, distance: 3481) {
            angle = trace.fallback(yaw: yaw, distance: 3481, random: &random)
        } else {
            let away = point - target
            let x = GroanerMovement.q(away.x), z = GroanerMovement.q(-away.y)
            // Signed comparison and arithmetic right shift precede ABS.
            let d = x > z ? abs(x) + abs(z >> 1) : abs(x >> 1) + abs(z)
            guard d > 8192 + random.rand16(.patrol) % 16384,
                abs(GroanerMovement.signed(yaw - CombatAngles.angle(x, z))) < 512 + random.rand16(.patrol) % 64
            else { return }
            let jitter =
                SIMD2(Float(random.rand16(.patrol) % 4096 - 2048), Float(2048 - random.rand16(.patrol) % 4096)) / 4096
            angle = trace.heading(to: jitter - away, distance: 3481, approach: true, random: &random)
        }
        bearing = angle ?? -yaw
        walkingTurn = true
    }

    mutating func walk(
        _ movement: inout GroanerMovement, trace: PursuitTrace, speed: Int,
        delta: Int, decide: Bool, random: inout CombatRandom
    ) {
        movement.approach(speed >> 1, acceleration: 24576, delta: delta)
        if walkingTurn {
            let angle = GroanerMovement.signed(bearing - movement.yaw)
            if abs(angle) > ((delta / 3) >> 2) + 1 {
                movement.yaw += angle.signum() * ((delta * 682) >> 12)
            } else {
                movement.yaw = bearing
                walkingTurn = false
            }
        } else if decide {
            // The first actual turn follows the selection update.
            patrol(trace: trace, point: [trace.origin.x, trace.origin.z], yaw: movement.yaw, random: &random)
        }
    }

    mutating func run(
        _ movement: inout GroanerMovement, trace: PursuitTrace, circle: Bool,
        toPlayer: Int, distance: Int, wall: Bool, speedLimit: Int, delta: Int,
        decide: Bool, random: inout CombatRandom
    ) {
        if circle && !circling {
            circling = true
            timer = 0
            elapsed = 0
        }
        if decide {
            plan(
                trace: trace, point: [trace.origin.x, trace.origin.z], yaw: movement.yaw,
                toPlayer: toPlayer, distance: distance, wall: wall, random: &random)
        }
        timer = timer < 0 ? min(timer + delta, 0) : max(timer - delta, 0)
        movement.steer(to: bearing, passes: circle ? 2 : 3, delta: delta)
        let error = GroanerMovement.signed(bearing - movement.yaw)
        let slow = circle ? timer < 0 : error >= 227
        let factor = slow ? 4096 - (((error - 227) * 3) >> 1) : 4096
        movement.approach((speedLimit * factor) >> 12, acceleration: 38912, delta: delta)
        if circle { elapsed += delta }
    }

    // Control4. The thresholds are strict. Both terms drop to 0.5
    // above their upper bounds, even if the prior value was higher.
    static func chaseChance(elapsed: Int, distance: Int) -> Int {
        var chance = 0
        if elapsed > 24576 {
            chance = elapsed > 30720 ? 2048 : 1024 + (((elapsed - 24576) * 6144) >> 14)
        }
        if distance > 14336 {
            chance += distance > 21504 ? 2048 : 1024 + (((distance - 14336) * 7168) >> 14)
        }
        return chance
    }

    func next(
        distance: Int, angle: Int, height: Int, wall: Bool, canAttack: Bool,
        random: inout CombatRandom
    ) -> Groaner.Phase? {
        if circling {
            let chance = Self.chaseChance(elapsed: elapsed, distance: distance)
            return random.rand16(.decision) & 4095 < chance ? .chase : nil
        }
        let attack = distance <= 12288 && (distance < 6144 || (random.rand16(.decision) & 4095) > (distance / 3) >> 2)
        if attack && !wall && canAttack && abs(angle) < 341 && abs(height) < 3276 { return .windup }
        if distance < 4915 && (!canAttack || random.rand16(.decision) & 15 == 0) { return .circle }
        if !detecting && (distance > 49152 || (random.rand16(.decision) & 127 == 0 && distance > 24576)) {
            return .patrol
        }
        return nil
    }
}
