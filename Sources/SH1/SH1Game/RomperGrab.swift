import SH1Assets

struct RomperTarget {
    let point: SIMD3<Int>
    var yaw = 0
    var heading = 0
    var speed = 0
    var floor = 0
}

struct RomperGrab {
    /// Every update on keys 5 and 6 checks for Harry. The leap stops asking before the window ends.
    static let attack = MeleeSweep.Attack(
        54, 3...5, damage: 0, blood: 0, shock: 0,
        range: 1638...3686, size: [1638, 2457, 0])
    let key: Int
    let yaw: Int
    let audible: Bool

    func contact(
        _ sweep: inout MeleeSweep, from origin: SIMD3<Int>, eye: SIMD3<Float>,
        player: BodyVolume?, collision: TownCollision
    ) -> SIMD3<Float>? {
        guard let player else { return nil }
        let aim = CombatAngles(yaw: yaw, pitch: 1024)
        return sweep.strike(
            Self.attack, offset: key - 2, origin: origin, angles: aim, eye: eye,
            target: player, collision: collision)?.contacts.first?.point
    }
}

/// Attack 55. JACK takes the damage straight from Harry's health, so it is no attack that he answers.
struct RomperDrain {
    static let blood = 4  // the size func_8005F6B0 gets with JACK's own blood

    let damage: Int
    let point: SIMD3<Int>
}

extension RomperControl {
    typealias Vector = SIMD3<Int>

    mutating func tryLeap(player: Vector, distance: Int, available: Bool) {
        guard available, !cooldown, fallSpeed == 0,
            distance > 1228 && distance < 13107, player.y > -4096 && player.y < 4915,
            abs(EnemyBearing(player, yaw: yaw).turn) < 341
        else { return }
        control = .leap
        clock.link(.leap)
        locked = true
        cooldown = true
    }

    mutating func slow(delta: Int) {
        if fallSpeed == 0 {
            speed = max(0, speed - delta * 15)
        } else {
            let change = (delta * (speed * 3 + 12288)) >> 12
            speed = speed > 0 ? max(0, speed - change) : min(0, speed + change)
        }
    }

    // Romper_ControlJump predicts half a second ahead while linking,
    // withdrawing the lead over keys 2...5. Only key 2 sets the launch.
    mutating func leap(from p: Vector, to player: RomperTarget, delta: Int) -> RomperGrab? {
        let jumping = clock.motion == .leap && clock.active
        let lead = jumping ? max(0, 2048 - (((clock.time - 8192) / 3) >> 1)) : 2048
        let velocity = GroanerMovement.offset(player.speed, along: player.heading)
        target = SIMD2(player.point.x, player.point.z) &+ ((velocity &* lead) &>> 12)
        let bearing = EnemyBearing([target.x - p.x, 0, target.y - p.z], yaw: yaw)
        if clock.motion == .leap && !clock.active {
            speed = max(0, speed - delta * 15)
            for _ in 0..<4 {
                let turn = GroanerMovement.signed(bearing.heading - yaw)
                if abs(turn) > ((delta >> 3) + 1) >> 1 {
                    yaw += turn.signum() * (delta >> 3)
                } else {
                    yaw = bearing.heading
                }
            }
        } else if jumping {
            if abs(bearing.turn) > (delta >> 4) + 1 { yaw += bearing.turn.signum() * (delta >> 3) }
            if clock.time == 8192 {
                speed = Int(Int16(truncatingIfNeeded: max(1228, bearing.distance))) * 2
                fallSpeed = Int(Int16(truncatingIfNeeded: player.floor - 3276)) * 2 - 10035
                shouted = false
            } else if clock.frame == 5 || clock.frame == 6 {
                defer { shouted = true }
                return RomperGrab(key: clock.frame, yaw: yaw, audible: !shouted)
            }
        } else {
            slow(delta: delta)
        }
        return nil
    }

    // sharedFunc_800E9714_2_s02 and sharedFunc_800D2E9C_0_s00.
    // First fit Harry against the map, then use his reachable point to
    // derive JACK's destination and braking force.
    mutating func catchPlayer(
        from p: Vector, player: RomperTarget,
        resolve: (SIMD2<Int>) -> SIMD2<Int>
    ) {
        control = .pin
        clock.link(.land)
        abovePlayer = true
        let time = speed / 8
        let stopping = ((speed - time * 4) * time) >> 12
        let origin = SIMD2(p.x, p.z)
        let bearing = EnemyBearing(player.point &- p, yaw: yaw)
        let goal =
            stopping >= bearing.distance
            ? origin &+ GroanerMovement.offset(stopping, along: yaw)
            : SIMD2(player.point.x, player.point.z)
        let relative = (yaw - player.yaw) & 4095
        let same = relative < 1024 || relative >= 3072
        let playerPoint = resolve(goal &+ Self.rotate(same ? [-203, 966] : [-364, -1712], yaw))
        pinTarget = playerPoint
        target = playerPoint &+ Self.rotate(same ? [203, -966] : [364, 1712], same ? yaw : yaw + 2048)
        let d = EnemyBearing([target.x - p.x, 0, target.y - p.z], yaw: yaw).distance
        let duration = speed > 0 ? (d << 13) / speed : 0
        brake = duration > 0 ? min(131072, (speed << 12) / duration) : 16384
        heading = bearing.heading
    }

    private static func rotate(_ v: SIMD2<Int>, _ yaw: Int) -> SIMD2<Int> {
        let s = CombatAngles.sine(yaw), c = CombatAngles.sine(yaw + 1024)
        return [(c * v.x + s * v.y) >> 12, (-s * v.x + c * v.y) >> 12]
    }

    mutating func pin(at p: Vector, holding: Bool, delta: Int, random: inout CombatRandom) -> RomperDrain? {
        if p.x != target.x || p.z != target.y {
            heading = CombatAngles.angle(target.x - p.x, target.y - p.z)
        }
        let active = clock.motion == .pin && clock.active
        speed = max(0, speed - ((brake * (active ? 4 : 1) * delta) >> 12))
        holdTime = active ? clock.time - 20 * 4096 : 0
        passable = holding
        if !holding {
            clock.link(.release)
            control = .release
            pinTarget = nil
        } else if clock.time < 24 * 4096 {
            drainReady = true
        } else if drainReady {
            drainReady = false
            let amount = 40960 * (85 + (random.rand16(.damage) & 31)) / 100
            let point = p &+ [CombatAngles.sine(yaw) >> 1, -409, CombatAngles.sine(yaw + 1024) >> 1]
            return RomperDrain(damage: amount, point: point)
        }
        return nil
    }

    mutating func release(random: inout CombatRandom) {
        if clock.motion == .crouch && clock.active && random.rand16(.decision) & 7 == 0 {
            control = .crouch
            locked = false
        }
    }
}
