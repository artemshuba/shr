import Foundation
import simd

/// Static street obstacles in the renderer's XZ plane, in metres.
public struct TownCollision: Sendable {
    typealias Point = SIMD2<Float>
    private struct Barrier: Sendable {
        let start, edge: Point
        let inverseLengthSquared, radius, height: Float

        init(_ start: Point, _ end: Point, radius: Float, height: Float) {
            self.start = start
            edge = end - start
            let lengthSquared = simd_length_squared(edge)
            inverseLengthSquared = lengthSquared > 0 ? 1 / lengthSquared : 0
            self.radius = radius
            self.height = height
        }

        func separation(_ point: Point) -> Point {
            let fromStart = point - start
            let t = min(1, max(0, simd_dot(fromStart, edge) * inverseLengthSquared))
            return fromStart - edge * t
        }
    }

    private struct Floor: Sendable {
        let a, b, c: Point
        let heights: SIMD3<Float>

        func elevation(_ p: Point) -> Float? {
            func side(_ u: Point, _ v: Point) -> Float {
                (v.x-u.x)*(p.y-u.y) - (v.y-u.y)*(p.x-u.x)
            }
            let x = side(a,b), y = side(b,c), z = side(c,a)
            guard min(x,y,z) >= -0.0001 || max(x,y,z) <= 0.0001 else { return nil }
            return simd_dot(heights, SIMD3(y,z,x)) / (x+y+z)
        }
    }

    private var walls = [SIMD2<Int>: [Barrier]]()
    private var floors = [SIMD2<Int>: [Floor]]()

    private func cell(_ p: Point) -> SIMD2<Int> {
        SIMD2(Int(floor(p.x / 2)), Int(floor(p.y / 2)))
    }

    private mutating func add(_ wall: Barrier) {
        let a = wall.start, b = a + wall.edge
        let padding = Point(repeating: wall.radius + 0.4)
        let lo = cell(simd_min(a,b) - padding), hi = cell(simd_max(a,b) + padding)
        guard hi.x-lo.x < 64, hi.y-lo.y < 64 else { return }
        for x in lo.x...hi.x {
            for z in lo.y...hi.y {
                walls[[x,z], default: []].append(wall)
            }
        }
    }

    mutating func load(_ d: Data) throws {
        // IPD offsets in the collision block are relative to the block itself.
        let h = 0x54
        try d.check(h, 0x1c)
        func origin(_ p: Int) -> Float { Float(Int32(bitPattern: UInt32(d.u32(p)))) / 256 }
        let base = Point(origin(h), -origin(h+4))
        let count = d.u8(h+8), polygons = d.u8(h+10), cylinders = d.u8(h+11)
        let vertices = h+d.u32(h+12), edges = h+d.u32(h+20), posts = h+d.u32(h+24)
        try d.check(vertices, count*6)
        try d.check(edges, polygons*10)
        try d.check(posts, cylinders*10)
        func point(_ i: Int) -> Point {
            base + Point(Float(d.i16(i)), -Float(d.i16(i+4))) / 256
        }
        // Split vertices already include the polygon position within the sector.
        // Ignore paint, curbs and other low floor boundaries.
        for i in 0..<polygons {
            let p = edges+i*10
            let a = d.u8(p+6), b = d.u8(p+7)
            guard a < count, b < count else { throw FormatError("Invalid street collision edge.") }
            let u = vertices+a*6, v = vertices+b*6
            let height = -Float(min(d.i16(u+2), d.i16(v+2))) / 256
            if height > 0.36 { add(Barrier(point(u), point(v), radius: 0, height: height)) }
        }
        for i in 0..<cylinders {
            let p = posts+i*10
            let center = point(p+2)
            let radius = Float(d.i16(p+8)) / 256
            let height = -Float(d.i16(p+4)) / 256
            if height > 0.36 && radius > 0 { add(Barrier(center, center, radius: radius, height: height)) }
        }
    }

    // Follow the rendered road and pavement, including the raised curb.
    mutating func buildFloor(_ batches: [MapScene.Batch]) {
        for batch in batches where batch.texture == "THR0001F" || batch.texture == "THR2201F" {
            let corners = batch.corners
            for i in stride(from: 0, to: corners.count, by: 3) {
                let p = corners[i].position, q = corners[i+1].position, r = corners[i+2].position
                // Some sidewalk panels slope down to the road at driveways.
                guard max(abs(p.y),abs(q.y),abs(r.y)) < 0.25 else { continue }
                let a = Point(p.x,p.z), b = Point(q.x,q.z), c = Point(r.x,r.z)
                guard abs((b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)) > 0.0001 else { continue }
                let lo = cell(simd_min(a,simd_min(b,c))), hi = cell(simd_max(a,simd_max(b,c)))
                guard hi.x-lo.x < 32, hi.y-lo.y < 32 else { continue }
                for x in lo.x...hi.x {
                    for z in lo.y...hi.y {
                        floors[[x,z],default: []].append(Floor(a: a, b: b, c: c, heights: [p.y,q.y,r.y]))
                    }
                }
            }
        }
    }

    func ground(_ point: Point) -> Float? {
        var result: Float?
        for floor in floors[cell(point)] ?? [] {
            if let h = floor.elevation(point) { result = max(result ?? h, h) }
        }
        return result
    }

    func move(_ from: Point, _ delta: Point) -> Point {
        var next = from + delta
        for _ in 0..<2 {
            for wall in walls[cell(next)] ?? [] {
                let diff = wall.separation(next)
                let distance = simd_length(diff)
                let clearance = wall.radius + 0.25
                if distance < clearance {
                    guard distance > 0.00001 else { return from }
                    next += diff * ((clearance-distance) / distance)
                }
            }
        }
        return ground(next) == nil ? from : next
    }

    /// Keep the camera boom on the character side of buildings and fences.
    public func boomLength(from p: SIMD3<Float>, yaw: Float, pitch: Float, length: Float) -> Float {
        let start = Point(p.x,p.z)
        let back = Point(-sin(yaw),cos(yaw)) * cos(pitch)
        var distance: Float = 0.1
        while distance < length {
            let q = start + back * distance
            for wall in walls[cell(q)] ?? [] where wall.height > p.y + distance*sin(pitch) - 0.18 {
                if simd_length_squared(wall.separation(q)) < (wall.radius + 0.14) * (wall.radius + 0.14) {
                    return max(0.1, distance-0.1)
                }
            }
            distance += 0.10
        }
        return length
    }
}
