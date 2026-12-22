import SHCore
import simd
import Foundation
import SH1Assets

/// Select the surfaces and IPD obstacles that are walkable in this location.
struct TownCollision: Sendable {
    let location: Location
    private let barriers: [StreetBarrier]
    private var grid = CollisionGrid()

    init(map: MapScene) {
        location = map.location
        barriers = map.barriers
        // The café's chair outlines are only 92/256 m tall. Exclude the
        // doormat at floor level, but keep the chairs and the booth bases.
        let threshold: Float = location == .cafe ? 0.1 : 0.36
        for wall in map.barriers where wall.height > threshold {
            grid.add(wall)
        }
        buildFloor(map.batches)
    }

    // Keep the outside pavement out of the interior walkable surface.
    private mutating func buildFloor(_ batches: [MapScene.Batch]) {
        for batch in batches {
            switch location {
            case .opening, .town: guard batch.texture == "THR0001F" || batch.texture == "THR2201F" else { continue }
            case .cafe: guard batch.texture == "THRCF1" else { continue }
            }
            let corners = batch.corners
            for i in stride(from: 0, to: corners.count, by: 3) {
                let p = corners[i].position, q = corners[i+1].position, r = corners[i+2].position
                // Some sidewalk panels slope down to the road at driveways.
                let elevation = max(abs(p.y),abs(q.y),abs(r.y))
                guard location == .cafe ? elevation == 0 : elevation < 0.25 else { continue }
                grid.addFloor(p, q, r)
            }
        }
    }

    func ground(_ point: SIMD2<Float>) -> Float? { grid.ground(point) }

    // Player_ControlFreeze clears the inner radius. If the floor sample is
    // missing, the map keeps the last floor height and still applies X/Z.
    func moveScripted(_ from: SIMD2<Float>, _ delta: SIMD2<Float>) -> SIMD2<Float> {
        grid.resolveWalls(from, delta, radius: 0)
    }

    func move(_ from: SIMD2<Float>, _ delta: SIMD2<Float>) -> SIMD2<Float> { grid.move(from, delta) }

    /// Trace against wall segments and round posts without the camera's safety margin.
    func obstructed(from origin: SIMD3<Float>, to end: SIMD3<Float>) -> Bool {
        let start = SIMD2(origin.x,origin.z)
        let ray = SIMD2(end.x,end.z) - start
        let minY = min(origin.y,end.y)
        let lo = simd_min(start,start + ray), hi = simd_max(start,start + ray)
        for wall in barriers where wall.height >= minY {
            let r = wall.radius
            guard max(wall.start.x,wall.end.x) + r >= lo.x, min(wall.start.x,wall.end.x) - r <= hi.x,
                  max(wall.start.y,wall.end.y) + r >= lo.y, min(wall.start.y,wall.end.y) - r <= hi.y else { continue }
            let edge = wall.end - wall.start
            let length = simd_length(edge)
            if length > 0 {
                let along = edge / length, normal = SIMD2(-along.y,along.x)
                let offset = simd_dot(start - wall.start, normal)
                let speed = simd_dot(ray, normal)
                if abs(speed) > 1e-6 {
                    let t = (copysign(r,offset) - offset) / speed
                    if t >= 0, t <= 1, origin.y + t * (end.y - origin.y) <= wall.height {
                        let x = simd_dot(start + ray * t - wall.start, along)
                        if x >= 0 && x <= length { return true }
                    }
                }
            }
            if r > 0 {
                for point in [wall.start,wall.end] {
                    let cap = BodyVolume(center: [point.x,0,point.y], bottom: minY, top: wall.height, radius: r)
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
