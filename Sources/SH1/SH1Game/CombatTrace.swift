import Foundation
import SHCore
import SH1Assets
import simd

/// A segment parameter in [0,1] so the same comparisons work for sight and pellets.
struct BodyVolume {
    let center: SIMD3<Float>
    let bottom, top, radius: Float

    init(center: SIMD3<Float>, bottom: Float, top: Float, radius: Float) {
        self.center = center
        self.bottom = bottom
        self.top = top
        self.radius = radius
    }

    init(_ dog: Groaner, shapes: GroanerCollision) {
        let shape = shapes.shape(dog.sample)
        let offset = SIMD2.forward(dog.yaw) * shape.offset.y + SIMD2.forward(dog.yaw + .pi/2) * shape.offset.x
        center = dog.position + [offset.x, shape.aim, offset.y]
        bottom = dog.position.y + shape.bottom
        top = dog.position.y + shape.top
        radius = shape.radius
    }

    func contact(from start: SIMD3<Float>, along delta: SIMD3<Float>) -> Float? {
        let p = SIMD2(start.x - center.x, start.z - center.z)
        let v = SIMD2(delta.x, delta.z)
        let a = simd_length_squared(v), b = simd_dot(p, v), c = simd_length_squared(p) - radius * radius
        var near: Float = 0, far: Float = 1
        if a > 1e-10 {
            let d = b*b - a*c
            guard d >= 0 else { return nil }
            near = max(near, (-b - sqrt(d)) / a)
            far = min(far, (-b + sqrt(d)) / a)
        } else if c > 0 { return nil }
        if abs(delta.y) > 1e-6 {
            let lo = (bottom - start.y) / delta.y, hi = (top - start.y) / delta.y
            near = max(near, min(lo,hi))
            far = min(far, max(lo,hi))
        } else if start.y < bottom || start.y > top { return nil }
        return near <= far ? near : nil
    }
}

struct CombatTrace {
    let bodies: [BodyVolume?]
    let collision: TownCollision

    func first(from origin: SIMD3<Float>, along delta: SIMD3<Float>) -> (index: Int, point: SIMD3<Float>)? {
        var nearest: Float = 1
        var index: Int?
        for (i, body) in bodies.enumerated() {
            if let t = body?.contact(from: origin, along: delta), t <= nearest {
                nearest = t
                index = i
            }
        }
        guard let index else { return nil }
        let point = origin + nearest * delta
        guard !collision.obstructed(from: origin, to: point) else { return nil }
        return (index, point)
    }

    // func_8005CD38. Modes 1 and 2 search on either side of the current
    // target within 2/3 turn. Mode 0 ranks by absolute world bearing.
    func lock(from origin: SIMD3<Float>, yaw: Float, previous: Int?, turn: Int = 0,
              prone: Set<Int> = []) -> Int? {
        let switching = turn != 0 && previous != nil
        let reference = previous.flatMap { bodies[$0] }.map { body in
            SIMD2(body.center.x - origin.x, body.center.z - origin.z).yaw
        } ?? yaw
        let cone = Float(switching ? 2730 : 569) * .pi / 2048
        var best: Int?
        var priority = Float.infinity
        for (i, candidate) in bodies.enumerated() {
            guard let body = candidate else { continue }
            let delta = body.center - origin
            let bearing = SIMD2(delta.x, delta.z).yaw
            guard simd_length_squared(delta) <= 100,
                  abs((bearing - yaw).wrapped) <= cone else { continue }
            if !switching && previous == i { return i }
            let relative = (bearing - reference).wrapped
            if switching && (previous == i || relative * Float(turn) < 0) { continue }
            let score = abs(switching ? relative : bearing) + (prone.contains(i) ? 2 * Float.pi : 0)
            if score < priority && first(from: origin, along: delta)?.index == i {
                priority = score
                best = i
            }
        }
        return best
    }
}

/// Four swept samples between consecutive hand transforms, as in Combat_AttackUpdate.
struct MeleeLine {
    enum Attack {
        case pipe, heavy, kick, stomp, bite

        var limits: (min: Float, max: Float, size: SIMD3<Float>) {
            switch self {
            case .pipe: (-0.1, 1, [0.4,0.5,0.3])
            case .heavy: (-0.1, 1, [0.4,0.2,0.3])
            case .kick: (0, 0.5, [0.2,0.3,0.4])
            case .stomp: (0, 0.1, [0.2,0.3,0.4])
            case .bite: (0.1, 0.4, [0.3,0.3,0])
            }
        }
    }

    let hand, direction: SIMD3<Float>

    func strike(_ body: BodyVolume, previous: MeleeLine?, attack: Attack) -> SIMD3<Float>? {
        let old = previous ?? self
        let limits = attack.limits
        let span = limits.max - limits.min
        for step in 1...4 {
            let t = Float(step) / 4
            let start = old.hand + t * (hand - old.hand)
            let blended = old.direction + t * (direction - old.direction)
            guard simd_length_squared(blended) > 1e-8 else { continue }
            let axis = simd_normalize(blended)
            let base = start + axis * limits.min
            let length = simd_length(SIMD2(axis.x,axis.z))
            let along = length > 0 ? SIMD2(axis.x,axis.z) / length : [0,-1]
            let side = SIMD2(-along.y,along.x)
            let delta = SIMD2(body.center.x - base.x,body.center.z - base.z)
            let y = axis.y * span, z = length * span
            let height = limits.size.y
            let dy = abs(y) < height ? height * 0.5 : 0
            let dz: Float = z < limits.size.z ? limits.size.z * 0.5 : 0
            let lo = max(body.bottom, base.y + min(0,y) - dy)
            let hi = min(body.top, base.y + max(0,y) + dy)
            guard lo <= hi else { continue }
            let half = limits.size.x * 0.5
            let x = simd_dot(delta,side).clamped(-half...half)
            let depth = simd_dot(delta,along).clamped(-dz...(z + dz))
            let closest = side * x + along * depth
            if simd_distance_squared(delta,closest) <= body.radius * body.radius {
                return [base.x + closest.x, body.center.y.clamped(lo...hi), base.z + closest.y]
            }
        }
        return nil
    }
}

/// Separate gameplay stream so rendering an extra frame never changes a shot.
struct ShotSpread: Sendable {
    private var seed: UInt32 = 1514

    mutating func rand16() -> Int {
        seed = seed &* 1664525 &+ 1013904223
        return Int(seed >> 17)
    }

    mutating func randomQ12() -> Int {
        let r = rand16()
        return (((r * 2) ^ r) >> 3) & 4095
    }

    mutating func damageQ12(_ base: Int) -> Int {
        // Combat_HitApply scales each contact independently by 87.5...112.5%.
        base * ((18432 - randomQ12()) / 4)
    }

    static func handgunRadius(ticks: Int, distance: Float?) -> Int {
        // field_104 in [0.5, 2] seconds scales the table's 68 by 1.75...0.25.
        let elapsed = min(8192, max(2048, ticks * 4096 / 120))
        let factor = 7168 + (((elapsed - 2048) * 4096 / 6144 * -6144) >> 12)
        let radius = min(170, (factor * 68) >> 12)
        guard let distance else { return radius }
        if distance <= 2 { return 0 }
        return distance <= 4 ? radius - radius / 2 : radius
    }

    mutating func fire(weapon: Weapon, aim: SIMD3<Float>, ticks: Int, distance: Float?,
                       trace: CombatTrace, from origin: SIMD3<Float>) -> [(index: Int, point: SIMD3<Float>, damage: Int)] {
        let yaw = SIMD2(aim.x,aim.z).yaw
        let pitch = atan2(aim.y,simd_length(SIMD2(aim.x, aim.z)))
        let shotgun = weapon == .shotgun
        let error = shotgun ? 170 : (Self.handgunRadius(ticks: ticks, distance: distance) * randomQ12()) >> 12
        let ring = shotgun ? 341 : 4096
        let unit = Float.pi / 2048
        var hits = [(Int, SIMD3<Float>, Int)]()
        for pellet in 0..<(shotgun ? 12 : 1) {
            let radius = (error * randomQ12()) >> 12
            let angle = Float(pellet * 5 * ring + ((ring * (randomQ12() - 2048)) >> 12)) * unit
            let h = yaw + floor(Float(radius) * sin(angle)) * unit
            let v = pitch + floor(Float(radius) * cos(angle)) * unit
            let ray = SIMD3<Float>(sin(h)*cos(v),sin(v),-cos(h)*cos(v))
            if let hit = trace.first(from: origin, along: ray * 12) {
                hits.append((hit.index, hit.point, damageQ12(shotgun ? 50 : 100)))
            }
        }
        return hits
    }
}

/// The outer cylinder uses bottomExtent, not the hit box's height.
/// Both actors have CharaCollisionState_Npc, so the two radii add.
struct ActorCylinder: Sendable {
    let point: SIMD2<Float>
    let bottom, top, radius: Float

    static func harry(_ position: SIMD3<Float>) -> Self {
        Self(point: [position.x, position.z], bottom: position.y, top: position.y + 1.6, radius: 0.3)
    }

    func push(from other: Self) -> SIMD2<Float> {
        guard bottom <= other.top, top >= other.bottom else { return .zero }
        let delta = point - other.point
        let distance = simd_length(delta)
        let clearance = radius + other.radius
        guard distance < clearance && distance > 0 else { return .zero }
        return delta * ((clearance - distance) / distance)
    }
}

struct CombatRig: Sendable {
    typealias Grip = (hand: SIMD3<Float>, tip: SIMD3<Float>)
    let cylinder: @Sendable (Groaner) -> ActorCylinder
    let body: @Sendable (Groaner) -> BodyVolume
    let foot: @Sendable (TownPlayer, PoseSample) -> MeleeLine
    let grip: @Sendable (TownPlayer, Weapon, PoseSample?, Float, Float) -> Grip

    init(body: @escaping @Sendable (Groaner) -> BodyVolume,
         foot: @escaping @Sendable (TownPlayer, PoseSample) -> MeleeLine,
         grip: @escaping @Sendable (TownPlayer, Weapon, PoseSample?, Float, Float) -> Grip) {
        cylinder = { dog in
            ActorCylinder(point: dog.point, bottom: dog.position.y, top: dog.position.y + 0.8, radius: 0.14)
        }
        self.foot = foot
        self.body = body
        self.grip = grip
    }

    init(_ assets: CombatAssets) {
        cylinder = { dog in
            let shape = assets.dogCollision.shape(dog.sample)
            let local = shape.cylinder
            let offset = SIMD2.forward(dog.yaw) * local.y + SIMD2.forward(dog.yaw + .pi/2) * local.x
            return ActorCylinder(point: dog.point + offset, bottom: dog.position.y + shape.floor,
                                 top: dog.position.y + shape.top, radius: shape.outerRadius)
        }
        body = { BodyVolume($0, shapes: assets.dogCollision) }
        @Sendable func world(_ player: TownPlayer, _ v: SIMD3<Float>) -> SIMD3<Float> {
            let s = sin(player.yaw), c = cos(player.yaw)
            return player.position + [c*v.x - s*v.z, HeroStance.originHeight + v.y, s*v.x + c*v.z]
        }
        foot = { player, sample in
            let local = assets.footStrike(sample)
            let foot = world(player, local.foot)
            return MeleeLine(hand: foot, direction: simd_normalize(world(player, local.toe) - foot))
        }
        grip = { player, weapon, sample, pitch, twist in
            let local = assets[weapon].anchors(hero: assets.hero, locomotion: player.sample, from: player.previous,
                                              blend: player.blend, upper: sample, pitch: pitch, yaw: twist)
            return (world(player, local.hand), world(player, local.tip))
        }
    }
}

/// Alternate ray queries in collision/los.c. Steering rays reject characters
/// and walls. A character in front of a wall counts as clear for an NPC's
/// player check. All projection and distance comparisons use PS1 Z here.
struct PursuitTrace {
    let origin: SIMD3<Float>
    let collision: TownCollision
    let actors: [ActorCylinder]

    private func firstActor(_ delta: SIMD3<Float>) -> Float? {
        var first: Float?
        for actor in actors {
            let body = BodyVolume(center: [actor.point.x,0,actor.point.y], bottom: actor.bottom,
                                  top: actor.top, radius: actor.radius)
            if let t = body.contact(from: origin, along: delta), t < (first ?? 2) { first = t }
        }
        return first
    }

    func wallToPlayer(_ offset: SIMD2<Float>) -> Bool {
        let ray = SIMD3(offset.x, 0.1, offset.y)
        return collision.obstructed(from: origin, to: origin + ray * (firstActor(ray) ?? 1))
    }

    private func step(_ angle: Int, _ distance: Int) -> SIMD2<Int> {
        let a = Float(angle & 4095) * .pi / 2048
        let x = Int((4096 * sin(a)).rounded()), z = Int((4096 * cos(a)).rounded())
        return [(distance * x) >> 12, (distance * z) >> 12]
    }

    private func blocked(_ step: SIMD2<Int>) -> Bool {
        let ray = SIMD3<Float>(Float(step.x), 0, -Float(step.y)) / 4096
        return firstActor(ray) != nil || collision.obstructed(from: origin, to: origin + ray)
    }

    func blocked(yaw: Float, distance: Int) -> Bool {
        blocked(step(Int((yaw * 2048 / .pi).rounded()), distance))
    }

    // Los_CharaHeadingAngleGet with a full turn. Compare the squared Q6
    // distance from each free endpoint to the remembered player position.
    func heading(to offset: SIMD2<Float>, distance: Int, approach: Bool, random: inout ShotSpread) -> Int? {
        let x = Int((offset.x * 4096).rounded()), z = Int((-offset.y * 4096).rounded())
        var best: Int?
        var score = approach ? Int.max : 0
        for sector in 0..<12 {
            let angle = ((sector * 30 + random.rand16() % 30) * 4096) / 360
            let end = step(angle, distance)
            guard !blocked(end) else { continue }
            let dx = (x - end.x) >> 6, dz = (z - end.y) >> 6
            let d = dx * dx + dz * dz
            if approach ? d < score : d > score {
                score = d
                best = angle
            }
        }
        return best
    }

    // func_8006F99C uses a signed short for the exponentially wider probes.
    // Always consume all 15 draws, even when the first ray is clear.
    func fallback(yaw: Float, distance: Int, random: inout ShotSpread) -> Int? {
        let base = Int((yaw * 2048 / .pi).rounded())
        var best = -1
        for i in 0..<15 {
            let jitter = random.rand16() & 63
            let span = (256 << ((i + 1) / 2)) + jitter
            let delta = i == 0 ? jitter - 32 : Int(Int16(truncatingIfNeeded: i.isMultiple(of: 2) ? -span : span))
            if best != -1 && abs(best) < abs(delta) { continue }
            if !blocked(step(base + delta, distance)) { best = delta }
        }
        return best == -1 ? nil : (base + best) & 4095
    }
}
