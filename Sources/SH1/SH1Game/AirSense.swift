import SH1Assets

/// What a bird perceives. Sight, proximity and sound are distinct flags.
/// A lost sight ray preserves the last observed head before the other
/// signals have a chance to move the remembered point.
struct AirSense: Sendable {
    typealias Vector = SIMD3<Int>

    /// properties_D14: how far the bird sees, and how far to either side of its head. Q12.
    private struct Sight {
        let range, angle: Int

        init(_ light: EnemyLight, flying: Bool) {
            switch light {
            case .day where flying: (range, angle) = (40960, 682)
            case .day: (range, angle) = (32768, 853)
            case .dark: (range, angle) = (8192, 1024)
            case .lamp: (range, angle) = (61440, 1024)
            }
        }
    }

    var head: Vector
    var visible = false, nearby = false, audible = false
    var distance = 0, threat = 0, bearing = 0
    var detected: Bool { visible || nearby || audible }

    mutating func update(
        field: AirField, at p: Vector, movement: AirMovement, top: Int, control: AirControl,
        shape: AirFrames.Shape, motion: AirScreamerMotion, mode: Int, alert: Bool
    ) {
        let delta = field.player &- p
        let bearing = AirField.angle(delta)
        let relative = AimOffset.wrap(bearing - movement.yaw - movement.bend)
        let flight = shape == .gliding
        let eye = p &+ [0, top, 0]
        let target = field.player &- [0, 6553, 0]
        let range = AirField.length(delta)
        let sight = Sight(field.light, flying: flight)
        visible =
            abs(relative) <= sight.angle && range <= sight.range
            && field.ray(eye, target &- eye, actors: false) == nil
        if visible { head = target }
        distance = AirField.length(head &- p)
        self.bearing = AirField.angle(head &- p)

        let viewAngle = abs(AimOffset.wrap(AirField.angle(p &- field.player) - field.yaw))
        threat = max(0, ((max(0, 32768 - range) >> 3) - viewAngle) * 4)
        threat += field.aiming ? min(8192, field.aimTime) + (field.targeted ? 4096 : 0) : 2048

        let bonus = (field.difficulty.rawValue + 1) * 2048
        let index = (alert ? [1, 2, 2, 1, 2, 0] : [1, 2, 0, 0, 2, 2])[mode]
        let radius =
            [4096, 6144, 8192][index] + bonus + (control == .alertGround || control == .feeding ? 4096 : 0)
        let close = delta &- AirField.offset([3072, 4096, 5120][index], movement.yaw)
        nearby = AirField.squared(close) <= (AirField.square(radius) * threat) >> 12

        let listening = shape == .hovering || flight ? 2 : (motion == .biteStart || motion == .biteEnd ? 0 : 1)
        let gain = (listening == 2 ? 8192 : 12288) + bonus
        let sound = delta &- AirField.offset([0, 4096, 6144][listening], movement.yaw)
        let noise = field.noise << 8
        audible = AirField.squared(sound) <= AirField.square((gain * noise) >> 12)
        if !visible && (audible || nearby) {
            head = p &+ AirField.offset(audible ? noise : max(6144, threat), bearing)
            head.y = field.player.y - 4505
        }
    }
}

struct AirRoute {
    typealias Vector = SIMD3<Int>
    let field: AirField
    let position: Vector
    let yaw: Int
    let top: Int
    let shape: AirFrames.Shape

    struct Probe {
        let position: Vector
        let clear: Bool
    }

    /// sharedFunc_800D4AEC copies the endpoint before two work-buffer
    /// height writes. Those writes still consume the original RNG draws.
    func probe(_ destination: Vector, save: Bool, random: inout CombatRandom) -> Probe {
        var offset = destination &- position
        if shape == .standing { offset.y = 0 }
        let hit = field.ray(position, offset, actors: true)
        var endpoint = hit.map { CombatSpace.native($0.point) } ?? (position &+ offset)
        let segment = endpoint &- position
        let ceiling = field.ceilings.query(position, segment)
        let distance = hit.map { $0.distance << 4 } ?? AirField.length(segment)
        var obstacle = hit.map { $0.height << 4 }
        if endpoint.y + top < ceiling.height {
            if offset.y < 0 && ceiling.height < position.y + top {
                endpoint.y = ceiling.height - top
            } else if ceiling.distance < distance {
                let fraction = ceiling.distance * 4096 / max(distance, 1)
                endpoint = position &+ ((Vector(segment.x, offset.y, segment.z) &* fraction) &>> 12)
                obstacle = endpoint.y
            }
        }
        if save, let obstacle {
            _ = random.randomQ12(.steering)
            if field.lowerLimit >= obstacle { _ = random.randomQ12(.steering) }
        }
        return Probe(position: endpoint, clear: obstacle == nil)
    }

    func toward(_ target: Vector, random: inout CombatRandom) -> Probe {
        let direct = probe(target, save: true, random: &random)
        guard !direct.clear else { return direct }
        let angle = AimOffset.wrap(AirField.angle(target &- position) - yaw)
        if abs(angle) < 129,
            let near = field.ray(position, AirField.offset(8192, yaw), actors: true, includePlayer: true),
            field.lowerLimit < near.height << 4
        {
            var point = CombatSpace.native(near.point)
            point.y = (near.height << 4) - 6144
            return Probe(position: point, clear: false)
        }
        let span = AirField.length(target &- position) - AirField.length(direct.position &- position) + 32768
        var best = direct.position, score = Int.max, error = 4096
        var last = best
        for i in 0..<9 {
            let direction = yaw + angle / 2 - 1024 + i * 256
            var point = position &+ AirField.offset(32768, direction)
            point.y = target.y
            let candidate = probe(point, save: true, random: &random)
            last = candidate.position
            let length = candidate.clear ? 32768 : AirField.length(last &- position)
            let cost = ((span - length) * AirField.length(last &- target)) >> 12
            let turn = abs(AimOffset.wrap(direction - yaw))
            if cost < score || (cost == score && turn < error) {
                best = last
                score = cost
                error = turn
            }
        }
        let a = AirField.length(best &- position), b = AirField.length(best &- target)
        if a + b > 0 {
            let height = ((target.y * a) >> 12) + ((position.y * b) >> 12)
            best.y = Int(Int32(truncatingIfNeeded: height << 12)) / (a + b)
            _ = probe(last, save: true, random: &random)
        } else {
            best.y = target.y
        }
        return Probe(position: best, clear: false)
    }
}
