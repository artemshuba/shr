import Foundation
import SHCore
import simd

struct MapChunk {
    struct Instance {
        let name: String
        let external: Bool
        let transform: Transform
    }

    struct Tree {
        let position: SIMD3<Float>
        let kind: Int
    }
    /// Where the header of a sector keeps its place, in sectors along X and Z.
    private static let place = 2..<4
    /// Where the collision keeps the same place, in Q8 metres.
    private static let collisionOrigin = 0x54..<0x5c

    let trees: [Tree]
    let local: ModelBank
    let instances: [Instance]

    init(_ d: Data) throws {
        try d.check(0, 0x54)
        guard d[0] == 20 else { throw FormatError("Invalid IPD header.") }
        local = try ModelBank(d, base: d.u32(4))
        let names = d.u32(20), buffers = d.u32(24)
        try d.check(names, d.u8(8) * 16)
        try d.check(buffers, d.u8(9) * 24)
        let origin = SIMD3<Float>(Float(d.i8(2)) * 40, 0, Float(d.i8(3)) * 40)
        var result = [Instance]()
        var trees = [Tree]()
        // The visibility list references the same buffers from different cells.
        // Draw each buffer once so the camera can also fly over the map.
        for i in 0..<d.u8(9) {
            let buffer = buffers + 24 * i, start = d.u32(buffer + 12)
            let sprites = d.u32(buffer + 16)
            try d.check(sprites, d.u8(buffer + 1) * 8)
            for k in 0..<d.u8(buffer + 1) {
                let p = sprites + 8 * k
                let v = SIMD3(Float(d.i16(p)), Float(d.i16(p + 2)), Float(d.i16(p + 4)))
                trees.append(Tree(position: (origin + v / 256) * SIMD3<Float>(1, -1, -1), kind: d.u8(p + 6)))
            }
            try d.check(start, d.u8(buffer) * 36)
            for k in 0..<d.u8(buffer) {
                let p = start + 36 * k, id = d.u32(p)
                guard id < d.u8(8) else { throw FormatError("Invalid IPD model index.") }
                let info = names + 16 * id
                func row(_ r: Int) -> SIMD3<Float> {
                    let j = p + 4 + r * 6
                    return SIMD3(Float(d.i16(j)), Float(d.i16(j + 2)), Float(d.i16(j + 4))) / 4096
                }
                let m = simd_float3x3(rows: [row(0), row(1), row(2)])
                let t = SIMD3(d.signed32(p + 24), d.signed32(p + 28), d.signed32(p + 32))
                result.append(
                    Instance(
                        name: d.label(info + 4), external: d[info] != 0,
                        transform: Transform(basis: m, offset: origin + t / 256)))
            }
        }
        self.trees = trees
        instances = result
    }

    /// The same sector at the place of another one. The game sets it when it loads a sector, collision included.
    static func moved(_ data: Data, to other: Data) throws -> Data {
        try data.check(0, collisionOrigin.upperBound)
        try other.check(0, collisionOrigin.upperBound)
        var result = data
        for range in [place, collisionOrigin] {
            for byte in range { result[byte] = other[byte] }
        }
        return result
    }
}
