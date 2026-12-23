import SHCore
import Foundation

/// IPD collision data in PS1 world axes (+Y down, +Z forward), in 1/256 m.
/// Movement and rays share the cell order and trigger bits. Preserve the
/// authored split directions and floor planes even on visually flat roads.
package struct IPDRayGrid: Sendable {
    package struct Surface: Sendable {
        package let origin: SIMD3<Int>
        package let slope: SIMD2<Int>  // Q12 multipliers, applied separately to Q8 X and Z.
        package let material, slot, trigger: Int
        package let disabled: Bool
    }

    package struct Split: Sendable {
        package let axis: SIMD2<Int>
        package let length: Int
        package let left, right: Int  // 255 marks the open side.
    }

    package struct Shape: Sendable {
        package let start, end: SIMD3<Int>
        package let radius: Int
        package let trigger: Int
        package let solid: Bool
        /// Bit 0/1 records a surface on that side of a split edge.
        /// Movement probes reject two-sided floor seams and consider
        /// even default-material posts. Weapon rays use solid instead.
        package let split: Split?
        package let material: Int
        package let disabled: Bool

        package var surfaceSides: Int {
            guard let split else { return 0 }
            return (split.left == 255 ? 0 : 1) | (split.right == 255 ? 0 : 2)
        }
    }

    package let base: SIMD2<Int>
    package let width, depth, cellSize: Int
    package let offsets, indices: [Int]
    package let shapes: [Shape]
    package let floors: [Surface]
    package let floorOffsets, floorIndices: [Int]

    var barriers: [StreetBarrier] {
        func point(_ p: SIMD3<Int>) -> SIMD2<Float> { [Float(p.x) / 256, -Float(p.z) / 256] }
        return shapes.compactMap { shape in
            guard shape.radius > 0 || shape.start != shape.end else { return nil }
            return StreetBarrier(
                start: point(shape.start), end: point(shape.end),
                radius: Float(shape.radius) / 256,
                height: -Float(min(shape.start.y, shape.end.y)) / 256)
        }
    }

    init(_ d: Data) throws {
        let h = 0x54
        try d.check(h, 0x30)
        let x = d.i32(h), z = d.i32(h + 4)
        base = [x, z]
        let count = d.u8(h + 8), surfaceCount = d.u8(h + 9), polygons = d.u8(h + 10), cylinders = d.u8(h + 11)
        let vertices = h + d.u32(h + 12), surfaces = h + d.u32(h + 16), edges = h + d.u32(h + 20),
            posts = h + d.u32(h + 24)
        try d.check(vertices, count * 6)
        try d.check(surfaces, surfaceCount * 12)
        try d.check(edges, polygons * 10)
        try d.check(posts, cylinders * 10)

        func point(_ i: Int) -> SIMD3<Int> { [x + d.i16(i), d.i16(i + 2), z + d.i16(i + 4)] }
        floors = try (0..<surfaceCount).map { i in
            let p = surfaces + i * 12
            let flags = d.u8(p + 6), slot = d.u8(p + 7) & 7
            guard slot < 4 else { throw FormatError("Invalid IPD surface cache slot.") }
            return Surface(
                origin: point(p), slope: [d.i16(p + 8), d.i16(p + 10)],
                material: flags & 31, slot: slot, trigger: (d.u8(p + 7) >> 3) & 15,
                disabled: (flags >> 5) == 1)
        }
        func direction(_ i: Int) -> Int { (d.u16(i) & 0x3fff) - ((d.u16(i) & 0x2000) << 1) }
        func solid(_ type: Int) -> Bool { type != 0 && type != 12 }
        func surface(_ index: Int) throws -> Bool {
            if index == 255 { return false }
            guard index < surfaceCount else { throw FormatError("Invalid IPD surface index.") }
            return solid(d.u8(surfaces + index * 12 + 6) & 31)
        }

        var result = [Shape]()
        for i in 0..<polygons {
            let p = edges + i * 10
            let a = d.u8(p + 6), b = d.u8(p + 7)
            guard a < count, b < count else { throw FormatError("Invalid street collision edge.") }
            let side0 = d.u8(p + 8), side1 = d.u8(p + 9)
            let left = try surface(side0), right = try surface(side1)
            let split = Split(
                axis: [direction(p), direction(p + 2)], length: d.i16(p + 4),
                left: side0, right: side1)
            let trigger = ((d.u16(p) >> 14) << 2) | (d.u16(p + 2) >> 14)
            // func_8006E78C reads surface 0 first. Surface 1 overwrites
            // the material even when both sides are present.
            let surfaceID = side1 == 255 ? side0 : side1
            let material = surfaceID == 255 ? 0 : floors[surfaceID].material
            result.append(
                Shape(
                    start: point(vertices + a * 6), end: point(vertices + b * 6),
                    radius: 0, trigger: trigger, solid: left || right,
                    split: split, material: material, disabled: false))
        }
        for i in 0..<cylinders {
            let p = posts + i * 10
            let center = point(p + 2), radius = d.i16(p + 8)
            result.append(
                Shape(
                    start: center, end: center, radius: radius,
                    trigger: d.u8(p + 1) & 15, solid: radius > 0 && solid(d.u8(p) & 31),
                    split: nil, material: d.u8(p) & 31, disabled: (d.u8(p) >> 5) == 1))
        }
        shapes = result
        cellSize = d.i16(h + 28)
        width = d.u8(h + 30)
        depth = d.u8(h + 31)
        let cells = width * depth
        if cells == 0 {
            offsets = []
            indices = []
            floorOffsets = []
            floorIndices = []
            return
        }
        let table = h + d.u32(h + 32)
        try d.check(table, (cells + 1) * 4)
        guard cellSize > 0 else { throw FormatError("Invalid IPD collision cell size.") }
        func lookup(_ column: Int, limit: Int) throws -> ([Int], [Int]) {
            let size = d.u16(h + 36 + column * 2), lut = h + d.u32(h + 40 + column * 4)
            try d.check(lut, size)
            let starts = (0...cells).map { d.u16(table + 4 * $0 + column * 2) }
            let ids = (0..<size).map { d.u8(lut + $0) }
            guard starts[cells] <= size, zip(starts, starts.dropFirst()).allSatisfy({ $0 <= $1 }),
                ids.allSatisfy({ $0 < limit })
            else { throw FormatError("Invalid IPD collision grid.") }
            return (starts, ids)
        }
        (offsets, indices) = try lookup(0, limit: result.count)
        (floorOffsets, floorIndices) = try lookup(1, limit: surfaceCount)
    }
}
