import Foundation
import SHCore
import simd

public struct MapScene: Sendable {
    public struct Corner: Sendable {
        public let position: SIMD3<Float>
        /// The authored unit normal, pointing out of the surface. Zero in the few faces that no lamp lights.
        public internal(set) var normal: SIMD3<Float> = [0, 1, 0]
        public let uv: SIMD2<Float>
    }

    public struct Batch: Sendable {
        public let texture: String
        public let atlas: Atlas
        public internal(set) var corners = [Corner]()
        public internal(set) var overlays = [Corner]()
        /// One per triangle of ``corners`` and ``overlays``.
        package internal(set) var surfaces = [MapSurface](), overlaySurfaces = [MapSurface]()
        /// How far some of the ``corners`` go down in the picture, in meters. See ``GroundSeams``.
        var dips = [Int: Float]()
        /// The triangles of ``corners`` that the original draws under other faces in the same place, and at one less those
        /// that lie flat on another face: ``FlushFaces``. See ``layers``.
        var depths = [Int: Int]()

        /// The ``corners`` as they are drawn, by how many layers lie above them. Where two faces share a plane, the one
        /// in the upper layer shows.
        package var layers: [Int: [Corner]] {
            let drawn = drawnCorners
            guard !depths.isEmpty else { return [0: drawn] }

            return Dictionary(grouping: drawn.indices) { depths[$0 / 3] ?? 0 }.mapValues { $0.map { drawn[$0] } }
        }

        /// Harry walks on the ground of the disc.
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

        /// Its lowest corner. The original draws the others so many pixels from there.
        package var foot: SIMD3<Float> { center - [0, halfHeight, 0] }
    }

    public struct Foliage: Sendable {
        public let atlas: Atlas
        public let sprites: [Sprite]
        public let uvs: [SIMD2<Float>]
    }

    /// The batches of one sector, in a map that keeps them apart.
    package struct Sector: Sendable {
        /// In sectors along X and Z of the original. See ``MapArea/sector(at:)``.
        package let place: SIMD2<Int>
        package let batches: Range<Int>
        /// How many of its textures take half a page: `WorldMap_ChunkHalfPageMaterialCountGet`, by the H that their
        /// names end with. The original drops the sectors with the most of them first.
        package let halfPages: Int
    }

    /// The parts of one sector that add their texture to the picture, such as the pattern on the lighthouse.
    package struct Glow: Sendable {
        /// See ``Sector/place``. Nil in a map that is one piece.
        package let place: SIMD2<Int>?
        package let batches: [Batch]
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
    /// The story of any other map, only with its story.
    package var story: MapStory?
    /// What the menus show. Only a map with its story has it, and the merry-go-round, whose fight can end with
    /// something from the inventory.
    package var menus: MenuAssets?
    /// What the functions of the map can put into it.
    package var objects: MapObjects?
    /// Empty for a map that is one piece.
    package var sectors: [Sector] = []
    /// Only the sewers have some.
    package var water: MapWater?
    /// What of the map shines by itself, sector by sector. Empty for most maps.
    package var glows: [Glow] = []
    /// The part of the world that the map lies in.
    package var area: MapArea?
    /// How fast Harry runs.
    package var runZones = RunZones.normal
    /// What stops the birds in the air.
    package var ceilings = [AirFrames.Ceiling]()
    /// What a map without a story plays: the door that Harry comes through, or the fire of an arena.
    package var ambientSounds: StorySounds?
    /// The light of a map that has one of its own. Everywhere else Harry carries it.
    package var lamp: MapLamp?
    /// Only the boiler room has it.
    package var fire: FireSprites?
    /// The end of the fight on the merry-go-round. Only its arena has it.
    package var finale: CarouselFinale?
    /// The ends of the fights with the Incubator and with the Incubus. Only their arena has them.
    package var ending: IncubatorFinale?, incubusEnding: IncubusFinale?
    /// Where the map was read from, for its voices and for mods that need more of the disc. A map made by hand has none.
    package var disc: Library?
    public let foliage: Foliage?
    public let location: Location
    public let batches: [Batch]
    public let instances: Int
    package var climate = MapClimate(light: .day, weather: .none)
    public var triangles: Int {
        2 * (foliage?.sprites.count ?? 0) + batches.reduce(0) { $0 + ($1.corners.count + $1.overlays.count) / 3 }
    }
    public var chunks: Int { rayGrids.count }
    /// Whether the map is the hall of a boss, with walls and a floor of its own, no sky and no fog. The mall is one
    /// only without its story, which loads all of its rooms.
    package var isArena: Bool { location.isArena && sectors.isEmpty }
}

/// What every map with a story has.
extension MapScene {
    package var events: [MapEvent] { opening?.events ?? cafe?.events ?? story?.events ?? [] }
    package var heroKeys: HeroKeys? { opening?.heroKeys ?? cafe?.heroKeys ?? story?.heroKeys }
    /// Harry's keys for the scene that ends a fight. Only an arena has them.
    package var finaleKeys: HeroKeys? { finale?.heroKeys ?? ending?.heroKeys }
    package var rainSprites: RainSprites? { opening?.rainSprites ?? story?.rainSprites }
    package var sounds: StorySounds? { opening?.sounds ?? cafe?.sounds ?? story?.sounds ?? ambientSounds }
    package var subtitleFont: Atlas? {
        opening?.subtitleFont ?? cafe?.subtitleFont ?? story?.subtitleFont ?? menus?.font
    }
    /// The words for yes and no, in this order.
    package var answers: [String]? { cafe?.answers ?? story?.answers }
    /// The hints after Harry's death, in the order of the files.
    package var tips: [DiscPicture] { cafe?.tips ?? story?.tips ?? [] }

    /// The model of a thing that Harry finds here.
    package func item(_ item: StoryItem) -> ItemModel? { cafe?.items[item] ?? story?.item(item) }

    /// A voice that SD_Call plays, as a WAVE file. A map without its story has them as well.
    package func voice(_ command: Int) -> Data? { try? disc?.voice(command: command) }

    /// Q12 seconds after which the sound driver ends such a voice, a moment after its last word.
    package func voiceTime(_ command: Int) -> Int {
        guard let disc, let clip = try? VoiceClip(command: command, in: disc.program) else { return 0 }

        return clip.time
    }
}

extension Library {
    /// - Parameters:
    ///   - flags: The events that have happened before. The town sounds different later on.
    ///   - language: What the messages, the things and the hints are written in.
    package func map(
        _ location: Location, loadStory: Bool = true, after flags: Set<Int> = [], language: TextLanguage = .english
    ) throws -> MapScene {
        var overlay = try file(location.name.file)
        if location.name == LaterTown.map { LaterTown.setAmbience(in: &overlay, after: flags) }
        let texts = try messages(of: location.name, in: language, english: overlay)
        let area = try MapArea(overlay: overlay, program: program)
        let global = try area.sharedModels.map { try ModelBank(file(path(ofFile: $0)), base: 0) }
        var builder = MapBuilder(library: self)
        var sectors = [MapScene.Sector](), banks = [SIMD2<Int>: ModelBank](), glows = [MapScene.Glow]()
        var grids = [IPDRayGrid]()
        var props = [MapProp]()
        let changes = loadStory && location == .opening
        let files = location.files(withStory: loadStory)
        for id in files ?? self.sectors(of: area) {
            do {
                let chunk = try MapChunk(file("BG/\(id).IPD"))
                grids.append(try IPDRayGrid(chunk.local.data))
                for tree in chunk.trees { try builder.canopy(tree) }
                if files == nil || changes && id == SectorChange.courtyard { builder.beginSector() }
                try builder.add(chunk, global: global)
                if let glow = try glow(of: chunk, global: global, place: files == nil ? area.sector(named: id) : nil) {
                    glows.append(glow)
                }
                if files == nil, let place = area.sector(named: id) {
                    sectors.append(
                        .init(
                            place: place, batches: builder.sectorStart..<builder.batches.count,
                            halfPages: chunk.local.textures.count { $0.hasSuffix("H") }))
                    banks[place] = chunk.local
                }
                for kind in MapProp.Kind.allCases where kind.sector == id && kind.location == location {
                    let leaves = !loadStory && MapProp.Kind.leaving.contains(kind)
                    if !kind.isPlaced || leaves || loadStory && location.hasOwnStory {
                        props.append(try prop(kind, in: chunk.local))
                    } else if !loadStory && MapProp.Kind.start.contains(kind) {
                        // Without its story a map stays as Harry finds it. MapObjects has them in the other stories.
                        try builder.add(kind, in: chunk.local)
                    }
                }
            } catch { throw FormatError("\(id) · \(error.localizedDescription)") }
        }
        guard !builder.batches.isEmpty else { throw FormatError("No map geometry.") }

        if !loadStory && location == .nowhere {
            // The scenes after the last fight show parts of a sector that the arena leaves out.
            for kind in MapProp.Kind.allCases where kind.location == location && !kind.isPlaced {
                guard let sector = kind.sector, files?.contains(sector) == false else { continue }

                props.append(try prop(kind, in: MapChunk(file("BG/\(sector).IPD")).local))
            }
        }
        builder.layer()

        let items = try ModelBank(file("BG/BG_ITEM.PLM"), base: 0)
        if loadStory {
            let kinds = MapProp.Kind.allCases.filter { $0.sector == nil && $0.location == location }
            props += try kinds.map { try prop($0, in: items) }
        }
        let nightmare = try changes ? sectorChange(after: builder, grids: grids, global: global) : nil

        var scene = MapScene(
            opening: location == .opening ? try openingTrack(overlay: overlay, texts: texts) : nil,
            media: try media(of: location, overlay: overlay, loadStory: loadStory),
            cheryl: loadStory && location == .opening ? try cheryl() : nil,
            cameraZones: try CameraZone.decode(overlay), barriers: grids.flatMap(\.barriers), rayGrids: grids,
            props: props, nightmare: nightmare,
            songs: loadStory || location.isArena ? try songs(of: location, overlay: overlay) : [],
            cafe: loadStory && location == .cafe
                ? try CafeTrack(self, overlay: overlay, texts: texts, language: language) : nil,
            ambientSounds: try ambientSounds(of: location, overlay: overlay),
            lamp: lamp(of: location, loadStory: loadStory),
            fire: location == .boilerRoom ? try FireSprites(file("TIM/FIRE.TIM")) : nil, disc: self,
            foliage: try foliage(of: builder), location: location, batches: builder.batches,
            instances: builder.count, climate: try MapClimate(overlay: overlay))
        scene.area = area
        // Map_SpeedZoneTypeGet never looks at the zones of the first map.
        scene.runZones = location == .opening ? .normal : area.runZones
        scene.ceilings = try AirFrames.ceilings(overlay)
        scene.sectors = sectors
        scene.glows = glows
        if !builder.water.isEmpty {
            scene.water = MapWater(corners: builder.water, zones: area.waterZones, sheet: try WaterSheet(self))
        }
        if loadStory && !location.hasOwnStory {
            scene.story = try MapStory(
                location.name, overlay: overlay, texts: texts, language: language, library: self)
            scene.objects = MapObjects(library: self, sectors: banks, shared: global, items: items)
        }
        let hasFinale = !loadStory && location == .carousel
        if hasFinale { scene.finale = try CarouselFinale(self, overlay: overlay, texts: texts) }
        if !loadStory && location == .nowhere {
            scene.ending = try IncubatorFinale(self, overlay: overlay, texts: texts)
            scene.incubusEnding = try IncubusFinale(self, overlay: overlay)
        }
        scene.menus = try MenuAssets(location.name, texts: texts, language: language, in: self)
        return scene
    }

    private func messages(of map: MapName, in language: TextLanguage, english: Data) throws -> MapMessages {
        guard language != .english else { return MapMessages(english) }

        return try MapMessages(file(language.file(of: map)), numberedAs: english)
    }

    private func openingTrack(overlay: Data, texts: MapMessages) throws -> OpeningTrack {
        try OpeningTrack(
            dms: file("ANIM/OPEN.DMS"), animation: file("ANIM/HB_M0S00.ANM"), overlay: overlay, texts: texts,
            font: file("1ST/FONT16.TIM"), bank: file("SND/MAP000.VAB"), baseBank: file("1ST/BASE.VAB"),
            sprites: file("TIM/BG_ETC.TIM"), flame: file("TIM/FLAME.TIM"))
    }

    private func cheryl() throws -> CharacterModel {
        let cheryl = try model("SRL")
        guard cheryl.frameCount >= 56 else { throw FormatError("Missing SRL animation frames.") }

        return cheryl
    }

    /// The crowns of the trees. Nil for a map without any.
    private func foliage(of builder: MapBuilder) throws -> MapScene.Foliage? {
        guard !builder.sprites.isEmpty else { return nil }

        let atlas = try Atlas(file("TIM/BG_ETC.TIM"))
        let uvs = try [(128, 0), (191, 0), (128, 63), (191, 63)].map { try atlas.uv($0.0, $0.1, 2) }
        return .init(atlas: atlas, sprites: builder.sprites, uvs: uvs)
    }

    /// The songs that a map can ask for, all with the reverb of its ambience.
    private func songs(of location: Location, overlay: Data) throws -> [MapMusic] {
        let header = try SoundCatalog.MapHeader(overlay: overlay)
        var numbers = [header.song].compactMap { $0 } + location.name.chosenSongs
        // The doors of some rooms ask for another one.
        let events = location.hasOwnStory ? [] : try MapEvent.decode(overlay)
        for song in events.map(\.song) where SoundCatalog.songs.contains(song) && !numbers.contains(song) {
            numbers.append(song)
        }
        if !location.hasOwnStory {
            let code = try MapCode(overlay: overlay, program: program, executable: executable, map: location.name)
            numbers += code.sceneSongs.filter { !numbers.contains($0) }
        }
        guard !numbers.isEmpty else { return [] }

        let catalog = try soundCatalog()
        return try numbers.map {
            try MapMusic(song: $0, ambience: header.ambience, catalog: catalog, library: self)
        }
    }

    /// The light of an arena that has one of its own. A story changes the light of the last rooms scene by scene.
    private func lamp(of location: Location, loadStory: Bool) -> MapLamp? {
        switch location {
        case .boilerRoom: .boilerRoom
        case .nowhere where !loadStory: .nowhere
        default: nil
        }
    }

    private func ambientSounds(of location: Location, overlay: Data) throws -> StorySounds? {
        switch location {
        case .opening, .cafe: nil
        case .boilerRoom:
            try StorySounds(
                map: file("SND/MAP105.VAB"), base: file("1ST/BASE.VAB"), cues: StorySounds.Cue.boilerRoom)
        case .roof:
            try StorySounds(map: file("SND/MAP405.VAB"), base: file("1ST/BASE.VAB"), cues: StorySounds.Cue.roof)
        case .carousel:
            try StorySounds(
                ambience: SoundCatalog.MapHeader(overlay: overlay).ambience, catalog: soundCatalog(), library: self)
        default: try StorySounds(map: nil, base: file("1ST/BASE.VAB"), cues: StorySounds.Cue.doors)
        }
    }

    /// - Parameter place: Of the sector, in a map that keeps them apart.
    /// - Returns: Nil if nothing there shines.
    private func glow(of chunk: MapChunk, global: ModelBank?, place: SIMD2<Int>?) throws -> MapScene.Glow? {
        var parts = MapBuilder(library: self, way: .shining)
        try parts.add(chunk, global: global)
        return parts.batches.isEmpty ? nil : MapScene.Glow(place: place, batches: parts.batches)
    }

    private func prop(_ kind: MapProp.Kind, in bank: ModelBank) throws -> MapProp {
        // The models of every map borrow the textures of the inventory.
        let folder = kind.sector == nil ? "ITEM" : "BG"
        var parts = MapBuilder(library: self, folder: folder)
        var glows = MapBuilder(library: self, folder: folder, way: .shining)
        try parts.add(kind, in: bank)
        try glows.add(kind, in: bank)
        return MapProp(kind: kind, batches: parts.batches, glows: glows.batches)
    }

    /// Combat Test shows no movies but those that end the fights on the merry-go-round and with the Incubator.
    private func media(of location: Location, overlay: Data, loadStory: Bool) throws -> StoryMedia? {
        if loadStory { return try storyMedia(of: location, overlay: overlay) }

        return switch location {
        case .carousel: try CarouselFinale.media(self, overlay: overlay)
        case .nowhere: try IncubatorFinale.media(self, overlay: overlay)
        default: nil
        }
    }

    /// Nil for a map whose rows bring their movies: ``MapStory/movie(_:)``.
    private func storyMedia(of location: Location, overlay: Data) throws -> StoryMedia? {
        switch location {
        case .opening:
            try storyMedia(movie: "XA/M2_01190.XA", commands: OpeningTrack.voiceCommands(overlay))
        case .cafe: try storyMedia(movie: "XA/M3_02570.XA", commands: CafeTrack.voiceCommands(overlay))
        default: nil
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
        sector.layer()

        let changed = try grids.dropLast() + [IPDRayGrid(data)]
        return SectorChange(
            removed: builder.sectorStart..<builder.batches.count, batches: sector.batches,
            barriers: changed.flatMap(\.barriers), rayGrids: Array(changed))
    }
}

/// A test that fails shows each value of its expectation with all of its parts. A map has far too many. See `World`.
extension MapScene: CustomReflectable {
    public var customMirror: Mirror { Mirror(self, children: []) }
}
