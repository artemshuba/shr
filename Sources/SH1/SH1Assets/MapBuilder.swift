import Foundation
import SHCore
import simd

/// Puts the models of the disc together to what the renderer draws.
struct MapBuilder {
    /// More than the largest area of the disc has. A broken file ends here.
    private enum Limit {
        static let batches = 4096, models = 65536, corners = 4_000_000, sprites = 65536
    }

    /// func_80057090 draws a model in one of these ways, by the top bits of its flags.
    enum Way: Int {
        /// With the light of the place.
        case lit = 0
        /// Water. It takes the plain colors of its texture out of the picture behind everything: func_80059E34, case 1.
        case water = 1
        /// It adds the plain colors of its texture to the picture, without light and fog: func_80059E34, case 2.
        case shining = 2
    }

    /// The save pad of BG_ITEM.PLM has no texture of its own. GameFs_CommonItemsTextureLoad gives it a part of a sheet
    /// that the game keeps in memory, `IMAGE_ETC`.
    private enum SharedSheet {
        static let name = "BG_ETC", path = "TIM/BG_ETC.TIM"
        /// Where the part begins, in texels. The description counts four of them as one across.
        static let corner = SIMD2(32 * 4, 64)
    }

    let library: Library
    /// The folder of the textures.
    var folder: String
    /// The models that it takes. Those of water go to ``water``, and it passes over the others.
    let way: Way
    var batches = [MapScene.Batch]()
    /// Which placed model each base triangle came from, by batch.
    private var models = [[Int]]()
    /// The triangles of each face on the disc, by batch, without the overlays.
    private var faceRanges = [[Range<Int>]]()
    var count = 0
    var corners = 0

    private(set) var water = [MapWater.Corner]()
    var sprites = [MapScene.Sprite]()
    /// The pictures by their names. Every sector of an area uses the same ones.
    private var atlases = [String: Atlas]()

    /// The first batch of the sector that keeps its batches to itself.
    private(set) var sectorStart = 0

    // PAL BG_ETC tree crowns use diamond-shaped camera-facing quads.
    // The IPD stores anchors, while the two layouts are shared by all sectors.
    private static let crowns: [[(Float, Float, Float, Float, Float)]] = [
        [
            (89, 102, 160, 542, 387), (21, 306, 300, 573, 356), (4, 306, 60, 558, 356), (-30, 289, 200, 527, 418),
            (-64, 255, 270, 527, 465), (-115, 306, 30, 449, 387), (-200, 289, 100, 589, 465),
            (-285, 221, 180, 496, 387),
            (-370, 272, 250, 465, 387), (-455, 255, 300, 449, 387), (-642, 170, 0, 418, 310), (-727, 136, 80, 387, 310),
        ],
        [
            (13, 30, 220, 270, 270), (-64, 60, 50, 360, 240), (-115, 100, 180, 340, 190),
            (-141, 30, 100, 270, 240), (-192, 70, 320, 340, 180),
        ],
    ]

    /// `offsetY` of g_BillboardWorks for the two layouts, up, in 1/256 m.
    private static let crownAnchors: [Float] = [0, 153]

    mutating func canopy(_ tree: MapChunk.Tree) throws {
        guard Self.crowns.indices.contains(tree.kind), sprites.count < Limit.sprites else {
            throw FormatError("Invalid tree sprite group.")
        }

        let anchor = tree.position + [0, Self.crownAnchors[tree.kind] / 256, 0]
        for (height, radius, degrees, w, h) in Self.crowns[tree.kind] {
            let a = degrees * .pi / 180
            let offset = SIMD3(radius * sin(a), h - height, -radius * cos(a)) / 256
            sprites.append(
                .init(center: tree.position + offset, halfWidth: w / 256, halfHeight: h / 256, anchor: anchor))
        }
    }

    mutating func add(_ kind: MapProp.Kind, in bank: ModelBank) throws {
        for name in kind.models { try add(name, in: bank, transform: kind.transform) }
    }

    /// From here on, corners go to batches of their own, so that they can disappear together.
    mutating func beginSector() { sectorStart = batches.count }

    /// The original passes over a model that neither the sector nor its area has: WorldMap_ModelLinkObjectLists.
    ///
    /// - Parameter global: Nil for a map whose sectors bring all their models.
    mutating func add(_ chunk: MapChunk, global: ModelBank?) throws {
        for instance in chunk.instances {
            guard let bank = instance.external ? global : chunk.local, bank.headers[instance.name] != nil else {
                continue
            }

            try add(instance.name, in: bank, transform: instance.transform)
        }
    }

    mutating func batch(_ texture: String) throws -> Int {
        if let index = batches[sectorStart...].firstIndex(where: { $0.texture == texture }) { return index }
        guard batches.count < Limit.batches else { throw FormatError("Too many background textures.") }
        let path = texture == SharedSheet.name ? SharedSheet.path : "\(folder)/\(texture).TIM"
        let atlas = try atlases[texture] ?? Atlas(library.file(path))
        atlases[texture] = atlas
        batches.append(MapScene.Batch(texture: texture, atlas: atlas))
        models.append([])
        faceRanges.append([])
        return batches.count - 1
    }

    /// Gives every two faces in one place an order, after the last model.
    mutating func layer() {
        // Where the padding still leaves two ground tiles in one place, one is drawn under the other.
        GroundSeams(batches, models: models).apply(to: &batches, models: models)
        let all = zip(batches.indices, faceRanges).flatMap { index, ranges in
            ranges.map { FlushFaces.Face(batch: index, triangles: $0, in: batches[index]) }
        }
        for face in FlushFaces.find(in: all) {
            for triangle in face.triangles { batches[face.batch].depths[triangle] = face.depth - 1 }
        }
    }

    // Street modules extend past their 4 m boundaries. Trim the padding in
    // disc units, including the vertical curb ends, to share an exact edge.
    // The 5-unit lip at the road edge (8 m grid) belongs to the curb itself.
    private static func streetEdge(_ position: SIMD3<Float>) -> SIMD3<Float> {
        guard (-5...38).contains(position.y * 256) else { return position }
        func align(_ value: Float) -> Float {
            let seam = (value / 4).rounded() * 4
            let padding = abs(value - seam) * 256
            if padding == 6 || padding == 12 || (padding == 5 && !seam.truncatingRemainder(dividingBy: 8).isZero) {
                return seam
            }
            return value
        }
        return SIMD3(align(position.x), position.y, align(position.z))
    }

    mutating func add(_ name: String, in bank: ModelBank, transform: Transform) throws {
        guard let h = bank.headers[name] else { throw FormatError("Unknown map model \(name).") }
        // The low four bits tell how it is sorted.
        let modelWay = bank.data.u8(h + 11) >> 4
        guard modelWay == way.rawValue else {
            if modelWay == Way.water.rawValue { try addWater(at: h, in: bank, transform: transform) }
            return
        }

        let d = bank.data, meshes = bank.base + bank.data.u32(h + 12)
        // LM ordering-table group 1 precedes the base surface, even when
        // both models share a TIM page and identical depth.
        let priority = (d.u8(h + 11) >> 1) & 7
        // The café posters use group 0 even where they sit flush against
        // the wall. Give them the same depth treatment as MAT_NEAR.
        let overlay = priority == 1 || Self.cafePosters.contains(name)
        // func_800571D0: the groups after it go further and further behind the ordinary one.
        let depth = max(priority - 1, 0)
        try d.check(meshes, d.u8(h + 8) * 24)
        // Some café placements are stretched. Their inverse transpose keeps normals square to the surface.
        let normalBasis = transform.basis.inverse.transpose
        let isBody = MeshNormals.isBody(d, object: h)
        count += 1
        guard count <= Limit.models else { throw FormatError("Too many map objects.") }
        for i in 0..<d.u8(h + 8) {
            let m = meshes + 24 * i, faces = d.u8(m), vertices = d.u8(m + 1)
            let packets = bank.base + d.u32(m + 4)
            try d.check(packets, faces * 20)
            let points = try Self.points(ofMesh: m, count: vertices, in: bank, transform: transform)
            let normals = try MeshNormals(d, header: m, base: bank.base, isBody: isBody).slots.map {
                $0 == .zero ? .zero : simd_normalize(normalBasis * $0) * SIMD3<Float>(1, -1, -1)
            }
            for j in 0..<faces {
                let p = packets + j * 20, material = d.u8(p + 7) & 127
                if material == 127 { continue }
                guard bank.textures.indices.contains(material) else { throw FormatError("Invalid map material.") }
                let texture = bank.textures[material]
                let index = try batch(texture)
                let street = priority == 0 && (texture == "THR0001F" || texture == "THR2201F")
                let palette = (d.u16(p + 2) >> 6) & 511
                let corner = texture == SharedSheet.name ? SharedSheet.corner : .zero
                let order = Self.order(ofFace: p, in: d)
                corners += order.count
                guard corners <= Limit.corners else { throw FormatError("Too many map triangles.") }
                let surfaces = repeatElement(MapSurface(model: name, texture: texture), count: order.count / 3)
                if overlay {
                    batches[index].overlaySurfaces += surfaces
                } else {
                    let first = batches[index].surfaces.count
                    faceRanges[index].append(first..<first + surfaces.count)
                    if depth > 0 {
                        for triangle in first..<first + surfaces.count { batches[index].depths[triangle] = depth }
                    }
                    batches[index].surfaces += surfaces
                    models[index] += repeatElement(count, count: surfaces.count)
                }
                for c in order {
                    let v = d.u8(p + 12 + c), uv = p + [0, 4, 8, 10][c]
                    guard points.indices.contains(v) else { throw FormatError("Invalid vertex for \(name).") }
                    let n = d.u8(p + MeshNormals.packetSlots + c)
                    guard normals.indices.contains(n) else { throw FormatError("Invalid normal for \(name).") }
                    // One strip of the wreck uses U 247...255 on the second half
                    // of a PS1 texture page. THRB502H stores only the 128 px tile.
                    let u = texture == "THRB502H" ? d.u8(uv) & 127 : d.u8(uv)
                    let coord = try batches[index].atlas.uv(corner.x + u, corner.y + d.u8(uv + 1), palette)
                    let position = street ? Self.streetEdge(points[v]) : points[v]
                    let point = MapScene.Corner(position: position, normal: normals[n], uv: coord)
                    if overlay { batches[index].overlays.append(point) } else { batches[index].corners.append(point) }
                }
            }
        }
    }

    /// - Parameter header: Of the model.
    private mutating func addWater(at header: Int, in bank: ModelBank, transform: Transform) throws {
        let d = bank.data, meshes = bank.base + d.u32(header + 12)
        try d.check(meshes, d.u8(header + 8) * 24)
        for m in (0..<d.u8(header + 8)).map({ meshes + 24 * $0 }) {
            let faces = d.u8(m), packets = bank.base + d.u32(m + 4)
            try d.check(packets, faces * 20)
            let points = try Self.points(ofMesh: m, count: d.u8(m + 1), in: bank, transform: transform)
            for p in (0..<faces).map({ packets + 20 * $0 }) {
                for c in Self.order(ofFace: p, in: d) {
                    let v = d.u8(p + 12 + c), uv = p + [0, 4, 8, 10][c]
                    guard points.indices.contains(v), water.count < Limit.corners else {
                        throw FormatError("Invalid water.")
                    }

                    let texel = SIMD2(Float(d.u8(uv)), Float(d.u8(uv + 1) - MapWater.line))
                    water.append(MapWater.Corner(position: points[v], texel: texel))
                }
            }
        }
    }

    /// The corners of a mesh on the map.
    private static func points(
        ofMesh mesh: Int, count: Int, in bank: ModelBank, transform: Transform
    ) throws -> [SIMD3<Float>] {
        let d = bank.data, xy = bank.base + d.u32(mesh + 8), z = bank.base + d.u32(mesh + 12)
        try d.check(xy, count * 4)
        try d.check(z, count * 2)
        return (0..<count).map { index in
            let point = SIMD3(
                Float(d.i16(xy + index * 4)), Float(d.i16(xy + index * 4 + 2)), Float(d.i16(z + index * 2)))
            return transform.point(point / 256) * SIMD3<Float>(1, -1, -1)
        }
    }

    /// The corners of a face in the order of its triangles.
    private static func order(ofFace packet: Int, in data: Data) -> [Int] {
        data[packet + 15] == 255 ? [2, 1, 0] : [2, 1, 0, 1, 2, 3]
    }

    init(library: Library, folder: String = "BG", way: Way = .lit) {
        self.library = library
        self.folder = folder
        self.way = way
    }

    private static let cafePosters: Set<String> = [
        "POS1_HID", "POS2_HID", "POS3_HID", "POS4_HID", "POS5_HID", "POS6_HID", "POS7_HID",
    ]
}
