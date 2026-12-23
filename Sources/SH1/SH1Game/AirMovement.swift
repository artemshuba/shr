import SH1Assets

/// Each controller writes desired velocities and acceleration limits.
/// Distance-limited rows brake before reaching the target.
struct AirDrive: Sendable {
    struct Axis: Sendable {
        var target, acceleration: Int
        var distance: Int?

        init(_ value: AirFrames.Drive, distance: Int? = nil) {
            target = value.speed
            acceleration = value.acceleration
            self.distance = distance
        }

        init(_ target: Int, _ acceleration: Int, distance: Int? = nil) {
            self.target = target
            self.acceleration = acceleration
            self.distance = distance
        }

        func advance(_ value: Int, delta: Int) -> Int {
            let rate = abs(acceleration)
            guard rate != 0 else { return value }
            var speed = target
            if let distance, speed != 0 {
                let square = Int32(truncatingIfNeeded: ((speed * speed) >> 12) << 12)
                if abs(distance) < Int(square) / (rate * 2) {
                    let limit = max(1, CombatRoot.q12((abs(distance) * rate * 2) >> 12))
                    speed = min(limit, max(-limit, speed))
                }
            }
            if value < speed { return min(speed, value + ((delta * rate) >> 12)) }
            return max(speed, value + ((delta * -rate) >> 12))
        }

        // Head and bank controllers share a half-degree dead band.
        static func orient(_ difference: Int, rate: Int, acceleration: Int) -> Self {
            let remaining = max(0, abs(difference) - 5) * difference.signum()
            return Self(remaining.signum() * rate, acceleration, distance: remaining)
        }
    }

    var forward, vertical, turn: Axis
    var look: Int

    init(_ frames: AirFrames, _ speed: Int, _ height: Int, _ yaw: Int, look: Int = 0) {
        forward = Axis(frames.drive[speed])
        vertical = Axis(frames.drive[height])
        turn = Axis(0, frames.drive[yaw].acceleration)
        self.look = look
    }

    static func strike(_ kind: AirAttack, angle: Int, rise: Int, frames: AirFrames) -> Self {
        let motion: (Int, Int, Int) =
            switch kind {
            case .standBite: (2, 11, 30)
            case .hoverBite: (7, 15, 35)
            case .scratch: (9, 22, 37)
            }
        var result = Self(frames, motion.0, motion.1, motion.2, look: angle / 2)
        if kind != .scratch { result.forward.distance = 0 }
        result.vertical.distance = kind == .scratch ? rise : 0
        let sign = abs(angle) <= 5 ? 0 : angle.signum()
        result.turn = Axis(
            sign * (frames.drive[motion.2].speed / 2),
            sign * frames.drive[motion.2].acceleration, distance: angle)
        return result
    }
}

struct AirMovement: Sendable {
    typealias Vector = SIMD3<Int>
    var forward = 0, fall = 0
    var yaw: Int
    var pitch = 0, roll = 0, bend = 0
    var yawSpeed = 0, pitchSpeed = 0, rollSpeed = 0, bendSpeed = 0
    // A sub-key positive speed (e.g. 90 on a 34-unit step) would
    // floor to zero forever at 120 Hz. Accumulate only that remainder.
    // Whole PAL steps retain the original independent shifts.
    private var fraction = SIMD4<Int>.zero
    private static func turn(_ speed: Int, delta: Int, remainder: inout Int) -> Int {
        let product = speed * delta
        if delta < 120 && product > 0 && product < 4096 {
            let total = product + remainder
            remainder = total & 4095
            return total >> 12
        }
        remainder = 0
        return product >> 12
    }

    private var force = 0, elevation = 0, direction = 0
    private(set) var blocked = false, landed = false, stoppedGlide = false
    private(set) var velocity = Vector.zero
    var impact = Vector.zero

    init(yaw: Int) { self.yaw = yaw }

    var settled: Bool {
        forward == 0 && fall >= 0 && pitchSpeed == 0 && yawSpeed == 0 && rollSpeed == 0 && bendSpeed == 0 && force == 0
    }

    mutating func steer(_ drive: AirDrive, gliding: Bool, delta: Int) {
        forward = drive.forward.advance(forward, delta: delta)
        fall = drive.vertical.advance(fall, delta: delta)
        yawSpeed = drive.turn.advance(yawSpeed, delta: delta)
        yaw = (yaw + (Self.turn(yawSpeed, delta: delta, remainder: &fraction.x))) & 4095
        func bank(_ target: Int, _ angle: Int) -> AirDrive.Axis {
            let value = gliding ? min(512, max(-512, target)) : 0
            return .orient(value - angle, rate: 1365, acceleration: 5461)
        }
        pitchSpeed = bank((fall * -81) >> 12, pitch).advance(pitchSpeed, delta: delta)
        rollSpeed = bank((yawSpeed * 614) >> 12, roll).advance(rollSpeed, delta: delta)
        pitch += Self.turn(pitchSpeed, delta: delta, remainder: &fraction.y)
        roll += Self.turn(rollSpeed, delta: delta, remainder: &fraction.z)
        let head = min(682, max(-682, drive.look))
        let neck = AirDrive.Axis.orient(head - bend, rate: 1024, acceleration: 6144)
        bendSpeed = neck.advance(bendSpeed, delta: delta)
        bend += Self.turn(bendSpeed, delta: delta, remainder: &fraction.w)
    }

    private static func square(_ n: Int) -> Int { (n * n) >> 12 }

    private static func vector(_ speed: Int, _ y: Int, _ yaw: Int) -> Vector {
        [(speed * CombatAngles.sine(yaw)) >> 12, y, (speed * CombatAngles.sine(yaw + 1024)) >> 12]
    }

    private mutating func deflect(_ step: AirStep, offset: Vector) -> Int {
        guard step.blocked || step.landed else { return 0 }
        let length = CombatRoot.q12(Self.square(offset.x) + Self.square(offset.y) + Self.square(offset.z))
        if length > 6 * 4096 {
            let factor = ((length - 6 * 4096) * 4096) / length
            impact &+= (((offset &* factor) &>> 12) &* 3276) &>> 12
        }
        return max(0, length - 5 * 4096)
    }

    /// Movement and knockback use separate collision queries. The temporary
    /// forward offset of the cylinder is restored between them.
    mutating func move(
        from position: inout Vector, hull: AirHull, shape: AirFrames.Shape,
        frames: AirFrames, delta: Int, collision: TownCollision, others: [ActorCylinder]
    ) -> Int {
        let forward = forward, yaw = yaw
        func move(_ speed: Vector, offset: Vector, from p: Vector) -> AirStep {
            let body = hull.moving(at: p, shape: shape, speed: forward, yaw: yaw, frames: frames)
            let contact = collision.combatMove(body, at: CombatSpace.world(p), offset: offset, actors: others)
            return AirStep(
                from: p, offset: offset, velocity: speed, contact: contact, shape: shape,
                delta: delta, floorAt: { collision.streetSurface($0).height })
        }

        let speed = Self.vector(forward, fall, yaw)
        let offset = (speed &* delta) &>> 12
        let step = move(speed, offset: offset, from: position)
        position = step.position
        velocity = step.velocity
        fall = velocity.y
        blocked = step.blocked
        landed = step.landed
        stoppedGlide = shape == .gliding && Self.square(velocity.x) + Self.square(velocity.z) < 2007
        var damage = deflect(step, offset: offset)

        let kick = impact &* 3
        impact = .zero
        var push = Self.vector(
            (force * CombatAngles.sine(elevation + 1024)) >> 12,
            (force * CombatAngles.sine(elevation)) >> 12, direction)
        if Self.square(kick.x) + Self.square(kick.y) + Self.square(kick.z) > 0 { push &+= kick }
        if push == .zero {
            force = 0
            elevation = 0
            direction = yaw
            return damage
        }
        let shift = (push &* delta) &>> 12
        let second = move(push, offset: shift, from: position)
        position = second.position
        blocked = second.blocked
        landed = second.landed
        damage += deflect(second, offset: shift)
        let horizontal = Self.square(push.x) + Self.square(push.z)
        direction = CombatAngles.angle(push.x, push.z)
        elevation = CombatAngles.angle(push.y, CombatRoot.q12(horizontal))
        force = max(0, CombatRoot.q12(horizontal + Self.square(push.y)) - delta * 6)
        return damage
    }
}

extension AirDrive {
    // sharedFunc_800DF448 / 800D57C8 / 800E021C use distance to the
    // routed point. The controller checks attacks against the original point.
    static func approach(
        _ kind: AirAttack, clock: AirPlayback, field: AirField,
        position: SIMD3<Int>, yaw: Int, outer: Int, baseFloor: Int,
        target: SIMD3<Int>, frames: AirFrames, fast: Bool = false,
        retreat: Bool = false, speed: Int = 2, turn: Int = 0
    ) -> Self {
        let difference = target &- position
        let range = AirField.length(difference)
        let angle = AimOffset.wrap(AirField.angle(difference) - yaw)
        var height = target.y
        if kind != .standBite {
            if field.landable(target) && range > 16384 {
                let top = min(position.y, min(field.floor(position), baseFloor) - 6963)
                let fraction = min(4096, (range - 16384) >> 3)
                height += ((top - height) * fraction) >> 12
            }
            height = max(field.lowerLimit, height)
        }

        let rise = height - position.y
        let vertical = rise > 204 ? -1 : (rise < -204 ? 1 : 0)
        let launch = clock.motion == .launch
        let moving = range > outer + 204
        let f, v, r: Int
        var distance, climb: Int?
        switch kind {
        case .standBite:
            let arc = fast ? 341 : 682
            if retreat {
                (f, r) = (1, 29)
            } else if launch {
                (f, r) = (3, 31)
            } else if moving && (-arc..<arc).contains(angle) {
                (f, r) = fast ? (3, 31) : (0, 28)
            } else {
                (f, r) = (2, 30)
            }
            v = launch ? 13 : (clock.motion == .takeOff ? 12 : 11)
            if !launch && !retreat { distance = range }
        case .hoverBite:
            if retreat {
                (f, r) = (6, 34)
            } else if moving && (-512..<512).contains(angle) {
                (f, r) = (5, 33)
            } else {
                (f, r) = (7, 35)
            }
            if clock.active && clock.motion == .takeOff {
                v = 17
            } else if clock.motion == .steadyHover {
                v = 18
            } else {
                v = 15 + vertical
                climb = rise
            }
            if !retreat { distance = range }
        case .scratch:
            let row = frames.glideSpeed(angle: angle, speed: speed, turn: turn)
            r = 28 + row
            f = clock.motion == .land ? 10 : row
            if clock.motion == .land {
                v = 25
            } else if launch {
                v = 24
            } else {
                v = 22 + vertical
                climb = rise
            }
        }

        var drive = Self(frames, f, v, r, look: angle / 2)
        drive.forward.distance = distance
        drive.vertical.distance = climb
        let sign = abs(angle) <= 5 ? 0 : angle.signum()
        drive.turn = Axis(sign * frames.drive[r].speed, sign * frames.drive[r].acceleration, distance: angle)
        return drive
    }
}
