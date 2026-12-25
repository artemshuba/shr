import SHCore
import Foundation
import simd

public enum Location: String, Sendable, CaseIterable {
    case opening = "Crash site"
    case cafe = "Café 5to2"
    case town = "Old Silent Hill"
    /// The arena of the Split Head, under the school of the nightmare. Only Combat Test goes there.
    case boilerRoom = "Boiler room"
    /// The arena of the Twinfeeler, a hall of the shopping center in the nightmare. Only Combat Test goes there.
    case mall = "Shopping center"

    /// The places to explore.
    public static let places: [Self] = [.opening, .cafe, .town]

    /// Whether the map has walls and a floor of its own instead of the streets, with no sky and no fog.
    package var isArena: Bool { self == .boilerRoom || self == .mall }

    /// Whether nothing but Harry's flashlight lights the map: presets 6 and 3 of WORLD_ENV_PRESETS.
    package var isDark: Bool { self == .mall }

    /// `g_ActiveCollisionTriggers`, the parts of the collision that are there. Bit 0 is the map itself. Bit 1 in the
    /// mall is the wall that breaks after the fight.
    package var collisionTriggers: Int { self == .mall ? 0b11 : 0b01 }

    /// The map that a door leads to, by its number in the event rows. Nil for one that is not here.
    package init?(mapID: Int) {
        switch mapID {
        case 0: self = .opening
        case 1: self = .cafe
        case 10: self = .town
        default: return nil
        }
    }

    /// The map of the original that the location comes from.
    package var name: MapName {
        switch self {
        case .opening: MapName(0, 0)
        case .cafe: MapName(0, 1)
        case .town: MapName(2, 0)
        case .boilerRoom: MapName(1, 5)
        case .mall: MapName(4, 3)
        }
    }

    /// Whether the map lies in the open. Its header does not tell: the café has the light, the fog and the snow of the
    /// streets around it.
    package var isOutdoors: Bool {
        switch self {
        case .opening, .town: true
        case .cafe, .boilerRoom, .mall: false
        }
    }

    /// The X behind which no snow falls, in metres, or `nil` for a location without such a wall. It stands a little
    /// outside the windows of the café: g_WeatherParticle_Box of MAP0_S01.
    package var snowWall: Float? { self == .cafe ? -0.3 : nil }

    var files: [String] {
        switch self {
        case .opening:
            [
                "FE01", "FE02", "FE03", "FF02", "FF03", "FF04", "FF05",
                "0002", "0003", "0004", "0005",
                // The alley behind the gate, stored as three separate rooms.
                "FD05", "FD06", "FB05", "F905", "F906",
            ].map { "THR" + $0 }
        case .cafe: ["THR0006", "THRFF06"]
        case .town: ["FF", "00", "01"].flatMap { x in ["00", "01", "02"].map { "THR" + x + $0 } }
        case .boilerRoom: ["SU00FF"]
        // The hall goes over the border of two sectors. The map has none next to them.
        case .mall: ["SPU0203", "SPU0303"]
        }
    }

    /// The models that all sectors of a map share. MAP_INFOS gives the school's cellar none.
    fileprivate var globalModels: String? {
        switch self {
        case .opening, .cafe, .town: "BG/THR_GLB.PLM"
        case .boilerRoom: nil
        case .mall: "BG/SPU_GLB.PLM"
        }
    }
}

public struct MapScene: Sendable {
    public struct Corner: Sendable {
        public let position: SIMD3<Float>
        /// The authored unit normal, pointing out of the surface.
        public internal(set) var normal: SIMD3<Float> = [0, 1, 0]
        public let uv: SIMD2<Float>
    }

    public struct Batch: Sendable {
        public let texture: String
        public let atlas: Atlas
        public fileprivate(set) var corners = [Corner]()
        public fileprivate(set) var overlays = [Corner]()
        /// One per triangle of ``corners`` and ``overlays``.
        package fileprivate(set) var surfaces = [MapSurface](), overlaySurfaces = [MapSurface]()
        /// How far some of the ``corners`` go down in the picture, in meters. See ``GroundSeams``.
        var dips = [Int: Float]()

        /// The ``corners`` as they are drawn. Harry walks on the ground of the disc.
        package var drawnCorners: [Corner] {
            var drawn = corners
            for (index, dip) in dips {
                let corner = corners[index]
                drawn[index] = Corner(position: corner.position - [0, dip, 0], normal: corner.normal, uv: corner.uv)
            }
            return drawn
        }
    }

    public struct Sprite: Sendable {
        public let center: SIMD3<Float>
        public let halfWidth, halfHeight: Float
        /// The point of the tree where the flashlight meets all its sprites, Gfx_BillboardDraw.
        package let anchor: SIMD3<Float>
    }

    public struct Foliage: Sendable {
        public let atlas: Atlas
        public let sprites: [Sprite]
        public let uvs: [SIMD2<Float>]
    }

    package let opening: OpeningTrack?
    package let media: StoryMedia?
    package let cheryl: CharacterModel?
    package let cameraZones: [CameraZone]
    package let barriers: [StreetBarrier]
    package var rayGrids: [IPDRayGrid] = []
    /// The moving parts, which ``batches`` leaves out.
    package var props: [MapProp] = []
    /// What the nightmare makes of the courtyard. Only the opening has it, and only with its story.
    package var nightmare: SectorChange?
    /// Background music, one song at a time. Only a map with a story has it.
    package var songs: [MapMusic] = []
    /// The story of the café. Only the café has it, and only with its story.
    package var cafe: CafeTrack?
    /// What a map without a story plays: the door that Harry comes through, or the fire of an arena.
    package var ambientSounds: StorySounds?
    /// The light of a map that has one of its own. Everywhere else Harry carries it.
    package var lamp: MapLamp?
    /// Only the boiler room has it.
    package var fire: FireSprites?
    /// Where the map was read from, for mods that need more of the disc. A map made by hand has none.
    package var disc: Library?
    public let foliage: Foliage?
    public let location: Location
    public let batches: [Batch]
    public let instances: Int
    package var climate = MapClimate(light: .day, weather: .none)
    public var triangles: Int {
        2 * (foliage?.sprites.count ?? 0) + batches.reduce(0) { $0 + ($1.corners.count + $1.overlays.count) / 3 }
    }
    public var chunks: Int { location.files.count }
}

/// What every map with a story has.
extension MapScene {
    package var events: [MapEvent] { opening?.events ?? cafe?.events ?? [] }
    package var heroKeys: HeroKeys? { opening?.heroKeys ?? cafe?.heroKeys }
    package var sounds: StorySounds? { opening?.sounds ?? cafe?.sounds ?? ambientSounds }
    package var subtitleFont: Atlas? { opening?.subtitleFont ?? cafe?.subtitleFont }
}

extension Library {
    public func map(_ location: Location, loadStory: Bool = true) throws -> MapScene {
        let global = try location.globalModels.map { try ModelBank(file($0), base: 0) }
        var builder = MapBuilder(library: self)
        var grids = [IPDRayGrid]()
        var props = [MapProp]()
        let changes = loadStory && location == .opening
        for id in location.files {
            do {
                let chunk = try MapChunk(file("BG/\(id).IPD"))
                grids.append(try IPDRayGrid(chunk.local.data))
                for tree in chunk.trees { try builder.canopy(tree) }
                if changes && id == SectorChange.courtyard { builder.beginSector() }
                try builder.add(chunk, global: global)
                for kind in MapProp.Kind.allCases where kind.sector == id {
                    if !kind.isPlaced || loadStory && !location.isArena {
                        props.append(try prop(kind, in: chunk.local))
                    } else if MapProp.Kind.start.contains(kind) {
                        // Without its story a map stays as Harry finds it.
                        try builder.add(kind, in: chunk.local)
                    }
                }
            } catch { throw FormatError("\(id) · \(error.localizedDescription)") }
        }
        guard !builder.batches.isEmpty else { throw FormatError("No map geometry.") }
        builder.layerGround()

        if loadStory {
            let items = MapProp.Kind.allCases.filter { $0.sector == nil && $0.location == location }
            let bank = try items.isEmpty ? nil : ModelBank(file("BG/BG_ITEM.PLM"), base: 0)
            if let bank { props += try items.map { try prop($0, in: bank) } }
        }
        let nightmare = try changes ? sectorChange(after: builder, grids: grids, global: global) : nil

        var foliage: MapScene.Foliage?
        if !builder.sprites.isEmpty {
            let atlas = try Atlas(file("TIM/BG_ETC.TIM"))
            let uvs = try [(128, 0), (191, 0), (128, 63), (191, 63)].map { try atlas.uv($0.0, $0.1, 2) }
            foliage = .init(atlas: atlas, sprites: builder.sprites, uvs: uvs)
        }
        let overlay = try file(location.name.file)
        let zones = try CameraZone.decode(overlay)
        let opening =
            location == .opening
            ? try OpeningTrack(
                dms: file("ANIM/OPEN.DMS"), animation: file("ANIM/HB_M0S00.ANM"),
                overlay: overlay, font: file("1ST/FONT16.TIM"), bank: file("SND/MAP000.VAB"),
                baseBank: file("1ST/BASE.VAB"), sprites: file("TIM/BG_ETC.TIM"),
                flame: file("TIM/FLAME.TIM")) : nil
        let cheryl = loadStory && location == .opening ? try model("SRL") : nil
        if let cheryl, cheryl.frameCount < 56 { throw FormatError("Missing SRL animation frames.") }
        return MapScene(
            opening: opening, media: loadStory ? try storyMedia(of: location, overlay: overlay) : nil,
            cheryl: cheryl, cameraZones: zones, barriers: grids.flatMap(\.barriers), rayGrids: grids,
            props: props, nightmare: nightmare,
            songs: loadStory || location.isArena ? try songs(of: location) : [],
            cafe: loadStory && location == .cafe ? try CafeTrack(self, overlay: overlay) : nil,
            ambientSounds: try ambientSounds(of: location), lamp: location == .boilerRoom ? .boilerRoom : nil,
            fire: location == .boilerRoom ? try FireSprites(file("TIM/FIRE.TIM")) : nil, disc: self, foliage: foliage,
            location: location, batches: builder.batches, instances: builder.count,
            climate: try MapClimate(overlay: overlay))
    }

    /// The songs that a map can ask for, all with the reverb of its ambience.
    private func songs(of location: Location) throws -> [MapMusic] {
        let header = try SoundCatalog.MapHeader(overlay: file(location.name.file))
        let numbers =
            switch location {
            case .opening, .town, .boilerRoom, .mall: header.song.map { [$0] } ?? []
            // `Map_BgmSongChange` of MAP0_S01: 9 while Harry talks to Cybil and 30 for the fight. It asks for a third
            // one after the fight, but keeps it silent.
            case .cafe: [9, 30]
            }
        guard !numbers.isEmpty else { return [] }

        let catalog = try soundCatalog()
        return try numbers.map {
            try MapMusic(song: $0, ambience: header.ambience, catalog: catalog, library: self)
        }
    }

    private func ambientSounds(of location: Location) throws -> StorySounds? {
        switch location {
        case .opening, .cafe, .mall: nil
        case .town:
            try StorySounds(map: nil, base: file("1ST/BASE.VAB"), cues: StorySounds.Cue.doors)
        case .boilerRoom:
            try StorySounds(
                map: file("SND/MAP105.VAB"), base: file("1ST/BASE.VAB"), cues: StorySounds.Cue.boilerRoom)
        }
    }

    private func prop(_ kind: MapProp.Kind, in bank: ModelBank) throws -> MapProp {
        // The models of every map borrow the textures of the inventory.
        var parts = MapBuilder(library: self, folder: kind.sector == nil ? "ITEM" : "BG")
        try parts.add(kind, in: bank)
        return MapProp(kind: kind, batches: parts.batches)
    }

    /// Nil for a map without a movie. SysState_Fmv_Update counts the movies back from file 2308: the opening plays
    /// number 16 and the café 15.
    private func storyMedia(of location: Location, overlay: Data) throws -> StoryMedia? {
        switch location {
        case .opening:
            try storyMedia(movie: "XA/M2_01190.XA", commands: OpeningTrack.voiceCommands(overlay))
        case .cafe: try storyMedia(movie: "XA/M3_02570.XA", commands: CafeTrack.voiceCommands(overlay))
        case .town, .boilerRoom, .mall: nil
        }
    }

    /// Builds the sector that takes the place of the last one of the opening.
    private func sectorChange(
        after builder: MapBuilder, grids: [IPDRayGrid], global: ModelBank?
    ) throws -> SectorChange {
        let data = try MapChunk.moved(
            file("BG/\(SectorChange.nightmare).IPD"), to: file("BG/\(SectorChange.courtyard).IPD"))
        let chunk = try MapChunk(data)
        guard chunk.trees.isEmpty else { throw FormatError("Unexpected trees in \(SectorChange.nightmare).") }

        var sector = MapBuilder(library: self)
        try sector.add(chunk, global: global)
        sector.layerGround()

        let changed = try grids.dropLast() + [IPDRayGrid(data)]
        return SectorChange(
            removed: builder.sectorStart..<builder.batches.count, batches: sector.batches,
            barriers: changed.flatMap(\.barriers), rayGrids: Array(changed))
    }
}

private extension Data {
    func label(_ p: Int) -> String {
        String(decoding: self[p..<p + 8].prefix { $0 != 0 }, as: UTF8.self)
    }

    func signed32(_ p: Int) -> Float { Float(i32(p)) }
}

// LM pointers are relative to the embedded header. IPD pointers start at the file.
struct ModelBank {
    let data: Data
    let base: Int
    let textures: [String]
    let headers: [String: Int]

    init(_ d: Data, base: Int) throws {
        try d.check(base, 20)
        guard d.u16(base) == 0x630 else { throw FormatError("Invalid LM header.") }
        data = d
        self.base = base
        let materials = base + d.u32(base + 4), models = base + d.u32(base + 12)
        let n = d.u8(base + 3), m = d.u8(base + 8)
        try d.check(materials, n * 24)
        try d.check(models, m * 16)
        textures = (0..<n).map { d.label(materials + 24 * $0) }
        var indices = [String: Int]()
        for i in 0..<m {
            let p = models + 16 * i
            indices[d.label(p)] = p
        }
        headers = indices
    }
}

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

private struct MapBuilder {
    let library: Library
    /// The folder of the textures.
    var folder = "BG"
    var batches = [MapScene.Batch]()
    /// Which placed model each base triangle came from, by batch.
    private var models = [[Int]]()
    var count = 0
    var corners = 0

    var sprites = [MapScene.Sprite]()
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
        guard Self.crowns.indices.contains(tree.kind), sprites.count < 8192 else {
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

    /// - Parameter global: Nil for a map whose sectors bring all their models.
    mutating func add(_ chunk: MapChunk, global: ModelBank?) throws {
        for instance in chunk.instances {
            guard let bank = instance.external ? global : chunk.local else {
                throw FormatError("Missing shared model \(instance.name).")
            }
            try add(instance.name, in: bank, transform: instance.transform)
        }
    }

    mutating func batch(_ texture: String) throws -> Int {
        if let index = batches[sectorStart...].firstIndex(where: { $0.texture == texture }) { return index }
        guard batches.count < 48 else { throw FormatError("Too many background textures.") }
        let atlas = try Atlas(library.file("\(folder)/\(texture).TIM"))
        batches.append(MapScene.Batch(texture: texture, atlas: atlas))
        models.append([])
        return batches.count - 1
    }

    /// Where the padding still leaves two ground tiles in one place, one is drawn under the other.
    mutating func layerGround() {
        GroundSeams(batches, models: models).apply(to: &batches, models: models)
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
        let d = bank.data, meshes = bank.base + bank.data.u32(h + 12)
        // LM ordering-table group 1 precedes the base surface, even when
        // both models share a TIM page and identical depth.
        let priority = (d.u8(h + 11) >> 1) & 7
        // The café posters use group 0 even where they sit flush against
        // the wall. Give them the same depth treatment as MAT_NEAR.
        let overlay = priority == 1 || Self.cafePosters.contains(name)
        try d.check(meshes, d.u8(h + 8) * 24)
        // Some café placements are stretched. Their inverse transpose keeps normals square to the surface.
        let normalBasis = transform.basis.inverse.transpose
        count += 1
        guard count <= 4096 else { throw FormatError("Too many map objects.") }
        for i in 0..<d.u8(h + 8) {
            let m = meshes + 24 * i, faces = d.u8(m), vertices = d.u8(m + 1)
            let packets = bank.base + d.u32(m + 4)
            let xy = bank.base + d.u32(m + 8), z = bank.base + d.u32(m + 12)
            try d.check(xy, vertices * 4)
            try d.check(z, vertices * 2)
            try d.check(packets, faces * 20)
            var points = [SIMD3<Float>]()
            for j in 0..<vertices {
                let v = SIMD3(Float(d.i16(xy + j * 4)), Float(d.i16(xy + j * 4 + 2)), Float(d.i16(z + j * 2)))
                points.append(transform.point(v / 256) * SIMD3<Float>(1, -1, -1))
            }
            let normals = try MeshNormals(d, header: m, base: bank.base).slots.map {
                simd_normalize(normalBasis * $0) * SIMD3<Float>(1, -1, -1)
            }
            for j in 0..<faces {
                let p = packets + j * 20, material = d.u8(p + 7) & 127
                if material == 127 { continue }
                guard bank.textures.indices.contains(material) else { throw FormatError("Invalid map material.") }
                let texture = bank.textures[material]
                let index = try batch(texture)
                let street = priority == 0 && (texture == "THR0001F" || texture == "THR2201F")
                let palette = (d.u16(p + 2) >> 6) & 511
                let order = d[p + 15] == 255 ? [2, 1, 0] : [2, 1, 0, 1, 2, 3]
                corners += order.count
                guard corners <= 1_000_000 else { throw FormatError("Too many map triangles.") }
                let surfaces = repeatElement(MapSurface(model: name, texture: texture), count: order.count / 3)
                if overlay {
                    batches[index].overlaySurfaces += surfaces
                } else {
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
                    let coord = try batches[index].atlas.uv(u, d.u8(uv + 1), palette)
                    let position = street ? Self.streetEdge(points[v]) : points[v]
                    let corner = MapScene.Corner(position: position, normal: normals[n], uv: coord)
                    if overlay { batches[index].overlays.append(corner) } else { batches[index].corners.append(corner) }
                }
            }
        }
    }

    private static let cafePosters: Set<String> = [
        "POS1_HID", "POS2_HID", "POS3_HID", "POS4_HID", "POS5_HID", "POS6_HID", "POS7_HID",
    ]
}
