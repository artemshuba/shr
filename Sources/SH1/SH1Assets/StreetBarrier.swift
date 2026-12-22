import SHCore
import Foundation

/// IPD collision data in PS1 world axes (+Y down, +Z forward), in 1/256 m.
/// Retain the shape order, endpoint elevations and cell lists for gun rays.
/// The movement grid only needs the outline and maximum height.
package struct IPDRayGrid: Sendable {
    package struct Shape: Sendable {
        package let start, end: SIMD3<Int>
        package let radius: Int
        package let trigger: Int
        package let solid: Bool
        /// Bit 0/1 records a surface on that side of a split edge.
        /// Movement probes reject two-sided floor seams and consider
        /// even default-material posts. Weapon rays use solid instead.
        package let surfaceSides: Int
    }

    package let base: SIMD2<Int>
    package let width, depth, cellSize: Int
    package let offsets, indices: [Int]
    package let shapes: [Shape]

    var barriers: [StreetBarrier] {
        func point(_ p: SIMD3<Int>) -> SIMD2<Float> { [Float(p.x)/256, -Float(p.z)/256] }
        return shapes.compactMap { shape in
            guard shape.radius > 0 || shape.start != shape.end else { return nil }
            return StreetBarrier(start: point(shape.start), end: point(shape.end),
                                 radius: Float(shape.radius)/256,
                                 height: -Float(min(shape.start.y,shape.end.y))/256)
        }
    }

    init(_ d: Data) throws {
        let h = 0x54
        try d.check(h, 0x2c)
        func origin(_ p: Int) -> Int { Int(Int32(bitPattern: UInt32(d.u32(p)))) }
        let x = origin(h), z = origin(h+4)
        base = [x,z]
        let count = d.u8(h+8), surfaceCount = d.u8(h+9), polygons = d.u8(h+10), cylinders = d.u8(h+11)
        let vertices = h+d.u32(h+12), surfaces = h+d.u32(h+16), edges = h+d.u32(h+20), posts = h+d.u32(h+24)
        try d.check(vertices, count*6)
        try d.check(surfaces, surfaceCount*12)
        try d.check(edges, polygons*10)
        try d.check(posts, cylinders*10)

        func point(_ i: Int) -> SIMD3<Int> { [x+d.i16(i), d.i16(i+2), z+d.i16(i+4)] }
        func solid(_ type: Int) -> Bool { type != 0 && type != 12 }
        func surface(_ index: Int) throws -> Bool {
            if index == 255 { return false }
            guard index < surfaceCount else { throw FormatError("Invalid IPD surface index.") }
            return solid(d.u8(surfaces + index*12 + 6) & 31)
        }

        var result = [Shape]()
        for i in 0..<polygons {
            let p = edges+i*10
            let a = d.u8(p+6), b = d.u8(p+7)
            guard a < count, b < count else { throw FormatError("Invalid street collision edge.") }
            let side0 = d.u8(p+8), side1 = d.u8(p+9)
            let left = try surface(side0), right = try surface(side1)
            let sides = (side0 == 255 ? 0 : 1) | (side1 == 255 ? 0 : 2)
            let trigger = ((d.u16(p) >> 14) << 2) | (d.u16(p+2) >> 14)
            result.append(Shape(start: point(vertices+a*6), end: point(vertices+b*6),
                                radius: 0, trigger: trigger, solid: left || right, surfaceSides: sides))
        }
        for i in 0..<cylinders {
            let p = posts+i*10
            let center = point(p+2), radius = d.i16(p+8)
            result.append(Shape(start: center, end: center, radius: radius,
                                trigger: d.u8(p+1) & 15, solid: radius > 0 && solid(d.u8(p) & 31), surfaceSides: 0))
        }
        shapes = result
        cellSize = d.i16(h+28)
        width = d.u8(h+30)
        depth = d.u8(h+31)
        let cells = width * depth
        if cells == 0 {
            offsets = []
            indices = []
            return
        }
        let table = h+d.u32(h+32), size = d.u16(h+36), lut = h+d.u32(h+40)
        try d.check(table, (cells+1)*4)
        try d.check(lut, size)
        let starts = (0...cells).map { d.u16(table+4*$0) }
        let ids = (0..<size).map { d.u8(lut+$0) }
        guard cellSize > 0, starts[cells] <= size, zip(starts, starts.dropFirst()).allSatisfy({ $0 <= $1 }),
              ids.allSatisfy({ $0 < result.count }) else { throw FormatError("Invalid IPD collision grid.") }
        offsets = starts
        indices = ids
    }
}
