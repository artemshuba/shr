import SH1Assets

struct CreeperBite {
    static let attack = MeleeSweep.Attack(
        53, 5...7, damage: 6, blood: 2, shock: 0,
        range: 819...1638, size: [409, 409, 0])
    let origin: SIMD3<Int>
    let aim: CombatAngles
    let offset: Int
    let audible: Bool

    func contact(
        _ sweep: inout MeleeSweep, eye: SIMD3<Float>, player: BodyVolume,
        collision: TownCollision
    ) -> MeleeSweep.Impact? {
        sweep.strike(
            Self.attack, offset: offset, origin: origin, angles: aim,
            eye: eye, target: player, collision: collision)
    }
}

struct CreeperControl: Sendable {
    enum Mode: Int, Sendable {
        case idle = 1, walk, attack, stunned, damage
    }

    var mode: Mode
    var clock: CreeperPlayback
    var yaw: Int
    let limit: Int
    var speed = 0
    var attackTimer = 0
    var chirpTimer = 0
    var direction = 0
    var hasAttacked = false
    var target = SIMD2<Int>.zero
    var home: SIMD2<Int>?
    var returning = false
    var detected = false
    var alerted = false
    var paired = false
    var waiting = false
    var locked: Bool { mode == .attack }

    mutating func approach(_ goal: Int, acceleration: Int, delta: Int) {
        let amount = (acceleration * delta) >> 12
        speed += min(amount, max(-amount, goal - speed))
    }

    // Creeper_ControlWalkForward tests the remembered position and the
    // path first. A group flag prevents two slots starting the same bite.
    mutating func tryAttack(_ target: EnemyBearing, available: Bool) -> Bool {
        guard available && target.distance < 2048 && abs(target.turn) < 113 else { return false }
        mode = .attack
        clock.link(.windup)
        attackTimer = 0
        return true
    }

    // Creeper_ControlAttack reads the incoming anim time. The chirp
    // latches on the strike window even when the sweep misses.
    mutating func bite(
        from position: SIMD3<Int>, at player: SIMD3<Int>, strikeHeight: Int,
        floor: Int, playerFloor: Int, blocked: Bool, delta: Int,
        findHeading: () -> Int
    ) -> CreeperBite? {
        if blocked {
            mode = .walk
            clock.link(.walk)
            return nil
        }
        let key = clock.frame
        if clock.motion == .windup || (clock.motion == .attack && !clock.active) || (4...7).contains(key) {
            let target = EnemyBearing(player &- position, yaw: yaw)
            if target.distance < 1638 {
                approach(0, acceleration: 65536, delta: delta)
            } else {
                approach(limit / 2, acceleration: 24576, delta: delta)
            }
            if abs(target.turn) > (delta >> 2) + 1 {
                yaw += target.turn.signum() * (delta >> 1)
            } else {
                yaw = target.heading
            }
            return nil
        }
        approach(0, acceleration: 8192, delta: delta)
        if (9...10).contains(key) {
            let origin = position &+ SIMD3(0, strikeHeight, 0)
            let pitch = CombatAngles.angle(1638, player.y + playerFloor - position.y - floor)
            defer { hasAttacked = true }
            return CreeperBite(
                origin: origin, aim: CombatAngles(yaw: yaw, pitch: pitch),
                offset: key - 4, audible: !hasAttacked)
        }
        if clock.motion == .walk {
            mode = .walk
            attackTimer = 0
            direction = findHeading()
        }
        return nil
    }
}

extension CreeperControl {
    enum Signal { case alert, reply }

    // Hearing ignores obstructions.
    func detects(
        _ player: EnemyBearing, noise: Int, light: EnemyLight, wall: @autoclosure () -> Bool
    ) -> Bool {
        if (noise >> 1) > (player.distance >> 8) { return true }
        return Self.sight(light, idle: mode == .idle).covers(player) && !wall()
    }

    // Creeper_ControlIdle and Creeper_ControlWalkForward. A waiting Creeper has the sharper cone, except in the dark.
    static func sight(_ light: EnemyLight, idle: Bool) -> EnemySight {
        switch light {
        case .day: EnemySight(base: 16384, reach: 49152, power: idle ? 3 : 2)
        case .lamp: EnemySight(base: 49152, reach: 32768, power: idle ? 3 : 1)
        case .dark: EnemySight(base: 3276, reach: 1638, power: 3)
        }
    }

    // NPCs have distinct spawn indices. Apply to other slots in place,
    // before running their controls, using Math_Distance2dCheck.
    mutating func listen(_ signal: Signal, offset: SIMD3<Int>, pending: inout Int) {
        let x = offset.x, z = offset.z
        guard abs(x) <= 65536 && abs(z) <= 65536,
            ((x * x) >> 12) + ((z * z) >> 12) <= 1048576
        else { return }
        switch signal {
        case .alert: alerted = true
        case .reply:
            guard paired, mode == .idle else { return }
            chirpTimer = 0
            pending += 1
            waiting = true
        }
    }

    mutating func idle(
        aware: Bool, delta: Int, random: inout CombatRandom,
        pending: inout Int, signal: inout Signal?
    ) -> CombatCue? {
        approach(0, acceleration: 16384, delta: delta)
        chirpTimer += delta
        if aware { detected = true }
        let wake = aware && random.rand16(.decision) & 7 == 0 && clock.active && clock.motion == .idle
        if wake || alerted {
            mode = .walk
            clock.link(.walk)
            attackTimer = 2048
            chirpTimer = 0
        } else if paired {
            if waiting {
                if random.rand16(.voice) & 7 == 0 && chirpTimer > 2048 && chirpTimer < 10240 {
                    chirpTimer = 0
                    pending -= 1
                    waiting = false
                    return .bugCall
                }
            } else if pending == 0 {
                if random.rand16(.voice) & 511 == 0 && chirpTimer > 16384 {
                    signal = .reply
                    chirpTimer = 0
                    return .bugCall
                } else if random.rand16(.voice) & 63 == 0 && chirpTimer > 8192 {
                    chirpTimer = 3276 + (random.rand16(.voice) & 4095)
                    return .bugChirp
                }
            }
        }
        return nil
    }

    mutating func walk(
        from point: SIMD2<Int>, player: SIMD2<Int>, bearing: EnemyBearing,
        aware: Bool, available: Bool, delta: Int, random: inout CombatRandom,
        blocked: () -> Bool, wall: (Int) -> Bool,
        findHeading: (SIMD2<Int>, inout CombatRandom) -> Int?
    ) {
        if aware || alerted {
            target = player
            returning = false
        }
        let offset = target &- point
        let distance = EnemyBearing([offset.x, 0, offset.y], yaw: yaw).distance
        let turn = abs(bearing.turn)
        let threshold = (delta >> 2) + 1
        if distance < 4915 && !hasAttacked && !blocked() {
            if bearing.distance > 4915 {
                if let home, !returning {
                    returning = true
                    target = home
                } else {
                    mode = .idle
                    clock.link(.idle)
                    attackTimer = 0
                }
            } else if !tryAttack(bearing, available: available) {
                if turn >= 1024 {
                    approach(0, acceleration: 16384, delta: delta)
                } else {
                    approach((limit * (1024 - turn)) >> 10, acceleration: 6144, delta: delta)
                }
                if turn > threshold && random.rand16(.decision) & 7 != 0 {
                    yaw += bearing.turn.signum() * (delta >> 1)
                }
            }
        } else {
            approach(limit, acceleration: 6144, delta: delta)
            attackTimer += delta
            if (turn > 113 && wall(direction))
                || (random.rand16(.decision) & 7 == 0 && attackTimer > (hasAttacked ? 8192 : 2048))
            {
                if attackTimer > 8192 { hasAttacked = false }
                if let next = findHeading(offset, &random) {
                    direction = next
                    attackTimer = 0
                } else {
                    direction = yaw
                }
            }
            let change = GroanerMovement.signed(direction - yaw)
            if abs(change) > threshold { yaw += change.signum() * (delta >> 1) }
        }
    }
}
