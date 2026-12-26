import SH1Assets

/// PS1 coordinates throughout. Position deltas and heights are Q12, cell
/// distances are Q8. +Z points forward and +Y points down.
struct CombatMove: Equatable, Sendable {
    var offset: SIMD3<Int>
    var height: Int
    var material: Int
    var slope: SIMD2<Int> = .zero
    var blocked = false
}

private typealias Pair = SIMD2<Int>

private extension Pair {
    var length: Int { CombatRoot.whole(x * x + y * y) }
    var heading: Int { CombatAngles.angle(y, x) }
    static func unit(_ heading: Int) -> Self {
        [CombatAngles.sine(heading + 1024), CombatAngles.sine(heading)]
    }

    func scaled(_ fraction: Int) -> Self { (self &* fraction) &>> 12 }

    // gte_ldR13R21 negates both packed components as one word.
    func projected(on axis: Self) -> Self {
        let lateral = -axis.y - (axis.x == 0 ? 0 : 1)
        return [(x * axis.x + y * axis.y) >> 12, (x * lateral + y * axis.x) >> 12]
    }
}

/// A cone of permitted directions. Vw_ClampAngleRange works clockwise
/// from the first constraint, so merging two obstacles is order sensitive.
private struct PushCone {
    var low, high, depth: Int

    init(normal: Pair, depth: Int) {
        low = (normal.heading - 1012) & 4095
        high = (low + 2025) & 4095
        self.depth = max(0, depth)
    }

    func narrowed(by other: Self?) -> Self {
        guard let other else { return self }
        var result = self
        let begin = (other.low - low) & 4095, end = (other.high - low) & 4095
        var span = (high - low) & 4095
        if begin <= end {
            span = min(span, end)
            result.low = (low + min(begin, span)) & 4095
        } else if end > 0 {
            span = min(span, end)
        }
        result.high = (low + span) & 4095
        result.depth = max(depth, other.depth)
        return result
    }

    private func signed(_ a: Int) -> Int { ((a + 2048) & 4095) - 2048 }

    func excludes(_ angle: Int) -> Bool {
        signed(high - angle + 1024) < 0 && signed(low - angle - 1024) > 0
    }

    // func_8006D2B4 / func_8006D600. Project the remainder from the
    // displaced point, preserving motion already inside the allowed cone.
    func resolve(_ delta: Pair, near: Self?) -> Pair {
        guard low != high else { return .zero }
        var heading = ((low + high) / 2 + (high < low ? 2048 : 0)) & 4095
        var limits = narrowed(by: near)
        if limits.low == limits.high { limits = self }
        if near != nil {
            let a = signed(limits.low - heading), b = signed(limits.high - heading)
            if a >= 0 || b <= 0 { heading = abs(a) < abs(b) ? limits.low : limits.high }
        }
        let displacement = Pair.unit(heading).scaled(min(depth + 2, 16) * 16)
        let remainder = delta &- displacement
        let direction = (remainder.heading - limits.low) & 4095
        let end = (limits.high - limits.low) & 4095
        guard direction > end else { return delta }
        let edge = Pair.unit(direction > (end + 4096) / 2 ? limits.low : limits.high)
        let projection = ((remainder.x * edge.x) >> 12) + ((remainder.y * edge.y) >> 12)
        return displacement &+ edge.scaled(max(0, projection))
    }
}

private struct CylinderBounds {
    let point: Pair
    let top, bottom, radius: Int
    let priority: CollisionPriority

    init(_ shape: ActorCylinder, moving: Bool) {
        let bias = moving ? ActorCylinder.lift : 0
        point = [GroanerMovement.q(shape.point.x) >> 4, GroanerMovement.q(-shape.point.y) >> 4]
        top = (GroanerMovement.q(-shape.top) - bias) >> 4
        bottom = (GroanerMovement.q(-shape.bottom) - bias) >> 4
        radius = GroanerMovement.q(shape.radius) >> 4
        priority = shape.priority
    }
}

private struct Sweep {
    /// CHARA_RADIUS_BUFFER, Q8(0.06). How far a body presses into one of lower priority.
    static let yieldDepth = 15

    struct Contact {
        let id, alpha, distance: Int
        let normal: Pair
        let endpoint: Bool
    }

    let from, to, delta, axis: Pair
    let distance, top, bottom, radius: Int
    let priority: CollisionPriority
    let first: Bool
    var floor: StreetFloor
    var consumed: Set<Int>
    var nearby: [Int] = []
    var wall, near, actor: PushCone?
    var hit: Contact?
    var pinned = false

    init(_ shape: CylinderBounds, from: Pair, request: Pair, previous: Sweep? = nil) {
        self.from = from
        delta = request &>> 4
        to = from &+ delta
        axis = .unit(delta.heading)
        distance = delta.length
        top = shape.top
        bottom = shape.bottom
        radius = shape.radius
        priority = shape.priority
        first = previous == nil
        floor = previous?.floor ?? StreetFloor(origin: from)
        consumed = previous?.consumed ?? []
        pinned = previous?.pinned ?? false
    }

    // Collision_HitAlphaGet. The end caps are rounded separately from
    // the interior. Exact tangency does not count as a collision.
    func entry(to offset: Pair, radius: Int) -> Int? {
        let p = offset.projected(on: axis)
        let overhang = p.x - min(max(0, p.x), distance)
        guard Pair(overhang, p.y).length < radius else { return nil }
        guard distance > 0 else { return 0 }
        let chord = CombatRoot.whole(radius * radius - p.y * p.y)
        return HitFraction.along(entry: p.x - chord, length: distance)
    }

    mutating func record(_ id: Int, alpha: Int, normal: Pair, endpoint: Bool = false) {
        let travel = (distance * alpha) >> 8
        if let hit {
            let bias = hit.endpoint == endpoint ? 0 : endpoint ? 96 : -96
            guard travel + bias < hit.distance else { return }
        }
        hit = Contact(id: id, alpha: alpha, distance: travel, normal: normal, endpoint: endpoint)
    }

    mutating func visit(_ shape: ActorCylinder, slot: Int) {
        let id = -1 - slot
        guard !consumed.contains(id) else { return }
        let other = CylinderBounds(shape, moving: false)
        let sum = radius + other.radius - (other.priority < priority ? Self.yieldDepth : 0)
        let bound = sum + distance
        let normal = from &- other.point
        guard normal.x <= bound, to.x >= other.point.x - bound,
            normal.y <= bound, to.y >= other.point.y - bound,
            top <= other.bottom, bottom >= other.top,
            let alpha = entry(to: other.point &- from, radius: sum)
        else { return }
        if alpha == 0 {
            guard first else { return }
            consumed.insert(id)
            let limit = PushCone(normal: normal, depth: sum - normal.length)
            actor = actor?.narrowed(by: limit) ?? limit
        } else if wall == nil {
            record(id, alpha: alpha, normal: normal &+ delta.scaled(alpha))
        }
    }

    mutating func push(_ id: Int, normal: Pair, depth: Int) {
        let limit = PushCone(normal: normal, depth: depth)
        if depth > 0 {
            consumed.insert(id)
            wall = wall?.narrowed(by: limit) ?? limit
        } else {
            if nearby.count < 8 { nearby.append(id) }
            near = near?.narrowed(by: limit) ?? limit
        }
    }

    // An overlap uses the full second pass. A swept impact spends only
    // the unused fraction on a tangent and marks its winning obstacle.
    mutating func resolve(_ request: Pair, vertical: Int) -> (step: Pair, residual: Pair?) {
        let alpha = floor.fraction(to: to, distance: distance, bottom: bottom, vertical: vertical)
        let adjusted = request.scaled(alpha)
        if wall != nil || actor != nil {
            var limit = wall
            if let actor {
                let obstacle = wall?.narrowed(by: near) ?? near
                if obstacle?.excludes(adjusted.heading) != true {
                    limit = wall?.narrowed(by: actor) ?? actor
                }
                limit = limit?.narrowed(by: near) ?? near
            }
            consumed.formUnion(nearby)
            return (.zero, limit?.resolve(adjusted, near: near) ?? adjusted)
        }
        guard let hit, hit.alpha <= alpha else { return (adjusted, nil) }
        consumed.insert(hit.id)
        let step = request.scaled(hit.alpha)
        let rest = adjusted &- step
        let n = hit.normal
        let small = n.x * n.x + n.y * n.y < 256
        let scaled = n &* (small ? 16 : 1)
        let length = scaled.length
        guard length > 0 else { return (step, .zero) }
        let unit = (scaled &* 4096) / length
        let along = (rest.x * unit.y - rest.y * unit.x) >> 12
        let slide = Pair(unit.y, -unit.x).scaled(along)
        func clearance(_ x: Int) -> Int { abs(x) > 1365 ? x.signum() * 16 : 0 }
        return (step &+ Pair(clearance(unit.x), clearance(unit.y)), slide)
    }
}

/// The first pass picks one floor, including its material and slope. The
/// second pass reuses that plane at its own quantized start and end.
private struct StreetFloor {
    let origin: Pair
    var y = 30 * 256
    var slope = Pair.zero
    var material = 0

    mutating func consider(_ height: Int, _ type: Int, slope: Pair = .zero) {
        guard height < y else { return }
        y = height
        material = type
        self.slope = slope
    }

    mutating func consider(_ surface: IPDRayGrid.Surface) {
        guard !surface.disabled else { return }
        let d = origin &- Pair(surface.origin.x, surface.origin.z)
        let gradient = (surface.slope &* d) &>> 12
        consider(surface.origin.y + gradient.x + gradient.y, surface.material, slope: surface.slope)
    }

    func height(at point: Pair) -> Int {
        guard material != 12, y != 30 * 256 else { return 8 * 256 }
        let gradient = (slope &* (point &- origin)) &>> 12
        return y + gradient.x + gradient.y
    }

    func fraction(to point: Pair, distance: Int, bottom: Int, vertical: Int) -> Int {
        let target = height(at: point)
        guard y != 30 * 256, bottom + vertical >= target, target != y else { return 4096 }
        let length = Pair(distance, target - bottom).length
        return length > 0 ? distance * 4096 / length : 4096
    }
}

private struct FloorCandidate {
    let surface, distance, beyond: Int

    // func_8006B7E0 favours a projected edge over a vertex within 0.025 m.
    func beats(_ old: Self?) -> Bool {
        guard let old else { return true }
        if beyond == 0 { return distance < old.distance + (old.beyond == 0 ? 0 : 6) }
        return distance < old.distance - 6 || (old.beyond > 0 && distance < old.distance + 6 && beyond < old.beyond)
    }
}

private struct SplitEdge {
    let a, b, axis, point, motion: Pair
    let y0, y1, length: Int

    func reversed() -> Self {
        Self(
            a: b, b: a, axis: .zero &- axis, point: [length - point.x, -point.y],
            motion: .zero &- motion, y0: y1, y1: y0, length: length)
    }

    func height(_ along: Int) -> Int {
        guard along > 0 else { return y0 }
        guard along < length else { return y1 }
        return y0 + (y1 - y0) * along / length
    }
}

private extension Sweep {
    mutating func visit(_ edge: SplitEdge, id: Int, gap: Int) {
        let p = edge.point, m = edge.motion
        guard p.y < 0, bottom >= min(edge.y0, edge.y1) else { return }
        let normal = Pair(edge.axis.y, -edge.axis.x)
        if first, gap < radius + 8 {
            if bottom >= edge.height(p.x) {
                let outward = p.x < 0 ? from &- edge.a : p.x > edge.length ? from &- edge.b : normal
                push(id, normal: outward, depth: radius - gap)
            }
            if gap < radius { return }
        }
        let end = p &+ m
        guard distance > 0, wall == nil, max(p.y, end.y) > -radius,
            max(p.x, end.x) > -radius, min(p.x, end.x) < radius + edge.length
        else { return }
        let alpha = p.y < -radius && m.y != 0 ? (-radius - p.y) * 4096 / m.y : 0
        let along = p.x + ((m.x * alpha) >> 12)
        if along < 0 || along > edge.length {
            let vertex = along < 0 ? edge.a : edge.b
            guard bottom > (along < 0 ? edge.y0 : edge.y1),
                let fraction = entry(to: vertex &- from, radius: radius)
            else { return }
            record(id, alpha: fraction, normal: from &- vertex &+ delta.scaled(fraction), endpoint: true)
        } else if m.y >= 0, edge.height(along) < bottom {
            record(id, alpha: alpha, normal: normal)
        }
    }

    mutating func visit(_ post: IPDRayGrid.Shape, id: Int, floorPost: inout IPDRayGrid.Shape?) {
        let center = Pair(post.start.x, post.start.z)
        let total = radius + post.radius, limit = total + 8
        let diff = from &- center, end = to &- center
        guard min(diff.x, end.x) <= limit, max(diff.x, end.x) >= -limit,
            min(diff.y, end.y) <= limit, max(diff.y, end.y) >= -limit
        else { return }
        let gap = diff.length
        if gap < post.radius {
            if first, !post.disabled, post.start.y < (floorPost?.start.y ?? Int.max) { floorPost = post }
            return
        }
        if first, gap < limit {
            if bottom >= post.start.y + gap - post.radius {
                push(id, normal: diff, depth: total - gap)
            }
            if gap < total { return }
        }
        guard distance > 0, wall == nil, bottom >= post.start.y,
            let alpha = entry(to: center &- from, radius: total)
        else { return }
        record(id, alpha: alpha, normal: diff &+ delta.scaled(alpha))
    }

    /// - Parameter staysOnFloor: Whether the edges of a missing floor hold the body, whatever their height.
    mutating func visit(_ grid: IPDRayGrid, chunk: Int, triggers: Int, sampleOnly: Bool, staysOnFloor: Bool = false) {
        guard grid.width > 0, grid.depth > 0 else { return }
        let local = from &- grid.base, target = to &- grid.base
        let size = grid.cellSize, width = size * grid.width, depth = size * grid.depth
        let x0 = min(local.x, target.x) - radius, x1 = max(local.x, target.x) + radius
        let z0 = min(local.y, target.y) - radius, z1 = max(local.y, target.y) + radius
        // Monster Cybil has a radius below zero while she slides off the horse. The source then finds no cell to look at.
        guard x0 <= width, x1 >= 0, z0 <= depth, z1 >= 0, x0 <= x1, z0 <= z1 else { return }
        let xs = (max(0, min(width - 1, x0)) / size)...(min(width - 1, x1) / size)
        let zs = (max(0, min(depth - 1, z0)) / size)...(min(depth - 1, z1) / size)
        let x = local.x / size, z = local.y / size
        let sample = first && x >= 0 && x < grid.width && z >= 0 && z < grid.depth
        var cache = [FloorCandidate?](repeating: nil, count: sample ? 4 : 0)
        var post: IPDRayGrid.Shape?
        var visited = Set<Int>()
        for row in zs {
            for column in xs {
                let cell = row * grid.width + column
                for index in grid.offsets[cell]..<grid.offsets[cell + 1] {
                    let i = grid.indices[index], id = (chunk << 8) | i
                    guard !consumed.contains(id), visited.insert(i).inserted else { continue }
                    let shape = grid.shapes[i]
                    guard triggers & (1 << shape.trigger) != 0 else { continue }
                    guard let split = shape.split else {
                        visit(shape, id: id, floorPost: &post)
                        continue
                    }
                    let a = Pair(shape.end.x, shape.end.z), b = Pair(shape.start.x, shape.start.z)
                    let p = (from &- a).projected(on: split.axis)
                    let beyond = max(0, -p.x, p.x - split.length)
                    let gap = beyond == 0 ? abs(p.y) : Pair(beyond, p.y).length
                    if sample, shape.surfaceSides != 0 {
                        let slot = grid.floors[split.left == 255 ? split.right : split.left].slot
                        let candidate = FloorCandidate(
                            surface: p.y >= 0 ? split.left : split.right,
                            distance: gap, beyond: beyond)
                        if candidate.beats(cache[slot]) { cache[slot] = candidate }
                    }
                    guard !sampleOnly, shape.surfaceSides != 3, first || distance != 0 else { continue }
                    var y0 = shape.end.y, y1 = shape.start.y
                    if staysOnFloor, split.left != 255 {
                        let side = grid.floors[split.left]
                        if side.disabled || side.material == 12 {
                            y0 -= 4096
                            y1 -= 4096
                        }
                    }
                    if staysOnFloor, split.right != 255 {
                        let side = grid.floors[split.right]
                        if side.disabled || side.material == 12 {
                            y0 = -4096
                            y1 = -4096
                        }
                    }
                    let edge = SplitEdge(
                        a: a, b: b, axis: split.axis, point: p,
                        motion: delta.projected(on: split.axis), y0: y0, y1: y1, length: split.length)
                    if split.right == 255 { visit(edge, id: id, gap: gap) }
                    if split.left == 255 { visit(edge.reversed(), id: id, gap: gap) }
                }
            }
        }
        if let wall, wall.low == wall.high { pinned = true }
        guard sample else { return }
        if let post { floor.consider(post.start.y, post.material) }
        for item in cache {
            if let item, item.surface != 255 { floor.consider(grid.floors[item.surface]) }
        }
        let cell = z * grid.width + x
        for index in grid.floorOffsets[cell]..<grid.floorOffsets[cell + 1] {
            let plane = grid.floors[grid.floorIndices[index]]
            if triggers & (1 << plane.trigger) != 0 { floor.consider(plane) }
        }
    }
}

extension TownCollision {
    /// Collision_SurfaceGet uses only the containing chunk and a zero-radius
    /// vertical probe. The untextured fallback supports geometry-only maps.
    func streetSurface(_ position: SIMD2<Int>) -> CombatMove {
        if rayGrids.isEmpty {
            let at = SIMD2<Float>(Float(position.x), -Float(position.y)) / 4096
            let y = ground(at)
            return CombatMove(offset: .zero, height: GroanerMovement.q(-(y ?? 0)), material: y == nil ? 0 : 1)
        }
        let point = position &>> 4
        let cylinder = CylinderBounds(ActorCylinder(point: .zero, bottom: 0, top: 0, radius: 0), moving: false)
        var sample = Sweep(cylinder, from: point, request: .zero)
        for grid in rayGrids {
            let local = point &- grid.base
            guard local.x >= 0, local.y >= 0,
                local.x < grid.width * grid.cellSize, local.y < grid.depth * grid.cellSize
            else { continue }
            sample.visit(grid, chunk: 0, triggers: surfaces, sampleOnly: true)
            break
        }
        return CombatMove(
            offset: .zero, height: sample.floor.height(at: point) * 16,
            material: sample.floor.material, slope: sample.floor.slope)
    }

    /// Collision_CharaCollisionSetup and func_8006A4A8. The priorities of the
    /// bodies decide who counts, who slows the step and how close they get.
    /// The caller supplies the other enemies in slot order, then Harry. The
    /// first one wins where two push cones touch at one end and where two
    /// contacts are equally far.
    ///
    /// The source holds Harry, Groaners, Wormheads and Rompers at the edges of a missing floor. Any other body flies
    /// or falls past them.
    func sweep(
        _ body: ActorCylinder, offset: SIMD3<Int>, actors: [ActorCylinder],
        player: (position: SIMD3<Int>, yaw: Int)? = nil, staysOnFloor: Bool = false
    ) -> CombatMove {
        let actors = actors.filter(body.meets)
        let cylinder = CylinderBounds(body, moving: true)
        let slowed = body.slowed([offset.x, offset.z], by: actors)
        let offset = deflected(
            [slowed.x, offset.y, slowed.y],
            center: [GroanerMovement.q(body.point.x), GroanerMovement.q(-body.point.y)],
            top: GroanerMovement.q(-body.top) - ActorCylinder.lift, radius: GroanerMovement.q(body.radius))
        var request = Pair(offset.x, offset.z)
        var pass = Sweep(cylinder, from: cylinder.point, request: request)
        var total = Pair.zero
        while true {
            for (chunk, grid) in rayGrids.enumerated() {
                pass.visit(grid, chunk: chunk, triggers: surfaces, sampleOnly: false, staysOnFloor: staysOnFloor)
            }
            for (slot, other) in actors.enumerated() { pass.visit(other, slot: slot) }
            let (step, residual) = pass.resolve(request, vertical: offset.y >> 4)
            total &+= step
            let endpoint = pass.from &+ (step &>> 4)
            if let residual, pass.first {
                request = residual
                pass = Sweep(cylinder, from: endpoint, request: request, previous: pass)
                continue
            }
            var result = CombatMove(
                offset: [total.x, offset.y, total.y],
                height: pass.floor.height(at: endpoint) * 16, material: pass.floor.material,
                slope: pass.floor.slope, blocked: !pass.first)
            if pass.pinned, let player {
                let push = wallPush(player.position, yaw: player.yaw)
                result.offset.x = push.x
                result.offset.z = push.y
            }
            return result
        }
    }

    /// Collision_WallPush. The counter-clockwise loop in the EUR source
    /// starts at i-1 and tests i < i-16, so only the clockwise search runs.
    private func wallPush(_ origin: SIMD3<Int>, yaw: Int) -> Pair {
        var heights: [Int] = []
        var lowest = 0
        for i in 0..<16 {
            let angle = (yaw & 15) + i * 256
            let sample = streetSurface([
                origin.x + CombatAngles.sine(angle), origin.z + CombatAngles.sine(angle + 1024),
            ])
            heights.append(sample.height)
            if sample.height > heights[lowest] { lowest = i }
        }
        let base = max(origin.y - 409, (heights[lowest] + (heights.min() ?? 0)) >> 1)
        var right = lowest
        while right < lowest + 15 && heights[(right + 1) & 15] > base { right += 1 }
        let angle = (lowest + right) * 128
        return [CombatAngles.sine(angle) >> 4, CombatAngles.sine(angle + 1024) >> 4]
    }

    /// Collision_WallDetect for the combat street. Geometry-only fixtures
    /// have no IPD cells and keep the triangle floor and wall map.
    func combatMove(
        _ body: ActorCylinder, at position: SIMD3<Float>, offset: SIMD3<Int>,
        actors: [ActorCylinder], playerYaw: Int? = nil, staysOnFloor: Bool = false
    ) -> CombatMove {
        let origin = SIMD3(
            GroanerMovement.q(position.x), GroanerMovement.q(-position.y), GroanerMovement.q(-position.z))
        var result = sweep(
            body, offset: offset, actors: actors, player: playerYaw.map { (origin, $0) },
            staysOnFloor: staysOnFloor || playerYaw != nil)
        if rayGrids.isEmpty {
            let start = SIMD2(position.x, position.z)
            let step = SIMD2<Float>(Float(result.offset.x), -Float(result.offset.z)) / 4096
            let next = move(start, step)
            result.offset.x = GroanerMovement.q(next.x - start.x)
            result.offset.z = GroanerMovement.q(start.y - next.y)
            result.height = GroanerMovement.q(-(ground(next) ?? 0))
            result.material = 1
            return result
        }
        // Collision_WallResponse checks the surrounding nine points when
        // a floor is invalid or more than 0.5 m above the actor.
        let limit = origin.y - 2048
        if result.material == 12 || result.height < limit {
            var walls = 0
            for i in 0..<9 {
                let angle = i * 467  // Q12_ANGLE(370 / 9)
                let point = Pair(origin.x, origin.z) &+ Pair.unit(1024 - angle).scaled(819)
                let floor = streetSurface(point)
                if result.material == 12 {
                    if floor.material != 12 { result.height = floor.height }
                } else if floor.height < limit {
                    walls += 1
                }
            }
            if result.material != 12 && walls < 3 { result.height = origin.y }
        }
        return result
    }
}
