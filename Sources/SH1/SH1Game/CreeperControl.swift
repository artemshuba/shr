import SH1Assets

struct CreeperBite {
    static let attack = MeleeSweep.Attack(53,5...7,damage: 6,blood: 2,shock: 0,
                                          range: 819...1638,size: [409,409,0])
    let origin: SIMD3<Int>
    let aim: CombatAngles
    let offset: Int
    let audible: Bool

    func contact(_ sweep: inout MeleeSweep, eye: SIMD3<Float>, player: BodyVolume,
                 collision: TownCollision) -> MeleeSweep.Impact? {
        sweep.strike(Self.attack, offset: offset, origin: origin, angles: aim,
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
    var locked: Bool { mode == .attack }

    mutating func approach(_ goal: Int, acceleration: Int, delta: Int) {
        let amount = (acceleration * delta) >> 12
        speed += min(amount,max(-amount,goal - speed))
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
    mutating func bite(from position: SIMD3<Int>, at player: SIMD3<Int>, strikeHeight: Int,
                       floor: Int, playerFloor: Int, blocked: Bool, delta: Int,
                       findHeading: () -> Int) -> CreeperBite? {
        if blocked {
            mode = .walk
            clock.link(.walk)
            return nil
        }
        let key = clock.frame
        if clock.motion == .windup || (clock.motion == .attack && !clock.active) || (4...7).contains(key) {
            let target = EnemyBearing(player &- position, yaw: yaw)
            if target.distance < 1638 {
                approach(0,acceleration: 65536,delta: delta)
            } else {
                approach(limit / 2,acceleration: 24576,delta: delta)
            }
            if abs(target.turn) > (delta >> 2) + 1 {
                yaw += target.turn.signum() * (delta >> 1)
            } else { yaw = target.heading }
            return nil
        }
        approach(0,acceleration: 8192,delta: delta)
        if (9...10).contains(key) {
            let origin = position &+ SIMD3(0,strikeHeight,0)
            let pitch = CombatAngles.angle(1638,player.y + playerFloor - position.y - floor)
            defer { hasAttacked = true }
            return CreeperBite(origin: origin, aim: CombatAngles(yaw: yaw,pitch: pitch),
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
