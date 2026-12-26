import simd

/// The model of a ``StoryItem``, or of a thing that a scene turns: one object of a TMD with its picture.
package struct ItemModel: Sendable {
    package struct Corner: Sendable {
        /// In the units of the file, with Y down.
        package let position: SIMD3<Float>
        /// Of length one.
        package let normal: SIMD3<Float>
        package let uv: SIMD2<Float>
        /// Whether the face has texels that let half of what is behind it through.
        package let isTranslucent: Bool
    }

    /// Gfx_Items_Display draws these as solid things. All others mix the colors that are marked for it.
    private static let solids: Set<StoryItem> = [
        .healthDrink, .firstAidKit, .ampoule, .knife, .pipe, .hammer, .chainsaw, .axe, .handgun, .rifle, .shotgun,
        .handgunBullets, .rifleShells, .shotgunShells, .flashlight, .radio,
    ]
    /// Below the picture of the file, where ``DiscPicture/addingRow(gray:)`` puts the color of the plain faces.
    private static let plainTexel = SIMD2<Float>(0, 256)
    /// The rows of the palettes in the word of a face.
    private static let rowShift = 6

    /// Three for each triangle.
    package let corners: [Corner]
    package let picture: DiscPicture

    /// How it leans in front of the camera, around the X and Z axes in radians.
    package let tilt: SIMD2<Float>

    /// - Parameter map: The things of a chapter share a picture of their own.
    init(_ item: StoryItem, map: MapName, in library: Library) throws {
        let data = try library.file(library.path(ofFile: library.program.modelFile(ofItem: item.rawValue)))
        let mesh = try ItemMesh(data)
        guard let palette = mesh.palette, let page = mesh.page else { throw FormatError("Empty item model.") }

        let sheet = try ItemSheet(palette: palette, page: page)
        var picture = try sheet.picture(for: map, mixes: !Self.solids.contains(item), in: library)
        if let plainColor = mesh.plainColor { picture = picture.addingRow(gray: plainColor) }
        try self.init(
            mesh, picture: picture, origin: sheet.origin, tilt: library.program.tilt(ofItem: item.rawValue))
    }

    /// A thing of a scene. The picture mixes all of its colors that are marked for it.
    init(_ thing: ThingPicture.Thing, in library: Library) throws {
        let mesh = try ItemMesh(library.file(library.path(ofFile: thing.file)), part: thing.part)
        guard let palette = mesh.palette else { throw FormatError("Empty item model.") }

        let texture = thing.texture
        let picture = try library.picture(
            library.path(ofFile: texture.file), palette: (palette >> Self.rowShift) - texture.firstRow, mixes: true)
        try self.init(mesh, picture: picture, origin: texture.origin, tilt: .zero)
    }

    /// - Parameter origin: What the texels of the faces count from, in the picture.
    private init(_ mesh: ItemMesh, picture: DiscPicture, origin: SIMD2<Int>, tilt: SIMD2<Float>) throws {
        let size = SIMD2(Float(picture.width), Float(picture.height))
        let texels = mesh.corners.map { $0.texel.map { SIMD2<Float>($0 &- origin) } ?? Self.plainTexel }
        guard texels.allSatisfy({ all($0 .>= 0) && all($0 .< size) }) else {
            throw FormatError("An item model reaches beyond its picture.")
        }

        corners = mesh.corners.indices.map { index in
            let corner = mesh.corners[index], face = texels[index / 3 * 3..<index / 3 * 3 + 3]
            return Corner(
                position: corner.position, normal: corner.normal, uv: (texels[index] + 0.5) / size,
                isTranslucent: Self.mixes(Array(face), in: picture))
        }
        self.picture = picture
        self.tilt = tilt
    }

    /// Whether the part of a picture around a face has colors that let half through.
    private static func mixes(_ texels: [SIMD2<Float>], in picture: DiscPicture) -> Bool {
        let low = texels.reduce(texels[0], simd_min), high = texels.reduce(texels[0], simd_max)
        return (Int(low.y)...min(Int(high.y), picture.height - 1)).contains { y in
            (Int(low.x)...min(Int(high.x), picture.width - 1)).contains { x in
                picture.rgba[(y * picture.width + x) * 4 + 3] == DiscPicture.seeThrough
            }
        }
    }
}
