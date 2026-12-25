import Foundation
import SHCore
import SH1Assets
import simd

/// Continuous approximation for foot and bite contacts.
struct MeleeLine: Sendable {
    let hand, direction: SIMD3<Float>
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

    /// Combat_AttackUpdate splits the movement since the last check into this many samples.
    static let steps = 4

    private var previous: Pose?
    private(set) var finished = false

    mutating func advance(
        _ attack: Attack, offset: Int, player: SIMD3<Float>,
        hand: SIMD3<Float>, tip: SIMD3<Float>, trace: CombatTrace
    ) -> Impact? {
        advance(
            attack, offset: offset, eye: player + [0, 6553.0 / 4096, 0],
            current: Pose(hand: hand, tip: tip), trace: trace)
    }

    mutating func finish(
        _ attack: Attack, offset: Int, player: SIMD3<Float>, line: MeleeLine,
        trace: CombatTrace
    ) -> Impact? {
        let v = line.direction
        return advance(
            attack, offset: offset, eye: player + [0, 6553.0 / 4096, 0],
            current: Pose(origin: line.hand, angles: CombatAngles([Self.q(v.x), Self.q(-v.y), Self.q(-v.z)])),
            trace: trace)
    }

    mutating func strike(
        _ attack: Attack, offset: Int, origin: SIMD3<Int>, angles: CombatAngles,
        eye: SIMD3<Float>, target: BodyVolume, collision: TownCollision
    ) -> Impact? {
        let current = Pose(origin: Self.world(origin), angles: angles)
        return advance(
            attack, offset: offset, eye: eye, current: current,
            trace: CombatTrace(bodies: [target], collision: collision))
    }

    mutating func bite(
        key: Int, mouth: SIMD3<Float>, yaw: Int, eye: SIMD3<Float>, player: SIMD3<Float>,
        collision: TownCollision, volume: BodyVolume? = nil
    ) -> Impact? {
        guard (222...223).contains(key) else { return nil }
        let target = volume ?? BodyVolume.harry(player)
        let origin = Pose(origin: mouth, angles: CombatAngles(yaw: yaw, pitch: 1024))
        return advance(
            .bite, offset: key - 214, eye: eye, current: origin,
            trace: CombatTrace(bodies: [target], collision: collision))
    }

    private mutating func advance(
        _ attack: Attack, offset: Int, eye: SIMD3<Float>,
        current: Pose, trace: CombatTrace
    ) -> Impact? {
        guard !finished, offset >= attack.window.lowerBound else { return nil }

        // The time is clamped to the end of the window, and one last check follows.
        // An attack that starts beyond the end gets that check too.
        if offset >= attack.window.upperBound { finished = true }
        let hit = sweep(attack, eye: eye, current: current, trace: trace, shock: attack.shock, stopOnHit: true).first
        if hit != nil { finished = true }
        return hit
    }

    mutating func slash(
        _ attack: Attack, shock: Int, player: SIMD3<Float>, hand: SIMD3<Float>,
        tip: SIMD3<Float>, trace: CombatTrace
    ) -> [Impact] {
        sweep(
            attack, eye: player + [0, 6553.0 / 4096, 0], current: Pose(hand: hand, tip: tip),
            trace: trace, shock: shock, stopOnHit: false)
    }

    mutating func slash(
        _ attack: Attack, origin: SIMD3<Int>, angles: CombatAngles, eye: SIMD3<Float>,
        target: BodyVolume?, collision: TownCollision
    ) -> [Impact] {
        sweep(
            attack, eye: eye, current: Pose(origin: Self.world(origin), angles: angles),
            trace: CombatTrace(bodies: [target], collision: collision), shock: attack.shock, stopOnHit: false)
    }

    private mutating func sweep(
        _ attack: Attack, eye: SIMD3<Float>, current: Pose, trace: CombatTrace,
        shock: Int, stopOnHit: Bool
    ) -> [Impact] {
        let old = previous ?? current
        previous = current
        // Geometry and slot order are constant across all four tests.
        let candidates = Self.visibleTargets(from: eye, trace: trace)
        guard !candidates.isEmpty else { return [] }
        var hits = [Impact]()
        for step in 1...Self.steps {
            // C division truncates toward zero even for negative coordinates.
            let origin = ((current.origin &* step) &+ (old.origin &* (Self.steps - step))) / Self.steps
            let direction = ((current.direction &* step) &+ (old.direction &* (Self.steps - step))) / Self.steps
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
    private static func square(_ n: Int) -> Int { (n * n) >> 12 }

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
            lastEnd =
                top
                &- Point(
                    (radius * CombatAngles.sine(yaw)) >> 12, 0,
                    (radius * CombatAngles.sine(yaw + 1024)) >> 12)
            if var ray = CombatRay(from: world(eye), along: world(lastEnd &- eye)) {
                trace.collision.traceStreet(&ray)
                if ray.hit != nil { continue }
            }
            // Average the local box extents before adding world height.
            let baseY = q(-body.baseY)
            var middle = top
            middle.y = baseY + (top.y + bottom - 2 * baseY) / 2
            result.append(
                Candidate(
                    index: index, top: top, middle: middle, bottom: bottom,
                    half: max(0, (bottom - top.y) / 2), radius: radius))
        }
        return result
    }

    private struct HitLine {
        let start, vector, lower, upper: Point
        let sine, cosine: Int

        private static func local(_ v: Point, _ s: Int, _ c: Int) -> Point {
            [((v.x * c) >> 12) - ((v.z * s) >> 12), v.y, ((v.x * s) >> 12) + ((v.z * c) >> 12)]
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
                lo[i] = min(0, end[i]) - padding
                hi[i] = max(0, end[i]) + padding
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
