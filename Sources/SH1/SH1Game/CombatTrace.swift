import Foundation
import SHCore
import SH1Assets
import simd

/// player_control.c, EUR. Distances are Q12 metres and one turn is 4096.
struct AimRules: Equatable, Sendable {
    var extraAutoAiming = true  // settings_reset.c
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
        let reach = weapon.isMelee ? (dark ? 4096 : 12288) : (dark ? 8601 : 28672)
        return .nearest(ahead: reach, radius: reach)
    }

    func change(_ turn: Int) -> Search {
        .side(sign: turn, angle: dark ? 1365 : 2730, radius: dark ? 12288 : 40960)
    }

    /// The reach of a modern lock, metres.
    var lockRadius: Float { dark ? 3 : 10 }

    var moved: Search { .cone(angle: dark ? 284 : 568, radius: dark ? 12288 : 40960) }
    var sustained: Search { .cone(angle: 568, radius: dark ? 12288 : 40960) }
}

struct AimLock: Equatable {
    let index: Int
    let pitch: Int  // from the downward axis, 1024 is horizontal
}

struct AimOffset {
    let x, y, z: Int
    let range: Int  // Q6 planar magnitude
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
                Self.square(-x) + Self.square(-y) + Self.square(-z) <= Self.square(radius)
            else { return nil }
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
struct FinishingMove: Equatable, Sendable {
    enum Action: Sendable { case kick, stomp }

    let slot: Int
    let action: Action
    var clip: CombatClip {
        action == .kick ? CombatClip(457...484, 20) : CombatClip(485...502, 20)
    }

    static func select(
        from position: SIMD3<Float>, yaw: Float, changingGait: Bool,
        aimedGun: Bool, held: Bool, enemies: [any CombatEnemy],
        body: (any CombatEnemy) -> BodyVolume = { $0.body }
    ) -> Self? {
        guard !changingGait && !aimedGun else { return nil }
        let facing = Int((yaw * 2048 / .pi).rounded())
        for (i, enemy) in enemies.enumerated() where enemy.healthQ12 > 0 && enemy.lowAimPriority {
            var point = body(enemy).center
            point.y = enemy.position.y
            let delta = AimOffset(from: position, to: point)
            // Math_Distance2dCheck rejects either axis first and truncates
            // each square separately. The radius is actor-specific.
            let radius = enemy.finishRadius
            guard abs(delta.x) <= radius, abs(delta.z) <= radius, abs(delta.y) < 1228,
                ((delta.x * delta.x) >> 12) + ((delta.z * delta.z) >> 12) <= (radius * radius) >> 12,
                (-1023..<1280).contains(AimOffset.wrap(delta.yaw - facing))
            else { continue }
            return Self(slot: i, action: held ? .stomp : .kick)
        }
        return nil
    }
}

/// One snapshot for target selection and attack queries. Empty slots preserve NPC indices.
struct CombatTrace {
    let bodies: [BodyVolume?]
    let collision: TownCollision

    let flagged: Set<Int>

    init(bodies: [BodyVolume?], collision: TownCollision, flagged: Set<Int> = []) {
        self.bodies = bodies
        self.collision = collision
        self.flagged = flagged
    }

    init(
        enemies: [any CombatEnemy], collision: TownCollision,
        body: (any CombatEnemy) -> BodyVolume = { $0.body }
    ) {
        self.init(
            bodies: enemies.map { $0.collidable ? body($0) : nil }, collision: collision,
            flagged: Set(enemies.indices.filter { enemies[$0].lowAimPriority }))
    }

    func contact(from origin: SIMD3<Float>, along delta: SIMD3<Float>) -> CombatRay.Hit? {
        guard var ray = CombatRay(from: origin, along: delta) else { return nil }
        collision.traceStreet(&ray)
        for (index, body) in bodies.enumerated() {
            if let body { ray.test(body, index: index) }
        }
        return ray.hit
    }

    func first(from origin: SIMD3<Float>, along delta: SIMD3<Float>) -> (index: Int, point: SIMD3<Float>)? {
        guard let hit = contact(from: origin, along: delta), case .actor(let index) = hit.object else { return nil }
        return (index, hit.point)
    }

    // func_8005CD38. A retained lock bypasses visibility only after its
    // range check. Side searches exclude it and use Harry's target bearing.
    func lock(
        from origin: SIMD3<Float>, yaw: Float, previous: Int?,
        search: AimRules.Search, reference: Float? = nil
    ) -> AimLock? {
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
                first(from: origin, along: body.center - origin)?.index == lock.index
            {
                return lock
            }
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
                first(from: origin, along: candidate.center - origin)?.index == i
            else { continue }
            distance = delta.range
            best = AimLock(index: i, pitch: delta.pitch)
        }
        return best
    }
}
