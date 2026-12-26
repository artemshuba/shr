import Foundation
import simd

/// The faces of one object in a TMD of things.
struct ItemMesh {
    struct Corner {
        /// In the units of the file, with Y down.
        let position: SIMD3<Float>
        /// Of length one.
        let normal: SIMD3<Float>
        /// In the page of the picture. Nil for a face in one color.
        let texel: SIMD2<Int>?
    }

    /// Every face is a triangle with a normal at each corner.
    private struct Face {
        /// The words of the header, without the bit for faces that mix their colors: the drawing sets it for the whole
        /// thing.
        static let textured = 0x3400_0609, plain = 0x3000_0406
        static let mixing = 0x0200_0000

        let isTextured: Bool
        /// The bytes with its header.
        var size: Int { isTextured ? 28 : 20 }
        /// Where the normals and vertices begin.
        var indices: Int { isTextured ? 16 : 8 }

        init(header: Int) throws {
            switch header & ~Self.mixing {
            case Self.textured: isTextured = true
            case Self.plain: isTextured = false
            default: throw FormatError("Unexpected face of an item model.")
            }
        }
    }

    /// The file and each of its objects start with words that say how much follows.
    private static let header = 12, objectSize = 28
    private static let vertexSize = 8
    /// 1.0 of a normal.
    private static let unit: Float = 4096

    /// Three for each triangle.
    private(set) var corners = [Corner]()
    /// What the first face with a texture says about it: `cba` and `tsb`.
    private(set) var palette: Int?, page: Int?
    /// The color of the faces without a texture. Only the gasoline tank has some, six of them in one gray.
    private(set) var plainColor: UInt8?

    /// - Parameter part: Which of the objects.
    init(_ data: Data, part: Int = 0) throws {
        try data.check(0, Self.header)
        guard data.u32(0) == 0x41, data.u32(4) == 0, (0..<data.u32(8)).contains(part) else {
            throw FormatError("Unexpected item model.")
        }

        // The places in all objects count from the first one.
        let objects = Self.header, object = objects + part * Self.objectSize
        try data.check(object, Self.objectSize)
        let vertices = objects + data.u32(object), normals = objects + data.u32(object + 8)
        let vertexCount = data.u32(object + 4), normalCount = data.u32(object + 12)
        try data.check(vertices, vertexCount * Self.vertexSize)
        try data.check(normals, normalCount * Self.vertexSize)

        func vector(_ offset: Int) -> SIMD3<Float> {
            SIMD3(Float(data.i16(offset)), Float(data.i16(offset + 2)), Float(data.i16(offset + 4)))
        }

        var start = objects + data.u32(object + 16)
        for _ in 0..<data.u32(object + 20) {
            try data.check(start, 4)
            let face = try Face(header: data.u32(start))
            try data.check(start, face.size)
            if !face.isTextured {
                plainColor = data[start + 4]
            } else if palette == nil {
                palette = data.u16(start + 6)
                page = data.u16(start + 10)
            }

            for corner in 0..<3 {
                let texel = start + 4 + corner * 4, indices = start + face.indices + corner * 4
                let normal = data.u16(indices), vertex = data.u16(indices + 2)
                guard normal < normalCount, vertex < vertexCount else {
                    throw FormatError("Invalid corner of an item model.")
                }

                corners.append(
                    Corner(
                        position: vector(vertices + vertex * Self.vertexSize),
                        normal: vector(normals + normal * Self.vertexSize) / Self.unit,
                        texel: face.isTextured ? SIMD2(Int(data[texel]), Int(data[texel + 1])) : nil))
            }
            start += face.size
        }
        guard !corners.isEmpty else { throw FormatError("Empty item model.") }
    }
}
