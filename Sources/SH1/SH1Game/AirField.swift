import SH1Assets

/// Collision_TriggerQuery clips a line against the incoming edges of the
/// nearby ceiling rectangles. Both line tests operate on signed Q8 deltas.
struct AirCeilings {
    private let zones: [AirFrames.Ceiling]

    init(_ all: [AirFrames.Ceiling], around player: SIMD3<Int>) {
        let reach = 16 * 4096
        zones = all.filter {
            player.x >= $0.x.lowerBound - reach && player.x <= $0.x.upperBound + reach
                && player.z >= $0.z.lowerBound - reach && player.z <= $0.z.upperBound + reach
        }
    }

    private static func edge(
        _ length: Int, _ direction: Int, _ distance: Int,
        _ bounds: ClosedRange<Int>, _ base: Int
    ) -> Int {
        let dir = direction >> 4, d = distance >> 4
        guard dir != 0, (dir > 0 ? d >= 0 : d <= 0), abs(d) <= abs(dir) else { return 4096 }
        let alpha = d * 4096 / dir
        let travel = ((length >> 4) * alpha) >> 12
        guard travel >= (bounds.lowerBound - base) >> 4,
            travel <= (bounds.upperBound - base) >> 4
        else { return 4096 }
        return alpha
    }

    func query(_ start: SIMD3<Int>, _ offset: SIMD3<Int> = .zero) -> (distance: Int, height: Int) {
        let end = start &+ offset
        var best = 4096, height = -65536
        for zone in zones {
            let x = zone.x, z = zone.z
            if (x.lowerBound >= max(start.x, end.x) || min(start.x, end.x) >= x.upperBound)
                && (z.lowerBound >= max(start.z, end.z) || min(start.z, end.z) >= z.upperBound)
            {
                continue
            }
            if x.contains(start.x) && z.contains(start.z) { return (0, zone.height) }
            let edgeX = offset.x >= 0 ? x.lowerBound : x.upperBound
            let edgeZ = offset.z >= 0 ? z.lowerBound : z.upperBound
            let fraction = min(
                Self.edge(offset.x, offset.z, edgeZ - start.z, x, start.x),
                Self.edge(offset.z, offset.x, edgeX - start.x, z, start.z))
            if fraction < best {
                best = fraction
                height = zone.height
                if best == 0 { break }
            }
        }
        guard best < 4096 else { return (32 * 4096, -65536) }
        return ((CombatRoot.length([offset.x, offset.z]) * best) >> 12, height)
    }
}

struct AirField {
    typealias Vector = SIMD3<Int>
    let player: Vector
    var yaw = 0, heading = 0, speed = 0, noise = 0
    var aiming = false, aimTime = 0, targeted = false, canAttack = true
    var difficulty = CombatDifficulty.normal
    var light = EnemyLight.day
    let collision: TownCollision
    let ceilings: AirCeilings
    var others: [ActorCylinder] = []
    var box: SIMD2<Int> = .zero
    var playerBody: ActorCylinder { .harry(CombatSpace.world(player), box: box) }
    /// What the bird collides with, in the order of ``EnemyTurn/obstacles``.
    var bodies: [ActorCylinder] { others + [playerBody] }
    var lowerLimit: Int { min(-12288, player.y - 8192) }

    func ground(_ p: Vector) -> CombatMove { collision.streetSurface([p.x, p.z]) }
    /// Whether the original has this part of the streets in memory.
    func isLoaded(_ p: Vector) -> Bool {
        let place = CombatSpace.world(p)
        return collision.loaded?.hasGround(at: [place.x, place.z]) != false
    }

    func floor(_ p: Vector) -> Int { ground(p).height }
    func landable(_ p: Vector) -> Bool {
        let surface = ground(p)
        return surface.material != 0 && surface.material != 7 && surface.material != 12 && surface.height <= 12288
    }

    static func offset(_ radius: Int, _ angle: Int) -> Vector {
        [(radius * CombatAngles.sine(angle)) >> 12, 0, (radius * CombatAngles.sine(angle + 1024)) >> 12]
    }

    static func square(_ n: Int) -> Int { (n * n) >> 12 }
    static func squared(_ p: Vector) -> Int { square(p.x) + square(p.z) }
    static func length(_ p: Vector) -> Int { CombatRoot.q12(squared(p)) }
    static func angle(_ p: Vector) -> Int { CombatAngles.angle(p.x, p.z) }

    // Only the geometry ray is used to see Harry. Routing includes the
    // other actor cylinders but usually suppresses Harry himself.
    func ray(_ start: Vector, _ offset: Vector, actors: Bool, includePlayer: Bool = false) -> CombatRay.Hit? {
        guard var ray = CombatRay(from: CombatSpace.world(start), along: CombatSpace.world(offset)) else { return nil }
        collision.traceStreet(&ray, ignoringFloors: actors)
        if actors {
            for (i, body) in others.enumerated() { ray.test(body.outer, index: i) }
            if includePlayer { ray.test(playerBody.outer, index: others.count) }
        }
        return ray.hit
    }

    func groundTarget(from position: Vector) -> Vector {
        var result = player &+ Self.offset(1228, Self.angle(position &- player))
        result.y = floor(result)
        return result
    }

    func hoverTarget(from position: Vector, yaw: Int, radius: Int, baseFloor: Int) -> Vector {
        let delta = player &- position
        var angle = Self.angle(delta)
        let relative = AimOffset.wrap(angle - yaw)
        if 1228 + 2 * radius < Self.length(delta) && abs(relative) > 682 {
            angle += relative > 0 ? -682 : 682
        } else {
            angle += 2048
        }
        let behind = abs(AimOffset.wrap(angle - self.yaw)) > 1024
        var target = player &+ Self.offset(behind ? 1228 : 307, angle)
        target.y = max(
            max(lowerLimit, min(baseFloor, floor(target))) - 8192,
            player.y - (behind ? 4505 : 6553))
        return target
    }

    /// sharedFunc_800DEE24. Compares the projected closing speed with the actual player offset when something stops
    /// the next player movement.
    ///
    /// - Parameter own: The body of the bird, which stands in Harry's way like any other.
    func lead(
        from p: Vector, own: ActorCylinder, yaw: Int, forward: Int, delta: Int, baseFloor: Int
    ) -> (point: Vector, time: Int) {
        var speed = speed, heading = heading
        let request = (Self.offset(speed, heading) &* delta) &>> 12
        if delta > 0 {
            let contact = collision.combatMove(
                playerBody, at: CombatSpace.world(player), offset: request, actors: others + [own],
                playerYaw: self.yaw)
            if contact.blocked {
                speed = Self.length(contact.offset) * 4096 / delta
                heading = Self.angle(contact.offset)
            }
        }
        let diff = player &- p
        let relative = AimOffset.wrap(Self.angle(diff) - yaw)
        var time = 10 * 4096, result = player
        if (-682..<682).contains(relative) {
            let closing = max(4096, forward - ((speed * CombatAngles.sine(1024 + yaw - heading)) >> 12))
            time = Self.length(diff) * 4096 / closing
            result &+= Self.offset((speed * time) >> 12, heading)
        }
        result.y = max(player.y - 6553, max(lowerLimit, min(baseFloor, floor(result))) - 8192)
        return (result, time)
    }
}
