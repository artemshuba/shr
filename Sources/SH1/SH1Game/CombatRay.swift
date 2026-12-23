import Foundation
import SHCore
import SH1Assets
import simd

/// Alternate ray queries in collision/los.c. Steering rays reject characters
/// and walls. A character in front of a wall counts as clear for an NPC's
/// player check. All projection and distance comparisons use PS1 Z here.
struct PursuitTrace: PursuitProbe {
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
    // With the flashlight on the ray runs level with the top of Harry's head.
    func sightBlocked(to player: SIMD3<Float>, eyeHeight: Float, light: EnemyLight = .day) -> Bool {
        var from = origin + SIMD3(0, eyeHeight, 0)
        var delta = player - origin
        delta.y += 4505.0 / 4096 + eyeHeight
        if light == .lamp {
            from.y = player.y + 6553.0 / 4096
            delta.y = 0
        }

        if case .street = first(from: from, along: delta, outer: false) { return true }
        return false
    }

    func wall(before player: SIMD2<Int>) -> Bool {
        wallToPlayer(SIMD2(Float(player.x), -Float(player.y)) / 4096)
    }

    func blocked(_ step: SIMD2<Int>) -> Bool {
        let ray = SIMD3<Float>(Float(step.x), 0, -Float(step.y)) / 4096
        return first(from: origin, along: ray, outer: true) != nil
    }

    // Los_CharaToCharaDistCheck returns false if an actor is first.
    func wall(yaw: Int, distance: Int) -> Bool {
        let move = GroanerMovement.offset(distance, along: yaw)
        let ray = SIMD3<Float>(Float(move.x), 0, -Float(move.y)) / 4096
        if case .street = first(from: origin, along: ray, outer: true) { return true }
        return false
    }

    func heading(to offset: SIMD2<Float>, distance: Int, approach: Bool, random: inout CombatRandom) -> Int? {
        let native = SIMD2(Int((offset.x * 4096).rounded()), Int((-offset.y * 4096).rounded()))
        return heading(toward: native, distance: distance, approach: approach, random: &random)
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

    private mutating func record(
        _ object: Object, _ distance: Int, _ point: SIMD3<Int>,
        height: Int = 0, material: Int = 0, normal: SIMD2<Int> = .zero
    ) {
        hit = Hit(
            object: object, distance: distance,
            point: SIMD3(Float(point.x), -Float(point.y), -Float(point.z)) / 256,
            height: height, material: material, normal: normal)
    }

    // Split edges use opposite sign bits, so a vertex exactly on
    // the ray belongs to only one side. Interpolate from vertex 1.
    mutating func test(
        start: SIMD3<Int>, end: SIMD3<Int>, radius: Int, object: Object,
        surfaceSides: Int = 0, split: IPDRayGrid.Split? = nil, material: Int = 1
    ) {
        let low = max(from.y, from.y + delta.y)
        if radius > 0 {
            guard low > start.y else { return }
            let p = project(start)
            guard p.along >= 0, p.along < length + radius, abs(p.side) < radius else { return }
            let distance = p.along - Int(sqrt(Double(radius * radius - p.side * p.side)))
            guard distance <= length, distance < nearest else { return }
            let contact = sample(distance * 4096 / length)
            if contact.y >= start.y {
                record(
                    object, distance, contact, height: start.y, material: material,
                    normal: [contact.x - start.x, contact.z - start.z])
            }
            return
        }

        guard low >= min(start.y, end.y) else { return }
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
        let normal = twoSided && b.side > a.side ? SIMD2(-axis.y, axis.x) : SIMD2(axis.y, -axis.x)
        record(object, distance, point, height: height, material: material, normal: normal)
    }

    // Collision_HitAlphaGet measures distance to a finite segment.
    // Tangency is excluded. Starting inside gives zero unless a very
    // short ray overflows the 16-bit fraction.
    mutating func test(_ body: BodyVolume, index: Int) {
        let center = Self.position(body.center)
        let radius = Self.q8(body.radius)
        let high = Self.q8(-body.top), low = Self.q8(-body.bottom)
        let end = from &+ delta
        guard max(from.y, end.y) >= high, min(from.y, end.y) <= low,
            center.x + radius >= min(from.x, end.x), center.x - radius <= max(from.x, end.x),
            center.z + radius >= min(from.z, end.z), center.z - radius <= max(from.z, end.z)
        else { return }
        let p = project(center)
        let beyond = max(0, -p.along, p.along - length)
        let chord = radius * radius - p.side * p.side
        guard radius > 0, beyond * beyond < chord else { return }
        let entry = p.along - Int(sqrt(Double(chord)))
        let alpha = HitFraction.along(entry: entry, length: length)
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
            guard x * x + z * z < radius * radius else { return }
        }
        record(.actor(index), distance, point)
    }
}
