import Foundation

/// The model of a ``StoryItem``, a TMD with one object.
package struct ItemModel: Sendable {
    package struct Corner: Sendable {
        /// In the units of the file, with Y down.
        package let position: SIMD3<Float>
        /// Of length one.
        package let normal: SIMD3<Float>
        package let uv: SIMD2<Float>
        /// Whether the face lets half of what is behind it through.
        package let isTranslucent: Bool
    }

    /// A face of the file. Every one is a triangle with a normal at each corner.
    private struct Face {
        /// The words of the header, without the bit for ``isTranslucent``.
        static let textured = 0x3400_0609, plain = 0x3000_0406
        static let translucent = 0x0200_0000

        let isTextured, isTranslucent: Bool
        /// The bytes with its header.
        var size: Int { isTextured ? 28 : 20 }
        /// Where the normals and vertices begin.
        var indices: Int { isTextured ? 16 : 8 }

        init(header: Int) throws {
            isTranslucent = header & Self.translucent != 0
            switch header & ~Self.translucent {
            case Self.textured: isTextured = true
            case Self.plain: isTextured = false
            default: throw FormatError("Unexpected face of an item model.")
            }
        }
    }

    /// Three for each triangle.
    package let corners: [Corner]
    package let picture: DiscPicture

    /// How it leans in front of the camera, around the X and Z axes in radians.
    package let tilt: SIMD2<Float>

    /// The file and the only object start with words that say how much follows.
    private static let header = 12, objectSize = 28
    private static let vertexSize = 8
    /// Below the picture of the file, where ``DiscPicture/addingRow(gray:)`` puts the color of the plain faces.
    private static let plainTexel = SIMD2<Float>(0, 256)
    /// 1.0 of a normal.
    private static let unit: Float = 4096

    /// - Parameter map: The things of a chapter share a picture of their own.
    init(_ item: StoryItem, map: MapName, in library: Library) throws {
        let data = try library.file(library.path(ofFile: library.program.modelFile(ofItem: item.rawValue)))
        try data.check(0, Self.header + Self.objectSize)
        guard data.u32(0) == 0x41, data.u32(4) == 0, data.u32(8) == 1 else {
            throw FormatError("Unexpected item model.")
        }

        let object = Self.header
        let vertices = object + data.u32(object), normals = object + data.u32(object + 8)
        let vertexCount = data.u32(object + 4), normalCount = data.u32(object + 12)
        try data.check(vertices, vertexCount * Self.vertexSize)
        try data.check(normals, normalCount * Self.vertexSize)

        func vector(_ offset: Int) -> SIMD3<Float> {
            SIMD3(Float(data.i16(offset)), Float(data.i16(offset + 2)), Float(data.i16(offset + 4)))
        }

        var corners = [Corner](), sheet: ItemSheet?, plainColor: UInt8?, start = object + data.u32(object + 16)
        for _ in 0..<data.u32(object + 20) {
            try data.check(start, 4)
            let face = try Face(header: data.u32(start))
            try data.check(start, face.size)
            if face.isTextured, sheet == nil {
                sheet = try ItemSheet(palette: data.u16(start + 6), page: data.u16(start + 10))
            }

            for corner in 0..<3 {
                let texel = start + 4 + corner * 4, indices = start + face.indices + corner * 4
                let normal = data.u16(indices), vertex = data.u16(indices + 2)
                guard normal < normalCount, vertex < vertexCount else {
                    throw FormatError("Invalid corner of an item model.")
                }

                // Only the gasoline tank has faces without a texture, six of them in one gray.
                if !face.isTextured { plainColor = data[start + 4] }
                let uv = SIMD2(Float(data.u8(texel)), Float(data.u8(texel + 1)))
                corners.append(
                    Corner(
                        position: vector(vertices + vertex * Self.vertexSize),
                        normal: vector(normals + normal * Self.vertexSize) / Self.unit,
                        uv: face.isTextured ? uv : Self.plainTexel, isTranslucent: face.isTranslucent))
            }
            start += face.size
        }
        guard !corners.isEmpty, let sheet else { throw FormatError("Empty item model.") }

        var picture = try sheet.picture(for: map, in: library)
        if let plainColor { picture = picture.addingRow(gray: plainColor) }
        let size = SIMD2(Float(picture.width), Float(picture.height))
        self.corners = corners.map {
            Corner(
                position: $0.position, normal: $0.normal, uv: ($0.uv + 0.5) / size, isTranslucent: $0.isTranslucent)
        }
        self.picture = picture
        tilt = try library.program.tilt(ofItem: item.rawValue)
    }
}
