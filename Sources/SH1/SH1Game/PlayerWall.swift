import simd

/// Player_LowerBodyMoveStateGet casts a pair of shoulder-width probes.
/// Both must hit. The last paired distance and material survive a miss
/// so the stumble can still read them after Harry has turned away.
struct PlayerWall: Sendable {
    enum Obstacle { case clear, low, high }

    struct Contact {
        let distance, height, material, normalYaw: Int
    }

    private(set) var distance = 0
    private(set) var material = 0

    mutating func classify(_ first: Contact, _ second: Contact, y: Int, heading: Int) -> Obstacle {
        distance = (first.distance + second.distance) >> 1
        material = first.material
        let normal = ((first.normalYaw + second.normalYaw) >> 1) & 4095
        let difference = abs(normal - heading)
        guard difference > 1820 && difference < 2275 else { return .clear }
        if y - 5324 >= first.height && material != 0 && material != 12 { return .high }
        return y - 1228 >= first.height ? .low : .clear
    }

    mutating func probe(
        at position: SIMD3<Float>, heading: Int, speed: Int,
        in collision: TownCollision
    ) -> Obstacle {
        let side = GroanerMovement.offset(819, along: heading)
        let reach = GroanerMovement.offset(3072 + (speed >> 3), along: heading)
        let delta = SIMD3<Float>(Float(reach.x), Float(2457 + (speed >> 4)), -Float(reach.y)) / 4096
        func trace(_ sign: Int) -> Contact? {
            let from = position + SIMD3<Float>(Float(sign * side.y), 1638, Float(sign * side.x)) / 4096
            guard var ray = CombatRay(from: from, along: delta) else { return nil }
            collision.traceStreet(&ray)
            guard let hit = ray.hit else { return nil }
            return Contact(
                distance: hit.distance << 4, height: hit.height << 4, material: hit.material,
                normalYaw: CombatAngles.angle(hit.normal.x, hit.normal.y))
        }
        guard let a = trace(1), let b = trace(-1) else { return .clear }
        return classify(a, b, y: GroanerMovement.q(-position.y), heading: heading)
    }
}
