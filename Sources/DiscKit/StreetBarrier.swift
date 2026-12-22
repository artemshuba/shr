import Foundation

/// IPD edges and posts in world metres. Posts have coincident endpoints.
package struct StreetBarrier: Sendable {
    typealias Point = SIMD2<Float>
    package let start, end: SIMD2<Float>
    package let radius, height: Float

    static func decode(_ d: Data) throws -> [StreetBarrier] {
        var result = [StreetBarrier]()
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
        for i in 0..<polygons {
            let p = edges+i*10
            let a = d.u8(p+6), b = d.u8(p+7)
            guard a < count, b < count else { throw FormatError("Invalid street collision edge.") }
            let u = vertices+a*6, v = vertices+b*6
            let height = -Float(min(d.i16(u+2), d.i16(v+2))) / 256
            result.append(Self(start: point(u), end: point(v), radius: 0, height: height))
        }
        for i in 0..<cylinders {
            let p = posts+i*10
            let center = point(p+2)
            let radius = Float(d.i16(p+8)) / 256
            let height = -Float(d.i16(p+4)) / 256
            if radius > 0 { result.append(Self(start: center, end: center, radius: radius, height: height)) }
        }
        return result
    }
}
