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

/// player_control.c, EUR. Distances are Q12 metres and one turn is 4096.
struct AimRules: Sendable {
    var extraAutoAiming = true // settings_reset.c
    var dark = false

    enum Search: Equatable {
        case cone(angle: Int, radius: Int)
        case side(sign: Int, angle: Int, radius: Int)
        case weighted(ahead: Int, radius: Int)
        case nearest(ahead: Int, radius: Int)
    }

    var raise: Search {
        if extraAutoAiming { return sustained }
        return dark ? .weighted(ahead: 3686, radius: 8601) : .weighted(ahead: 12288, radius: 28672)
    }

    func attack(_ weapon: Weapon) -> Search {
        let reach = weapon == .pipe ? (dark ? 4096 : 12288) : (dark ? 8601 : 28672)
        return .nearest(ahead: reach, radius: reach)
    }

    func change(_ turn: Int) -> Search {
        .side(sign: turn, angle: dark ? 1365 : 2730, radius: dark ? 12288 : 40960)
    }

    var moved: Search { .cone(angle: dark ? 284 : 568, radius: dark ? 12288 : 40960) }
    var sustained: Search { .cone(angle: 568, radius: dark ? 12288 : 40960) }
}

struct AimLock: Equatable {
    let index: Int
    let pitch: Int // from the downward axis, 1024 is horizontal
}

private struct AimOffset {
    let x, y, z: Int
    let range: Int // Q6 planar magnitude
    let yaw, pitch: Int

    init(from start: SIMD3<Float>, to end: SIMD3<Float>) {
        func q(_ n: Float) -> Int { Int((n * 4096).rounded()) }
        func angle(_ a: Int, _ b: Int) -> Int {
            Int((atan2(Double(a), Double(b)) * 2048 / .pi).rounded())
        }
        x = q(end.x) - q(start.x)
        y = q(start.y) - q(end.y)
        z = q(start.z) - q(end.z)
        range = Int(sqrt(Double(Self.square(x) + Self.square(z))))
        yaw = angle(x, z)
        pitch = angle(range << 6, y)
    }

    // Shift the signed difference before squaring. Reversing the subtraction
    // changes the boundary for positions between two Q6 samples.
    static func square(_ n: Int) -> Int { (n >> 6) * (n >> 6) }
    static func wrap(_ angle: Int) -> Int { ((angle + 2048) & 4095) - 2048 }

    func score(_ search: AimRules.Search, facing: Int, reference: Int) -> Int? {
        let error = abs(Self.wrap(yaw - facing))
        switch search {
        case .cone(let angle, let radius), .side(_, let angle, let radius):
            guard error <= angle,
                  Self.square(-x) + Self.square(-y) + Self.square(-z) <= Self.square(radius) else { return nil }
            if case .side(let sign, _, _) = search {
                let score = sign * Self.wrap(yaw - reference)
                return score >= 0 ? score : nil
            }
            return abs(yaw)
        case .weighted(let ahead, let radius), .nearest(let ahead, let radius):
            let radians = Double(facing) * .pi / 2048
            let dx = (ahead * Int((4096 * sin(radians)).rounded())) >> 12
            let dz = (ahead * Int((4096 * cos(radians)).rounded())) >> 12
            guard Self.square(dx - x) + Self.square(dz - z) <= Self.square(radius) else { return nil }
            if case .nearest = search { return range }
            return range * range * error
        }
    }
}

/// Player_UpperBodyMainUpdate and func_8007F95C. The box supplies
/// X/Z, but height is measured between the actors' origins.
struct FinishingMove: Equatable {
    enum Action { case kick, stomp }

    let slot: Int
    let action: Action
    var clip: CombatClip {
        action == .kick ? CombatClip(457...484, 20) : CombatClip(485...502, 20)
    }

    static func select(from position: SIMD3<Float>, yaw: Float, changingGait: Bool,
                       aimedGun: Bool, held: Bool, dogs: [Groaner],
                       body: (Groaner) -> BodyVolume) -> Self? {
        guard !changingGait && !aimedGun else { return nil }
        let facing = Int((yaw * 2048 / .pi).rounded())
        for (i, dog) in dogs.enumerated() where dog.healthQ12 > 0 && dog.lowAimPriority {
            var point = body(dog).center
            point.y = dog.position.y
            let delta = AimOffset(from: position, to: point)
            // Math_Distance2dCheck rejects either axis first and truncates
            // each square separately. Q12(0.85) = 3481, Q12(0.3) = 1228.
            guard abs(delta.x) <= 3481, abs(delta.z) <= 3481, abs(delta.y) < 1228,
                  ((delta.x * delta.x) >> 12) + ((delta.z * delta.z) >> 12) <= (3481 * 3481) >> 12,
                  (-1023..<1280).contains(AimOffset.wrap(delta.yaw - facing)) else { continue }
            return Self(slot: i, action: held ? .stomp : .kick)
        }
        return nil
    }
}

struct CombatTrace {
    let bodies: [BodyVolume?]
    let collision: TownCollision

    let flagged: Set<Int>

    init(bodies: [BodyVolume?], collision: TownCollision, flagged: Set<Int> = []) {
        self.bodies = bodies
        self.collision = collision
        self.flagged = flagged
    }

    init(dogs: [Groaner], collision: TownCollision, body: (Groaner) -> BodyVolume) {
        self.init(bodies: dogs.map { $0.healthQ12 >= 0 ? body($0) : nil }, collision: collision,
                  flagged: Set(dogs.indices.filter { dogs[$0].lowAimPriority }))
    }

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

    // func_8005CD38. A retained lock bypasses visibility only after its
    // range check. Side searches exclude it and use Harry's target bearing.
    func lock(from origin: SIMD3<Float>, yaw: Float, previous: Int?,
              search: AimRules.Search, reference: Float? = nil) -> AimLock? {
        let facing = Int((yaw * 2048 / .pi).rounded())
        let bearing = Int(((reference ?? yaw) * 2048 / .pi).rounded())
        var candidates: [(lock: AimLock, flagged: Bool, score: Int)] = []
        for (i, body) in bodies.enumerated() {
            guard let body else { continue }
            let delta = AimOffset(from: origin, to: body.center)
            guard let score = delta.score(search, facing: facing, reference: bearing) else { continue }
            let lock = AimLock(index: i, pitch: delta.pitch)
            if i == previous {
                if case .side = search { continue }
                return lock
            }
            candidates.append((lock, flagged.contains(i), score))
        }
        // Preserve the original pairwise swaps, including the slot order
        // after a lower-scoring third candidate displaces a tied first pair.
        for i in candidates.indices {
            for j in (i + 1)..<candidates.count {
                let a = candidates[i], b = candidates[j]
                if a.flagged != b.flagged ? a.flagged : a.score > b.score {
                    candidates.swapAt(i, j)
                }
            }
            let lock = candidates[i].lock
            if let body = bodies[lock.index],
               first(from: origin, along: body.center - origin)?.index == lock.index { return lock }
        }
        return nil
    }

    // func_8005D50C compares both angles to the initial target. Only
    // the distance threshold follows each closer or equally close hit.
    func refine(_ slot: Int, from origin: SIMD3<Float>) -> AimLock? {
        guard let body = bodies[slot] else { return nil }
        let base = AimOffset(from: origin, to: body.center)
        var best = AimLock(index: slot, pitch: base.pitch)
        var distance = base.range
        for (i, candidate) in bodies.enumerated() where i != slot {
            guard let candidate else { continue }
            let delta = AimOffset(from: origin, to: candidate.center)
            guard abs(AimOffset.wrap(base.yaw - delta.yaw)) <= 227,
                  delta.range <= distance, abs(base.pitch - delta.pitch) <= 227,
                  first(from: origin, along: candidate.center - origin)?.index == i else { continue }
            distance = delta.range
            best = AimLock(index: i, pitch: delta.pitch)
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

/// Player_CombatUpdate supplies the previous joint translation to
/// Combat_AttackPerform. Yaw uses the current hand, pitch comes from
/// the lock. Only the alternate 20-degree search overrides both angles.
struct GunRay {
    let origin: SIMD3<Float>
    let yaw, pitch: Int

    static func joint(_ position: SIMD3<Float>) -> SIMD3<Float> {
        (position * 256).rounded(.toNearestOrAwayFromZero) / 256
    }

    // libkmath.s wraps the angle before looking up a signed Q12 sine.
    // Approximate the table with rounded host sine, including the phase
    // shift of 1024 units for cosine.
    private static func sine(_ angle: Int) -> Int {
        Int((4096 * sin(Double(angle & 4095) * .pi / 2048)).rounded())
    }

    func direction(radius: Int = 0, ring: Int = 0) -> SIMD3<Float> {
        let h = yaw + ((radius * Self.sine(ring)) >> 12)
        let v = pitch + ((radius * Self.sine(ring + 1024)) >> 12)
        let scale = Self.sine(v)
        let x = (scale * Self.sine(h)) >> 12
        let z = (scale * Self.sine(h + 1024)) >> 12
        return SIMD3(Float(x), -Float(Self.sine(v + 1024)), -Float(z)) / 4096
    }
}

extension CombatTrace {
    func gunRay(from origin: SIMD3<Float>, hand: SIMD3<Float>, yaw: Float,
                lock: AimLock?, rules: AimRules) -> GunRay {
        guard let lock, let body = bodies[lock.index] else {
            return GunRay(origin: origin, yaw: Int((yaw * 2048 / .pi).rounded()), pitch: 1024)
        }
        if !rules.extraAutoAiming,
           let base = self.lock(from: origin, yaw: yaw, previous: lock.index, search: rules.sustained),
           let shot = refine(base.index, from: origin), let victim = bodies[shot.index] {
            let angles = AimOffset(from: origin, to: victim.center)
            return GunRay(origin: origin, yaw: angles.yaw, pitch: shot.pitch)
        }
        let bearing = AimOffset(from: hand, to: body.center).yaw
        return GunRay(origin: origin, yaw: bearing, pitch: lock.pitch)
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

    static func handgunRadius(ticks: Int, distance: Float?, dark: Bool = false, fallen: Bool = false) -> Int {
        // field_104 in [0.5, 2] seconds scales the table's 68 by 1.75...0.25.
        let elapsed = min(8192, max(2048, ticks * 4096 / 120))
        let factor = 7168 + (((elapsed - 2048) * 4096 / 6144 * -6144) >> 12)
        var radius = min(170, (factor * 68) >> 12)
        if dark && radius < 170 { radius = (radius + 170) / 2 }
        guard let distance else { return radius }
        if fallen {
            let squared = max(0, Int(distance * distance * 4096) - 2048)
            if squared < 16 * 4096 { radius = (radius * (squared >> 4)) >> 12 }
        }
        if dark { return radius }
        if distance <= 2 { return 0 }
        return distance <= 4 ? radius - radius / 2 : radius
    }

    mutating func fire(weapon: Weapon, ray: GunRay, ticks: Int, distance: Float?,
                       trace: CombatTrace, dark: Bool = false, fallen: Bool = false)
        -> [(index: Int, point: SIMD3<Float>, damage: Int)] {
        let shotgun = weapon == .shotgun
        let spread = Self.handgunRadius(ticks: ticks, distance: distance, dark: dark, fallen: fallen)
        let error = shotgun ? 170 : (spread * randomQ12()) >> 12
        let ring = shotgun ? 341 : 4096
        var hits = [(Int, SIMD3<Float>, Int)]()
        for pellet in 0..<(shotgun ? 12 : 1) {
            let radius = (error * randomQ12()) >> 12
            let angle = pellet * 5 * ring + ((ring * (randomQ12() - 2048)) >> 12)
            let delta = ray.direction(radius: radius, ring: angle) * 12
            if let hit = trace.first(from: ray.origin, along: delta) {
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
