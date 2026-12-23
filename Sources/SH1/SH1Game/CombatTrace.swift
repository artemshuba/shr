import Foundation
import SHCore
import SH1Assets
import simd

/// Inner hit volume. The continuous segment helper also serves navigation.
struct BodyVolume: Sendable {
    let center: SIMD3<Float>
    let bottom, top, radius, baseY: Float

    init(center: SIMD3<Float>, bottom: Float, top: Float, radius: Float, baseY: Float = 0) {
        self.center = center
        self.baseY = baseY
        self.bottom = bottom
        self.top = top
        self.radius = radius
    }

    static func harry(_ position: SIMD3<Float>, box: SIMD2<Int> = .zero, radius: Int = 942) -> Self {
        Self(center: position + [Float(box.x)/4096,4505.0/4096,-Float(box.y)/4096], bottom: position.y, top: position.y + 6553.0/4096,
             radius: GroanerMovement.metres(radius), baseY: position.y)
    }

    init(_ dog: Groaner, shapes: GroanerCollision) {
        self.init(dog, shape: shapes.shape(dog.playback.rows))
    }

    init(_ dog: Groaner, shape: EnemyShape) {
        self.init(position: dog.position, yaw: dog.movement.yaw, shape: shape)
    }

    init(position: SIMD3<Float>, yaw: Int, shape: EnemyShape) {
        let offset = GroanerMovement.rotate(shape.offset, by: yaw)
        center = position + [offset.x, shape.aim, offset.y]
        baseY = position.y
        bottom = position.y + shape.bottom
        top = position.y + shape.top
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
struct AimRules: Equatable, Sendable {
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
        let reach = weapon.isMelee ? (dark ? 4096 : 12288) : (dark ? 8601 : 28672)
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

struct AimOffset {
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
struct FinishingMove: Equatable, Sendable {
    enum Action: Sendable { case kick, stomp }

    let slot: Int
    let action: Action
    var clip: CombatClip {
        action == .kick ? CombatClip(457...484, 20) : CombatClip(485...502, 20)
    }

    static func select(from position: SIMD3<Float>, yaw: Float, changingGait: Bool,
                       aimedGun: Bool, held: Bool, enemies: [CombatActor],
                       body: (CombatActor) -> BodyVolume) -> Self? {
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

    init(enemies: [CombatActor], collision: TownCollision, body: (CombatActor) -> BodyVolume) {
        self.init(bodies: enemies.map { $0.healthQ12 >= 0 ? body($0) : nil }, collision: collision,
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

/// Continuous approximation for foot and bite contacts.
struct MeleeLine: Sendable {
    let hand, direction: SIMD3<Float>
}

/// Native axes and 4096 angle units per turn. Both guns and melee
/// reconstruct the line from two angles, including the signed shifts.
struct CombatAngles {
    let yaw, pitch: Int

    init(yaw: Int, pitch: Int) {
        self.yaw = yaw
        self.pitch = pitch
    }

    init(_ v: SIMD3<Int>) {
        yaw = Self.angle(v.x, v.z)
        pitch = Self.angle(Int(sqrt(Double(v.x*v.x + v.z*v.z))), v.y)
    }

    static func angle(_ x: Int, _ z: Int) -> Int {
        Int((atan2(Double(x), Double(z)) * 2048 / .pi).rounded())
    }

    // Approximate libkmath's sine table with rounded host sine.
    static func sine(_ angle: Int) -> Int {
        Int((4096 * sin(Double(angle & 4095) * .pi / 2048)).rounded())
    }

    var direction: SIMD3<Int> {
        let scale = Self.sine(pitch)
        return [(scale * Self.sine(yaw)) >> 12, Self.sine(pitch + 1024),
                (scale * Self.sine(yaw + 1024)) >> 12]
    }
}

/// Math_SquareRootQ12 and SquareRoot12 truncate the input to an even
/// exponent and a 64...255 mantissa. Tiny range changes can share a bucket.
enum CombatRoot {
    private static let table = (64...255).map { Int(sqrt(Double($0) * 262144)) }

    static func q12(_ n: Int) -> Int {
        guard n > 0 else { return 0 }
        let shift = (UInt32(n).leadingZeroBitCount & 30) - 24
        let entry = table[(n << shift) - 64]
        return entry >> ((shift + 6) >> 1)
    }
}

/// Combat_AttackUpdate for blunt strikes and bites. Each sample visits all NPC slots before deciding
/// whether to stop the sweep. Starting a new clip resets its history.
struct MeleeSweep: Sendable {
    struct Contact {
        let index: Int
        let point: SIMD3<Float>
    }

    struct Impact {
        let sample: Int
        let contacts: [Contact]
        let impulse: SIMD3<Float>
        var mask: Int { contacts.reduce(0) { $0 | (1 << $1.index) } }
    }

    private typealias Point = SIMD3<Int>
    private struct Pose: Sendable {
        let origin, direction: Point

        init(origin: SIMD3<Float>, angles: CombatAngles) {
            self.origin = [q(origin.x), q(-origin.y), q(-origin.z)]
            direction = angles.direction
        }

        init(hand: SIMD3<Float>, tip: SIMD3<Float>) {
            // Player_CombatUpdate measures the transformed local tip
            // against the current right hand in Q8.
            let start = CombatRay.position(GunRay.joint(hand))
            let end = CombatRay.position(GunRay.joint(tip))
            origin = start &* 16
            direction = CombatAngles(end &- start).direction
        }
    }

    private var previous: Pose?
    private(set) var finished = false

    mutating func advance(_ attack: Attack, offset: Int, player: SIMD3<Float>,
                          hand: SIMD3<Float>, tip: SIMD3<Float>, trace: CombatTrace) -> Impact? {
        advance(attack, offset: offset, eye: player + [0,6553.0/4096,0],
                current: Pose(hand: hand, tip: tip), trace: trace)
    }

    mutating func finish(_ attack: Attack, offset: Int, player: SIMD3<Float>, line: MeleeLine,
                         trace: CombatTrace) -> Impact? {
        let v = line.direction
        return advance(attack, offset: offset, eye: player + [0,6553.0/4096,0],
                       current: Pose(origin: line.hand, angles: CombatAngles([Self.q(v.x),Self.q(-v.y),Self.q(-v.z)])),
                       trace: trace)
    }

    mutating func strike(_ attack: Attack, offset: Int, origin: SIMD3<Int>, angles: CombatAngles,
                         eye: SIMD3<Float>, target: BodyVolume, collision: TownCollision) -> Impact? {
        let current = Pose(origin: Self.world(origin), angles: angles)
        return advance(attack, offset: offset, eye: eye, current: current,
                       trace: CombatTrace(bodies: [target], collision: collision))
    }

    mutating func bite(key: Int, mouth: SIMD3<Float>, yaw: Int, eye: SIMD3<Float>, player: SIMD3<Float>,
                       collision: TownCollision, volume: BodyVolume? = nil) -> Impact? {
        guard (222...223).contains(key) else { return nil }
        let target = volume ?? BodyVolume.harry(player)
        let origin = Pose(origin: mouth, angles: CombatAngles(yaw: yaw, pitch: 1024))
        return advance(.bite, offset: key - 214, eye: eye, current: origin,
                       trace: CombatTrace(bodies: [target], collision: collision))
    }

    private mutating func advance(_ attack: Attack, offset: Int, eye: SIMD3<Float>,
                                  current: Pose, trace: CombatTrace) -> Impact? {
        guard !finished, offset >= attack.window.lowerBound else { return nil }
        if offset >= attack.window.upperBound {
            finished = true
            guard previous != nil || offset == attack.window.upperBound else { return nil }
        }
        let hit = sweep(attack, eye: eye, current: current, trace: trace, shock: attack.shock, stopOnHit: true).first
        if hit != nil { finished = true }
        return hit
    }

    mutating func slash(_ attack: Attack, shock: Int, player: SIMD3<Float>, hand: SIMD3<Float>,
                        tip: SIMD3<Float>, trace: CombatTrace) -> [Impact] {
        sweep(attack, eye: player + [0,6553.0/4096,0], current: Pose(hand: hand, tip: tip),
              trace: trace, shock: shock, stopOnHit: false)
    }

    private mutating func sweep(_ attack: Attack, eye: SIMD3<Float>, current: Pose, trace: CombatTrace,
                                shock: Int, stopOnHit: Bool) -> [Impact] {
        let old = previous ?? current
        previous = current
        // Geometry and slot order are constant across all four tests.
        let candidates = Self.visibleTargets(from: eye, trace: trace)
        guard !candidates.isEmpty else { return [] }
        var hits = [Impact]()
        for step in 1...4 {
            // C division truncates toward zero even for negative coordinates.
            let origin = ((current.origin &* step) &+ (old.origin &* (4-step))) / 4
            let direction = ((current.direction &* step) &+ (old.direction &* (4-step))) / 4
            let line = HitLine(origin: origin, angles: CombatAngles(direction), attack: attack)
            let contacts = line.contacts(candidates)
            if !contacts.isEmpty {
                // Combat_HitApply reads the prior origin with an unwritten
                // prevTip. The contact calculation only changes a local copy.
                var push: Point
                switch attack {
                case .stomp: push = .zero
                case .kick: push = [line.vector.x, 0, line.vector.z]
                default: push = line.start &+ line.vector &- old.origin
                }
                let length = CombatRoot.q12(Self.square(push.x) + Self.square(push.y) + Self.square(push.z))
                if length >= 64 { push = (push &* (4096 * 4096 / length)) &>> 12 }
                push = (push &* shock) &>> 12
                hits.append(Impact(sample: step, contacts: contacts, impulse: Self.world(push)))
                if stopOnHit { break }
            }
        }
        return hits
    }

    private static func q(_ n: Float) -> Int { Int((n * 4096).rounded()) }
    private static func world(_ p: Point) -> SIMD3<Float> {
        SIMD3(Float(p.x), -Float(p.y), -Float(p.z)) / 4096
    }
    private static func square(_ n: Int) -> Int { (n*n) >> 12 }

    private struct Candidate {
        let index: Int
        let top, middle: Point
        let bottom, half, radius: Int
    }

    private static func visibleTargets(from player: SIMD3<Float>, trace: CombatTrace) -> [Candidate] {
        let eye = Point(q(player.x), q(-player.y), q(-player.z))
        var lastEnd = eye
        var result: [Candidate] = []
        for (index, body) in trace.bodies.enumerated() {
            guard let body else { continue }
            let top = Point(q(body.center.x), q(-body.top), q(-body.center.z))
            let radius = q(body.radius), bottom = q(-body.bottom)
            let distanceSquared = square(top.x - eye.x) + square(top.z - eye.z)
            guard Int(sqrt(Double(distanceSquared) * 4096)) <= 3 * 4096 else { continue }

            // Combat_MeleeHitCheck reuses the previous candidate's
            // endpoint for the angle. Every ray still starts at Harry.
            let yaw = CombatAngles.angle(top.x - lastEnd.x, top.z - lastEnd.z)
            lastEnd = top &- Point((radius * CombatAngles.sine(yaw)) >> 12, 0,
                                   (radius * CombatAngles.sine(yaw+1024)) >> 12)
            if var ray = CombatRay(from: world(eye), along: world(lastEnd &- eye)) {
                trace.collision.traceStreet(&ray)
                if ray.hit != nil { continue }
            }
            // Average the local box extents before adding world height.
            let baseY = q(-body.baseY)
            var middle = top
            middle.y = baseY + (top.y + bottom - 2*baseY) / 2
            result.append(Candidate(index: index, top: top, middle: middle, bottom: bottom,
                                    half: max(0,(bottom-top.y)/2), radius: radius))
        }
        return result
    }

    private struct HitLine {
        let start, vector, lower, upper: Point
        let sine, cosine: Int

        private static func local(_ v: Point, _ s: Int, _ c: Int) -> Point {
            [((v.x*c) >> 12) - ((v.z*s) >> 12), v.y, ((v.x*s) >> 12) + ((v.z*c) >> 12)]
        }

        init(origin: Point, angles: CombatAngles, attack: Attack) {
            let axis = angles.direction
            let limits = attack.limits
            start = origin &+ ((axis &* limits.min) &>> 12)
            vector = (axis &* limits.length) &>> 12
            sine = CombatAngles.sine(angles.yaw)
            cosine = CombatAngles.sine(angles.yaw + 1024)
            let end = Self.local(vector, sine, cosine)
            let size = limits.size
            var lo = Point.zero, hi = Point.zero
            for i in 0..<3 {
                let padding = abs(end[i]) < size[i] ? size[i] >> 1 : 0
                lo[i] = min(0,end[i]) - padding
                hi[i] = max(0,end[i]) + padding
            }
            lower = lo
            upper = hi
        }

        func overlaps(_ center: Point, bottom: Int, radius: Int) -> Bool {
            guard bottom >= start.y + lower.y, center.y <= start.y + upper.y else { return false }
            let p = Self.local(center &- start, sine, cosine)
            let x = max(0, lower.x - p.x, p.x - upper.x)
            let z = max(0, lower.z - p.z, p.z - upper.z)
            if x == 0 || z == 0 { return x + z <= radius }
            return square(x) + square(z) <= square(radius)
        }

        func contacts(_ candidates: [Candidate]) -> [Contact] {
            var point = vector
            var result: [Contact] = []
            for target in candidates {
                guard overlaps(target.top, bottom: target.bottom, radius: target.radius) else { continue }
                // The original reapplies this conversion for each victim.
                point = start &+ (point &- point / 4)
                let offset = Self.clamp(point &- target.middle, radius: target.radius, half: target.half)
                result.append(Contact(index: target.index, point: world(target.middle &+ offset)))
            }
            return result
        }

        // At most two passes. Radial clipping scales Y too. Vertical
        // clipping pins Y and scales only the remaining coordinates.
        private static func clamp(_ delta: Point, radius: Int, half: Int) -> Point {
            var p = delta
            let span = CombatRoot.q12(square(p.x) + square(p.z))
            if span > radius { p = (p &* (radius * 4096 / span)) &>> 12 }
            if abs(p.y) > half {
                let y = p.y.signum() * half
                let factor = y * 4096 / p.y
                p = (p &* factor) &>> 12
                p.y = y
            }
            return p
        }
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

    func direction(radius: Int = 0, ring: Int = 0) -> SIMD3<Float> {
        directionQ12(radius: radius, ring: ring).rendered
    }

    func directionQ12(radius: Int, ring: Int) -> SIMD3<Int> {
        let h = yaw + ((radius * CombatAngles.sine(ring)) >> 12)
        let v = pitch + ((radius * CombatAngles.sine(ring + 1024)) >> 12)
        return CombatAngles(yaw: h, pitch: v).direction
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

/// Player and target positions used by Combat_AttackUpdate before the enemy
/// slots advance. This is the distance between actors, separate from the ray.
struct ShotTarget {
    let squared: Int
    let fallen: Bool

    init(deltaQ12 d: SIMD3<Int>, fallen: Bool = false) {
        squared = ((d.x * d.x) >> 12) + ((d.y * d.y) >> 12) + ((d.z * d.z) >> 12)
        self.fallen = fallen
    }

    init(from start: SIMD3<Float>, to end: SIMD3<Float>, fallen: Bool) {
        let a = SIMD3<Int>((start * 4096).rounded(.toNearestOrAwayFromZero))
        let b = SIMD3<Int>((end * 4096).rounded(.toNearestOrAwayFromZero))
        self.init(deltaQ12: a &- b, fallen: fallen)
    }
}

struct ShotContact {
    let index: Int
    let point: SIMD3<Float>
    let damage: Int
    let impulse: SIMD3<Float>
}

extension GunAttack {
    func spreadRadius(aimTime: Int, target: ShotTarget?, dark: Bool = false) -> Int {
        // field_104 in [0.5, 2] seconds scales the row's inaccuracy by 1.75...0.25.
        let elapsed = min(8192, max(2048, aimTime))
        let factor = 7168 + (((elapsed - 2048) * 4096 / 6144 * -6144) >> 12)
        var radius = min(170, (factor * inaccuracy) >> 12)
        if dark && radius < 170 { radius = (radius + 170) / 2 }
        guard let target else { return radius }
        if target.fallen {
            let squared = max(0, target.squared - 2048)
            if squared < 16 * 4096 { radius = (radius * (squared >> 4)) >> 12 }
        }
        if dark { return radius }
        let distance = CombatRoot.q12(target.squared)
        if distance <= 2 * 4096 { return 0 }
        return distance <= range * 4096 / 3 ? radius - radius / 2 : radius
    }
}

extension CombatRandom {
    // Combat_HitApply 1264–1292. Green adds a random Q12 amount
    // before the common damage roll. Keep the fractional HP until then.
    private mutating func blasterDamage(_ base: Int, color: BlasterColor) -> Int {
        let amount = base * 4096
        let scaled = switch color {
        case .red: amount
        case .yellow: amount * 3
        case .green: (amount + randomQ12(.blaster) * 50) * 5
        }
        let variance = (18432 - randomQ12(.damage)) / 4
        return (scaled * variance) >> 12
    }

    mutating func fire(weapon: Weapon, ray: GunRay, aimTime: Int, target: ShotTarget?,
                       trace: CombatTrace, dark: Bool = false, blaster: BlasterColor = .red,
                       onImpact: (Int, SIMD3<Float>, inout CombatRandom) -> Void = { _,_,_ in })
        -> [ShotContact] {
        guard let gun = weapon.gun else { return [] }
        let error: Int
        if gun.pellets == 1 {
            let spread = gun.spreadRadius(aimTime: aimTime, target: target, dark: dark)
            error = (spread * randomQ12(.spread)) >> 12
        } else {
            error = gun.inaccuracy
        }
        var hits: [ShotContact] = []
        for pellet in 0..<gun.pellets {
            let radius = (error * randomQ12(.radius)) >> 12
            let angle = pellet * gun.step * gun.ring + ((gun.ring * (randomQ12(.angle) - 2048)) >> 12)
            let direction = ray.directionQ12(radius: radius, ring: angle)
            let delta = direction.rendered * Float(gun.range)
            if let hit = trace.first(from: ray.origin, along: delta) {
                // Combat_HitApply clears all shotgun push components. For the
                // rifle, apply shock to the unit vector before converting axes.
                let push = weapon == .shotgun ? SIMD3<Int>.zero : (direction &* gun.shock) &>> 12
                let damage = weapon == .blaster ? blasterDamage(gun.damage, color: blaster) : damageQ12(gun.damage)
                hits.append(ShotContact(index: hit.index, point: hit.point, damage: damage,
                                        impulse: push.rendered))
                // Combat_HitApply spawns particles before the next pellet draws its radius.
                onImpact(hit.index, hit.point, &self)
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
    var inner: BodyVolume?

    var outer: BodyVolume {
        BodyVolume(center: [point.x,0,point.y], bottom: bottom, top: top, radius: radius)
    }

    static func harry(_ position: SIMD3<Float>, box: SIMD2<Int> = .zero) -> Self {
        Self(point: [position.x, position.z], bottom: position.y, top: position.y + 6553.0/4096,
             radius: 1228.0/4096, inner: .harry(position, box: box))
    }

    static func harry(_ position: SIMD3<Float>, pinned body: PlayerPin.Body) -> Self {
        let point = SIMD2(position.x + GroanerMovement.metres(body.offset.x),
                          position.z - GroanerMovement.metres(body.offset.y))
        return Self(point: point, bottom: position.y,
                    top: position.y + 6553.0/4096, radius: GroanerMovement.metres(body.outer),
                    inner: .harry(position, radius: body.inner))
    }
}

extension ActorCylinder {
    init(position: SIMD3<Float>, yaw: Int, shape: EnemyShape) {
        let offset = GroanerMovement.rotate(shape.cylinder, by: yaw)
        self.init(point: [position.x + offset.x, position.z + offset.y],
                  bottom: position.y + shape.floor, top: position.y + shape.top, radius: shape.outerRadius,
                  inner: BodyVolume(position: position, yaw: yaw, shape: shape))
    }
}

struct CombatRig: Sendable {
    typealias Grip = (hand: SIMD3<Float>, tip: SIMD3<Float>)
    let assets: CombatAssets?
    let cylinder: @Sendable (Groaner) -> ActorCylinder
    let body: @Sendable (Groaner) -> BodyVolume
    let restingFoot: @Sendable (TownPlayer, Weapon) -> SIMD3<Float>
    private let footLine: @Sendable (TownPlayer, PoseSample, Weapon?) -> MeleeLine
    let grip: @Sendable (TownPlayer, Weapon, PoseSample?, Float, Float, Int?) -> Grip

    func foot(_ player: TownPlayer, _ sample: PoseSample, weapon: Weapon? = nil) -> MeleeLine {
        footLine(player, sample, weapon)
    }

    init(body: @escaping @Sendable (Groaner) -> BodyVolume,
         foot: @escaping @Sendable (TownPlayer, PoseSample) -> MeleeLine,
         grip: @escaping @Sendable (TownPlayer, Weapon, PoseSample?, Float, Float, Int?) -> Grip) {
        assets = nil
        cylinder = { dog in
            ActorCylinder(point: dog.point, bottom: dog.position.y, top: dog.position.y + 0.8, radius: 0.14, inner: body(dog))
        }
        footLine = { player, sample, _ in foot(player, sample) }
        restingFoot = { player, _ in foot(player, player.sample).hand }
        self.body = body
        self.grip = grip
    }

    init(_ assets: CombatAssets) {
        self.assets = assets
        cylinder = { dog in
            let shape = assets.dogCollision.shape(dog.playback.rows)
            return ActorCylinder(position: dog.position, yaw: dog.movement.yaw, shape: shape)
        }
        body = { BodyVolume($0, shapes: assets.dogCollision) }
        restingFoot = { player, weapon in
            assets.footStrike(player.sample, position: player.position, heading: player.yaw, weapon: weapon).foot
        }
        footLine = { player, sample, weapon in
            let strike = assets.footStrike(sample, position: player.position, heading: player.yaw, weapon: weapon)
            return MeleeLine(hand: strike.foot, direction: simd_normalize(strike.toe - strike.foot))
        }
        grip = { player, weapon, sample, pitch, twist, reach in
            assets[weapon].anchors(hero: assets.hero, locomotion: player.sample, upper: sample,
                                   position: player.position, heading: player.yaw, pitch: pitch, yaw: twist, reach: reach)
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
    var player: ActorCylinder?

    private func first(from: SIMD3<Float>, along delta: SIMD3<Float>, outer: Bool) -> CombatRay.Object? {
        guard var ray = CombatRay(from: from, along: delta) else { return nil }
        collision.traceStreet(&ray, ignoringFloors: outer)
        for (i, actor) in actors.enumerated() {
            ray.test(outer ? actor.outer : actor.inner ?? actor.outer, index: i)
        }
        if let player { ray.test(outer ? player.outer : player.inner ?? player.outer, index: actors.count) }
        return ray.hit?.object
    }

    // Los_NpcToPlayerHitCheck probes 409 Q12 units above the floor.
    func wallToPlayer(_ offset: SIMD2<Float>) -> Bool {
        let ray = SIMD3(offset.x, 409.0 / 4096, offset.y)
        if case .street = first(from: origin, along: ray, outer: true) { return true }
        return false
    }

    // func_8006FD90 starts at box.offsetY. Preserve the subtraction
    // of the NPC offset in the original vertical delta, including sign.
    func sightBlocked(to player: SIMD3<Float>, eyeHeight: Float) -> Bool {
        let from = origin + SIMD3(0,eyeHeight,0)
        var delta = player - origin
        delta.y += 4505.0 / 4096 + eyeHeight
        if case .street = first(from: from, along: delta, outer: false) { return true }
        return false
    }

    private func step(_ angle: Int, _ distance: Int) -> SIMD2<Int> {
        GroanerMovement.offset(distance, along: angle)
    }

    private func blocked(_ step: SIMD2<Int>) -> Bool {
        let ray = SIMD3<Float>(Float(step.x), 0, -Float(step.y)) / 4096
        return first(from: origin, along: ray, outer: true) != nil
    }

    // Los_CharaToCharaDistCheck returns false if an actor is first.
    func wall(yaw: Int, distance: Int) -> Bool {
        let move = step(yaw,distance)
        let ray = SIMD3<Float>(Float(move.x),0,-Float(move.y)) / 4096
        if case .street = first(from: origin, along: ray, outer: true) { return true }
        return false
    }

    func blocked(yaw: Int, distance: Int) -> Bool {
        blocked(step(yaw, distance))
    }

    // Los_CharaHeadingAngleGet with a full turn. Compare the squared Q6
    // distance from each free endpoint to the remembered player position.
    func heading(to offset: SIMD2<Float>, distance: Int, approach: Bool, random: inout CombatRandom) -> Int? {
        let x = Int((offset.x * 4096).rounded()), z = Int((-offset.y * 4096).rounded())
        var best: Int?
        var score = approach ? Int.max : 0
        for sector in 0..<12 {
            let angle = ((sector * 30 + random.rand16(.steering) % 30) * 4096) / 360
            let end = step(angle, distance)
            guard !blocked(end) else { continue }
            let dx = (x - end.x) >> 6, dz = (z - end.y) >> 6
            let d = dx * dx + dz * dz
            if approach ? d < score : d > score {
                score = d
                best = GroanerMovement.signed(angle)
            }
        }
        return best
    }

    // func_8006F99C uses a signed short for the exponentially wider probes.
    // Always consume all 15 draws, even when the first ray is clear.
    func fallback(yaw base: Int, distance: Int, random: inout CombatRandom) -> Int? {
        var best = -1
        for i in 0..<15 {
            let jitter = random.rand16(.steering) & 63
            let span = (256 << ((i + 1) / 2)) + jitter
            let delta = i == 0 ? jitter - 32 : Int(Int16(truncatingIfNeeded: i.isMultiple(of: 2) ? -span : span))
            if best != -1 && abs(best) < abs(delta) { continue }
            if !blocked(step(base + delta, distance)) { best = delta }
        }
        return best == -1 ? nil : GroanerMovement.signed(base + best)
    }
}

/// Ray_GeomAndCharaTraceGet. A single query ranks street and actor
/// contacts by planar distance in Q8. World axes here match the disc.
struct CombatRay {
    enum Object: Equatable {
        case street(chunk: Int, shape: Int)
        case actor(Int)
    }

    struct Hit {
        let object: Object
        let distance: Int
        let point: SIMD3<Float>
        let height, material: Int
        let normal: SIMD2<Int>
    }

    let from, delta: SIMD3<Int>
    private let length, dx, dz: Int
    private(set) var hit: Hit?

    private static func q8(_ value: Float) -> Int { Int((value * 4096).rounded()) >> 4 }

    static func position(_ p: SIMD3<Float>) -> SIMD3<Int> {
        [q8(p.x), q8(-p.y), q8(-p.z)]
    }

    init?(from start: SIMD3<Float>, along offset: SIMD3<Float>) {
        from = Self.position(start)
        delta = Self.position(offset)
        // Host integer root in place of the SDK SquareRoot0 lookup.
        length = Int(sqrt(Double(delta.x * delta.x + delta.z * delta.z)))
        guard length > 0 else { return nil }
        dx = delta.x * 4096 / length
        dz = delta.z * 4096 / length
    }

    private func project(_ p: SIMD3<Int>) -> (along: Int, side: Int) {
        let x = p.x - from.x, z = p.z - from.z
        // gpu.h negates the packed word for R13/R21. A nonzero
        // low half borrows one from the high half.
        let crossX = -dz - (dx == 0 ? 0 : 1)
        return ((x * dx + z * dz) >> 12, (x * crossX + z * dx) >> 12)
    }

    private func sample(_ alpha: Int) -> SIMD3<Int> {
        from &+ ((delta &* alpha) &>> 12)
    }

    private var nearest: Int { hit?.distance ?? Int(Int16.max) }

    private mutating func record(_ object: Object, _ distance: Int, _ point: SIMD3<Int>,
                                 height: Int = 0, material: Int = 0, normal: SIMD2<Int> = .zero) {
        hit = Hit(object: object, distance: distance,
                  point: SIMD3(Float(point.x), -Float(point.y), -Float(point.z)) / 256,
                  height: height, material: material, normal: normal)
    }

    // Split edges use opposite sign bits, so a vertex exactly on
    // the ray belongs to only one side. Interpolate from vertex 1.
    mutating func test(start: SIMD3<Int>, end: SIMD3<Int>, radius: Int, object: Object,
                       surfaceSides: Int = 0, split: IPDRayGrid.Split? = nil, material: Int = 1) {
        let low = max(from.y, from.y + delta.y)
        if radius > 0 {
            guard low > start.y else { return }
            let p = project(start)
            guard p.along >= 0, p.along < length + radius, abs(p.side) < radius else { return }
            let distance = p.along - Int(sqrt(Double(radius * radius - p.side * p.side)))
            guard distance <= length, distance < nearest else { return }
            let contact = sample(distance * 4096 / length)
            if contact.y >= start.y {
                record(object, distance, contact, height: start.y, material: material,
                       normal: [contact.x - start.x, contact.z - start.z])
            }
            return
        }

        guard low >= min(start.y,end.y) else { return }
        let a = project(end), b = project(start)
        guard (a.side < 0) != (b.side < 0) else { return }
        if surfaceSides != 0 {
            // func_8006E78C, GTE NCLIP with a zero first vertex.
            let side = a.along * b.side - a.side * b.along >= 0 ? 1 : 2
            guard surfaceSides & side == 0 else { return }
        }
        let t = a.side * 4096 / (a.side - b.side)
        let distance = a.along + (((b.along - a.along) * t) >> 12)
        guard distance >= 0, distance <= length, distance < nearest else { return }
        var point = end &+ (((start &- end) &* t) &>> 12)
        let y = from.y + delta.y * distance / length
        guard y >= point.y else { return }
        let height = point.y
        point.y = y
        // The ray reports the interpolated top of the edge as well as
        // the point struck. Only two-sided edges flip their normal.
        let axis = split?.axis ?? SIMD2(start.x - end.x, start.z - end.z)
        let twoSided = split.map { $0.left != 255 && $0.right != 255 } ?? true
        let normal = twoSided && b.side > a.side ? SIMD2(-axis.y,axis.x) : SIMD2(axis.y,-axis.x)
        record(object, distance, point, height: height, material: material, normal: normal)
    }

    // Collision_HitAlphaGet measures distance to a finite segment.
    // Tangency is excluded, and starting inside clamps entry to zero.
    mutating func test(_ body: BodyVolume, index: Int) {
        let center = Self.position(body.center)
        let radius = Self.q8(body.radius)
        let high = Self.q8(-body.top), low = Self.q8(-body.bottom)
        let end = from &+ delta
        guard max(from.y,end.y) >= high, min(from.y,end.y) <= low,
              center.x + radius >= min(from.x,end.x), center.x - radius <= max(from.x,end.x),
              center.z + radius >= min(from.z,end.z), center.z - radius <= max(from.z,end.z) else { return }
        let p = project(center)
        let beyond = max(0, -p.along, p.along - length)
        let chord = radius * radius - p.side * p.side
        guard radius > 0, beyond * beyond < chord else { return }
        let entry = p.along - Int(sqrt(Double(chord)))
        let alpha = max(0, min(4096, entry * 4096 / length))
        let distance = (length * alpha) >> 12
        guard distance < nearest else { return }
        var point = sample(alpha)
        if point.y < high || point.y > low {
            // func_8006EEB8 changes the contact point for a cap but
            // keeps the side-entry distance for the nearest-hit test.
            guard delta.y != 0 else { return }
            let y = point.y < high ? high : low
            let cap = (y - from.y) * 4096 / delta.y
            guard cap <= 4096 else { return }
            point = sample(cap)
            point.y = y
            let x = center.x - point.x, z = center.z - point.z
            guard x*x + z*z < radius*radius else { return }
        }
        record(.actor(index), distance, point)
    }
}
