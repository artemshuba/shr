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

    /// func_8005CD38, daylight mode 0. Keep a valid lock. The initial
    /// sort compares absolute world angles, even after filtering by facing.
    func lock(from origin: SIMD3<Float>, yaw: Float, previous: Int?) -> Int? {
        var best: Int?
        var priority = Float.infinity
        for (i, candidate) in bodies.enumerated() {
            guard let body = candidate else { continue }
            let delta = body.center - origin
            let bearing = SIMD2(delta.x, delta.z).yaw
            guard simd_length_squared(delta) <= 100,
                  abs((bearing - yaw).wrapped) <= 569 * Float.pi / 2048 else { continue }
            if previous == i { return i }
            if abs(bearing) < priority && first(from: origin, along: delta)?.index == i {
                priority = abs(bearing)
                best = i
            }
        }
        return best
    }
}

/// Four swept samples between consecutive hand transforms, as in Combat_AttackUpdate.
struct PipeLine {
    let hand, direction: SIMD3<Float>

    func strike(_ body: BodyVolume, previous: PipeLine?, heavy: Bool) -> SIMD3<Float>? {
        let old = previous ?? self
        for step in 1...4 {
            let t = Float(step) / 4
            let start = old.hand + t * (hand - old.hand)
            let axis = simd_normalize(old.direction + t * (direction - old.direction))
            let base = start - axis * 0.1
            let length = simd_length(SIMD2(axis.x,axis.z))
            let along = length > 0 ? SIMD2(axis.x,axis.z) / length : [0,-1]
            let side = SIMD2(-along.y,along.x)
            let delta = SIMD2(body.center.x - base.x,body.center.z - base.z)
            let y = axis.y * 1.1, z = length * 1.1
            let height: Float = heavy ? 0.2 : 0.5
            let dy = abs(y) < height ? height * 0.5 : 0
            let dz: Float = z < 0.3 ? 0.15 : 0
            let lo = max(body.bottom, base.y + min(0,y) - dy)
            let hi = min(body.top, base.y + max(0,y) + dy)
            guard lo <= hi else { continue }
            let x = simd_dot(delta,side).clamped(-0.2...0.2)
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

    mutating func randomQ12() -> Int {
        seed = seed &* 1664525 &+ 1013904223
        let r = Int(seed >> 17)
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

struct CombatRig: Sendable {
    typealias Grip = (hand: SIMD3<Float>, tip: SIMD3<Float>)
    let body: @Sendable (Groaner) -> BodyVolume
    let grip: @Sendable (TownPlayer, Weapon, PoseSample?, Float) -> Grip

    init(body: @escaping @Sendable (Groaner) -> BodyVolume,
         grip: @escaping @Sendable (TownPlayer, Weapon, PoseSample?, Float) -> Grip) {
        self.body = body
        self.grip = grip
    }

    init(_ assets: CombatAssets) {
        body = { BodyVolume($0, shapes: assets.dogCollision) }
        grip = { player, weapon, sample, pitch in
            let local = assets[weapon].anchors(hero: assets.hero, locomotion: player.sample, from: player.previous,
                                              blend: player.blend, upper: sample, pitch: pitch)
            func world(_ v: SIMD3<Float>) -> SIMD3<Float> {
                let s = sin(player.yaw), c = cos(player.yaw)
                return player.position + [c*v.x - s*v.z, HeroStance.originHeight + v.y, s*v.x + c*v.z]
            }
            return (world(local.hand), world(local.tip))
        }
    }
}
