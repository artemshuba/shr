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

    init(_ data: Data) throws {
        let records = try Records(data)
        base = records.origin
        let surfaces = try records.surfaces.map(records.surface)
        floors = surfaces
        var shapes = try records.edges.map { try records.edge(at: $0, floors: surfaces) }
        shapes.append(contentsOf: records.posts.map(records.post))
        self.shapes = shapes
        cellSize = records.cellSize
        width = records.width
        depth = records.depth
        (offsets, indices) = try records.lookup(.shapes, limit: shapes.count)
        (floorOffsets, floorIndices) = try records.lookup(.floors, limit: surfaces.count)
    }

    /// All IPD pointers are relative to the collision header. Validate each
    /// table once before decoding individual records in authored order.
    private struct Records {
        private static let header = 0x54
        private static let vertexSize = 6
        private let data: Data
        private let vertexStart, vertexCount: Int
        let origin: SIMD2<Int>
        let surfaces, edges, posts: StrideTo<Int>
        let cellSize, width, depth: Int

        init(_ bytes: Data) throws {
            let data = Data(bytes)
            self.data = data
            let start = Self.header
            try data.check(start, 0x30)
            origin = [data.i32(start), data.i32(start + 4)]

            func table(count: Int, pointer: Int, size: Int) throws -> StrideTo<Int> {
                let first = start + data.u32(start + pointer)
                let length = data.u8(start + count) * size
                try data.check(first, length)
                return stride(from: first, to: first + length, by: size)
            }
            vertexStart = start + data.u32(start + 12)
            vertexCount = data.u8(start + 8)
            try data.check(vertexStart, vertexCount * Self.vertexSize)
            surfaces = try table(count: 9, pointer: 16, size: 12)
            edges = try table(count: 10, pointer: 20, size: 10)
            posts = try table(count: 11, pointer: 24, size: 10)
            cellSize = data.i16(start + 28)
            width = data.u8(start + 30)
            depth = data.u8(start + 31)
        }

        // All three components are signed Q8. Only X and Z are relative.
        private func point(at p: Int) -> SIMD3<Int> {
            [origin.x + data.i16(p), data.i16(p + 2), origin.y + data.i16(p + 4)]
        }

        private struct Flags {
            let raw: Int
            var material: Int { raw & 0x1f }
            var disabled: Bool { raw >> 5 == 1 }
        }

        func surface(at p: Int) throws -> Surface {
            let flags = Flags(raw: data.u8(p + 6))
            let cache = data.u8(p + 7)
            let slot = cache & 0b111
            guard slot < 4 else { throw FormatError("Invalid IPD surface cache slot.") }
            return Surface(
                origin: point(at: p), slope: [data.i16(p + 8), data.i16(p + 10)],
                material: flags.material, slot: slot, trigger: (cache >> 3) & 0x0f, disabled: flags.disabled)
        }

        private func solid(_ material: Int) -> Bool { material != 0 && material != 12 }

        func edge(at p: Int, floors: [Surface]) throws -> Shape {
            func vertex(_ index: Int) throws -> SIMD3<Int> {
                guard index < vertexCount else { throw FormatError("Invalid street collision edge.") }
                return point(at: vertexStart + index * Self.vertexSize)
            }
            func material(_ index: Int) throws -> Int? {
                if index == 0xff { return nil }
                guard floors.indices.contains(index) else { throw FormatError("Invalid IPD surface index.") }
                return floors[index].material
            }
            // Each direction stores a signed 14-bit component below two
            // trigger bits. X supplies the high half of the trigger ID.
            func signedAxis(_ word: Int) -> Int { (word & 0x3fff) - ((word & 0x2000) << 1) }
            let x = data.u16(p), z = data.u16(p + 2)
            let start = try vertex(data.u8(p + 6)), end = try vertex(data.u8(p + 7))
            let split = Split(
                axis: [signedAxis(x), signedAxis(z)], length: data.i16(p + 4),
                left: data.u8(p + 8), right: data.u8(p + 9))
            let left = try material(split.left), right = try material(split.right)
            // func_8006E78C checks both sides for solidity, but the last
            // present side wins for the contact material, even if it is zero.
            return Shape(
                start: start, end: end, radius: 0, trigger: ((x >> 14) << 2) | (z >> 14),
                solid: solid(left ?? 0) || solid(right ?? 0), split: split,
                material: right ?? left ?? 0, disabled: false)
        }

        func post(at p: Int) -> Shape {
            let flags = Flags(raw: data.u8(p))
            let trigger = data.u8(p + 1) & 0x0f
            let center = point(at: p + 2), radius = data.i16(p + 8)
            return Shape(
                start: center, end: center, radius: radius, trigger: trigger,
                solid: radius > 0 && solid(flags.material), split: nil,
                material: flags.material, disabled: flags.disabled)
        }

        enum Column: Int { case shapes, floors }

        /// A pair of UInt16 offsets per cell and one sentinel pair index
        /// separate byte lists. Empty cells share an offset with the next cell.
        func lookup(_ column: Column, limit: Int) throws -> ([Int], [Int]) {
            let cells = width * depth
            guard cells > 0 else { return ([], []) }
            guard cellSize > 0 else { throw FormatError("Invalid IPD collision cell size.") }
            let start = Self.header
            let table = start + data.u32(start + 32)
            let size = data.u16(start + 36 + column.rawValue * 2)
            let list = start + data.u32(start + 40 + column.rawValue * 4)
            try data.check(table, (cells + 1) * 4)
            try data.check(list, size)
            let starts = (0...cells).map { data.u16(table + 4 * $0 + column.rawValue * 2) }
            let ids = (0..<size).map { data.u8(list + $0) }
            guard starts[cells] <= size, zip(starts, starts.dropFirst()).allSatisfy({ $0 <= $1 }),
                ids.allSatisfy({ $0 < limit })
            else { throw FormatError("Invalid IPD collision grid.") }
            return (starts, ids)
        }
    }
}
