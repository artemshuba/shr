import SHCore
import simd
import Foundation
import SH1Assets

/// Select the surfaces and IPD obstacles that are walkable in this location.
struct TownCollision: Sendable {
    let location: Location
    let rayGrids: [IPDRayGrid]
    /// The switchable surfaces that are there, one bit for each. See ``MapSurroundings/surfaces``.
    var surfaces = Surfaces.map
    /// How fast Harry runs.
    private(set) var runZones = RunZones.normal
    /// What stops the birds in the air.
    private(set) var ceilings = [AirFrames.Ceiling]()
    /// Those of ``ceilings`` that push bodies away. See ``gatherCeilings(around:)``.
    var nearbyCeilings = [AirFrames.Ceiling]()
    private(set) var area: MapArea?
    /// The part of the streets that the original would have in memory. Nil where all of the map counts.
    var loaded: LoadedSectors?
    private let barriers: [StreetBarrier]
    private var grid = CollisionGrid()

    /// The corner that separates THRFD05, FD06, FB05, F905 and F906 from the streets.
    private static let alley = SIMD2<Float>(-80, -200)
    /// The same clearance as ``CollisionGrid/move(_:_:)``.
    private static let bodyRadius: Float = 0.25

    /// - Parameter change: A sector that has taken the place of another one.
    init(map: MapScene, after change: SectorChange? = nil) {
        location = map.location
        barriers = change?.barriers ?? map.barriers
        rayGrids = change?.rayGrids ?? map.rayGrids
        runZones = map.runZones
        ceilings = map.ceilings
        nearbyCeilings = map.ceilings
        area = map.area
        loaded = LoadedSectors(map)
        if map.isArena { surfaces = map.location.arenaSurfaces }
        // The café's chair outlines are only 92/256 m tall. Exclude the
        // doormat at floor level, but keep the chairs and the booth bases.
        let threshold: Float = location == .cafe ? 0.1 : 0.36
        for wall in barriers where wall.height > threshold {
            grid.add(wall)
        }
        buildFloor(map.batches)
    }

    // Keep the outside pavement out of the interior walkable surface.
    private mutating func buildFloor(_ batches: [MapScene.Batch]) {
        let floors: Set<String>
        switch location {
        case .opening, .town: floors = ["THR0001F", "THR2201F"]
        case .cafe: floors = ["THRCF1"]
        default: return
        }
        for batch in batches where floors.contains(batch.texture) {
            let corners = batch.corners
            for i in stride(from: 0, to: corners.count, by: 3) {
                let p = corners[i].position, q = corners[i + 1].position, r = corners[i + 2].position
                // Some sidewalk panels slope down to the road at driveways.
                let elevation = max(abs(p.y), abs(q.y), abs(r.y))
                guard location == .cafe ? elevation == 0 : elevation < 0.25 else { continue }
                grid.addFloor(p, q, r)
            }
        }
    }

    func ground(_ point: SIMD2<Float>) -> Float? {
        followsSurfaces(point) ? authoredGround(point) : grid.ground(point)
    }

    /// The floor type of the authored surface, 0 where there is none.
    func material(at point: SIMD2<Float>) -> Int { surface(at: point).material }

    /// How steep the authored surface is along native X and Z, Q12.
    func slope(at point: SIMD2<Float>) -> SIMD2<Int> { surface(at: point).slope }

    private func surface(at point: SIMD2<Float>) -> CombatMove {
        streetSurface(SIMD2(GroanerMovement.q(point.x), GroanerMovement.q(-point.y)))
    }

    /// The rooms behind the gate have steps and no road texture to recognize the ground by.
    /// They follow the authored collision surfaces instead, as Combat Test does. So does every other map.
    private func followsSurfaces(_ point: SIMD2<Float>) -> Bool {
        switch location {
        case .opening: point.x < Self.alley.x && point.y < Self.alley.y
        case .cafe: false
        default: true
        }
    }

    private func authoredGround(_ point: SIMD2<Float>) -> Float? {
        let surface = surface(at: point)
        return surface.material == 0 ? nil : -GroanerMovement.metres(surface.height)
    }

    // Player_ControlFreeze clears the inner radius. If the floor sample is
    // missing, the map keeps the last floor height and still applies X/Z.
    func moveScripted(_ from: SIMD2<Float>, _ delta: SIMD2<Float>) -> SIMD2<Float> {
        grid.resolveWalls(from, delta, radius: 0)
    }

    func move(_ from: SIMD2<Float>, _ delta: SIMD2<Float>) -> SIMD2<Float> {
        guard followsSurfaces(from) else { return grid.move(from, delta) }

        let next = grid.resolveWalls(from, delta, radius: Self.bodyRadius)
        return ground(next) == nil ? from : next
    }

    /// Trace against wall segments and round posts without the camera's safety margin.
    func obstructed(from origin: SIMD3<Float>, to end: SIMD3<Float>) -> Bool {
        let start = SIMD2(origin.x, origin.z)
        let ray = SIMD2(end.x, end.z) - start
        let minY = min(origin.y, end.y)
        let lo = simd_min(start, start + ray), hi = simd_max(start, start + ray)
        for wall in barriers where wall.height >= minY {
            let r = wall.radius
            guard max(wall.start.x, wall.end.x) + r >= lo.x, min(wall.start.x, wall.end.x) - r <= hi.x,
                max(wall.start.y, wall.end.y) + r >= lo.y, min(wall.start.y, wall.end.y) - r <= hi.y
            else { continue }
            let edge = wall.end - wall.start
            let length = simd_length(edge)
            if length > 0 {
                let along = edge / length, normal = SIMD2(-along.y, along.x)
                let offset = simd_dot(start - wall.start, normal)
                let speed = simd_dot(ray, normal)
                if abs(speed) > 1e-6 {
                    let t = (copysign(r, offset) - offset) / speed
                    if t >= 0, t <= 1, origin.y + t * (end.y - origin.y) <= wall.height {
                        let x = simd_dot(start + ray * t - wall.start, along)
                        if x >= 0 && x <= length { return true }
                    }
                }
            }
            if r > 0 {
                for point in [wall.start, wall.end] {
                    let cap = BodyVolume(center: [point.x, 0, point.y], bottom: minY, top: wall.height, radius: r)
                    if cap.contact(from: origin, along: end - origin) != nil { return true }
                }
            }
        }
        return false
    }

    func boomLength(from p: SIMD3<Float>, yaw: Float, pitch: Float, length: Float) -> Float {
        grid.boomLength(from: p, yaw: yaw, pitch: pitch, length: length)
    }
}

extension TownCollision {
    /// ray.c 279–522. Walk the longer axis in cell units, visiting the
    /// adjacent cell on the correct side of each minor-axis crossing.
    /// - Parameter leastPost: The radius of the thinnest post that stops the ray, Q8 metres.
    func traceStreet(_ ray: inout CombatRay, ignoringFloors: Bool = false, leastPost: Int = 0) {
        // Standalone simulation fixtures supply outlines without an IPD.
        if rayGrids.isEmpty {
            for (id, wall) in barriers.enumerated() {
                let a = CombatRay.position([wall.start.x, wall.height, wall.start.y])
                let b = CombatRay.position([wall.end.x, wall.height, wall.end.y])
                ray.test(
                    start: a, end: b, radius: a == b ? Int(wall.radius * 256) : 0,
                    object: .street(chunk: 0, shape: id))
            }
            return
        }

        for (chunk, grid) in rayGrids.enumerated() where !grid.indices.isEmpty {
            let from = SIMD2(ray.from.x, ray.from.z) &- grid.base
            let delta = SIMD2(ray.delta.x, ray.delta.z)
            let to = from &+ delta
            let size = grid.cellSize
            guard max(from.x, to.x) >= 0, max(from.y, to.y) >= 0,
                min(from.x, to.x) < grid.width * size, min(from.y, to.y) < grid.depth * size
            else { continue }
            let sx = delta.x < 0 ? -1 : 1, sz = delta.y < 0 ? -1 : 1
            let swap = abs(delta.x) < abs(delta.y)
            let major = swap ? abs(delta.y) : abs(delta.x)
            let minor = swap ? abs(delta.x) : abs(delta.y)
            let origin = swap ? from.y * sz : from.x * sx
            let edge = (swap ? sz : sx) < 0 ? 0 : (swap ? grid.depth : grid.width)
            let last = min(edge, ((origin + major) * 4096 / size) >> 12)
            var u = origin * 4096 / size
            var v = (swap ? from.x * sx : from.y * sz) * 4096 / size
            let slope = minor * 4096 / major
            let crossing = (slope * (u & 4095)) >> 12
            var visited = 0

            func visit(_ a: Int, _ b: Int) {
                let x = ((swap ? b : a) * sx) >> 12
                let z = ((swap ? a : b) * sz) >> 12
                guard x >= 0, x < grid.width, z >= 0, z < grid.depth else { return }
                visited += 1
                let cell = z * grid.width + x
                // Repeated shapes produce the same distance. Strictly closer
                // replacements preserve first-visit order without scratch stamps.
                for i in grid.offsets[cell]..<grid.offsets[cell + 1] {
                    let id = grid.indices[i]
                    let shape = grid.shapes[id]
                    guard surfaces & (1 << shape.trigger) != 0 else { continue }
                    guard ignoringFloors ? shape.surfaceSides != 3 : shape.solid else { continue }
                    guard shape.radius == 0 || shape.radius >= leastPost else { continue }
                    ray.test(
                        start: shape.start, end: shape.end, radius: shape.radius,
                        object: .street(chunk: chunk, shape: id), surfaceSides: ignoringFloors ? shape.surfaceSides : 0,
                        split: shape.split, material: shape.material)
                }
            }

            while (u >> 12) <= last && visited < 20 {
                visit(u, v)
                if (v >> 12) < ((v + slope) >> 12) {
                    if ((v + slope) & 4095) < crossing { visit(u + 4096, v) } else { visit(u, v + slope) }
                }
                u += 4096
                v += slope
            }
        }
    }
}
