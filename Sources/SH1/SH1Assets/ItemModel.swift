import Foundation

/// The model of a ``StoryItem``, a TMD with one object.
package struct ItemModel: Sendable {
    package struct Corner: Sendable {
        /// In the units of the file, with Y down.
        package let position: SIMD3<Float>
        /// Of length one.
        package let normal: SIMD3<Float>
        package let uv: SIMD2<Float>
    }

    /// Three for each triangle.
    package let corners: [Corner]
    package let picture: DiscPicture

    private static let texture = "ITEM/TIM00.TIM"
    private static let textureSize = 256
    /// The file and the only object start with words that say how much follows.
    private static let header = 12, objectSize = 28
    private static let vertexSize = 8
    /// A gouraud triangle with a texture: the words of its header and its data.
    private static let triangle = 0x3400_0609, triangleSize = 28
    /// 1.0 of a normal.
    private static let unit: Float = 4096

    init(_ item: StoryItem, in library: Library) throws {
        let data = try library.file(item.path)
        try data.check(0, Self.header + Self.objectSize)
        guard data.u32(0) == 0x41, data.u32(4) == 0, data.u32(8) == 1 else {
            throw FormatError("Unexpected item model.")
        }

        let object = Self.header
        let vertices = object + data.u32(object), normals = object + data.u32(object + 8)
        let vertexCount = data.u32(object + 4), normalCount = data.u32(object + 12)
        let triangles = object + data.u32(object + 16), count = data.u32(object + 20)
        try data.check(vertices, vertexCount * Self.vertexSize)
        try data.check(normals, normalCount * Self.vertexSize)
        try data.check(triangles, count * Self.triangleSize)

        func vector(_ offset: Int) -> SIMD3<Float> {
            SIMD3(Float(data.i16(offset)), Float(data.i16(offset + 2)), Float(data.i16(offset + 4)))
        }

        var corners = [Corner]()
        for start in stride(from: triangles, to: triangles + count * Self.triangleSize, by: Self.triangleSize) {
            guard data.u32(start) == Self.triangle else { throw FormatError("Unexpected face of an item model.") }

            for corner in 0..<3 {
                let texel = start + 4 + corner * 4, indices = start + 16 + corner * 4
                let normal = data.u16(indices), vertex = data.u16(indices + 2)
                guard normal < normalCount, vertex < vertexCount else {
                    throw FormatError("Invalid corner of an item model.")
                }

                corners.append(
                    Corner(
                        position: vector(vertices + vertex * Self.vertexSize),
                        normal: vector(normals + normal * Self.vertexSize) / Self.unit,
                        uv: (SIMD2(Float(data.u8(texel)), Float(data.u8(texel + 1))) + 0.5) / Float(Self.textureSize)))
            }
        }
        guard !corners.isEmpty else { throw FormatError("Empty item model.") }

        self.corners = corners
        picture = try library.picture(
            Self.texture, palette: item.palette, origin: .zero, size: SIMD2(repeating: Self.textureSize))
    }
}
