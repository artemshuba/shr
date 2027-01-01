import AtomicBase
import Foundation
import SHCore
import SHRendering
import SH1Assets
import SH1Game
import simd

@MainActor
package final class Stage {
    package let output: RenderStage
    private var scene: AtomicBase.Scene { output.scene }
    private var camera: Node { output.camera }
    private var runtime: SceneRuntime { output.runtime }

    /// Characters have no soft edges, only holes.
    private static let cutout: Float = 0.4
    /// The corner color of a packet that leaves its texture as it is, 0x80 of 255.
    private static let plainColor: Float = 128.0 / 255
    /// By day the crowns keep the light that is painted on them.
    private static let crownNormal = Vertex(position: .zero, color: .zero, uv: .zero).normal
    /// The plain Enhanced look, in linear light.
    private static let ambientLight = SIMD3<Float>(0.70, 0.71, 0.88)

    let harry: CharacterMesh
    let item: CharacterMesh
    /// The name of the model that Harry holds.
    private var equipped: String?
    private var combatAssets: CombatAssets?
    private var enemies = [CharacterMesh]()
    /// The faces of an enemy that only add light, by slot.
    private var glows = [Int: CharacterMesh]()
    private var enemyModels: [Int: String] = [:]
    var visibleEnemies: Int { enemies.count(where: \.isInstalled) }
    private(set) var combatParticles: CombatParticles?
    private(set) var beamMesh: BeamMesh?
    private(set) var hasCombatPalette: Bool?
    private var hasTranslucentBody = false
    private let cherylActor: CharacterMesh
    private var cherylModel: CharacterModel?
    private var foliage: (MapScene.Foliage, MeshComponent)?
    private var crownMaterial: (draw: OpeningDraw, original: TextureAsset)?
    private var lastAngles: ViewAngles?
    /// The finer patterns that a mod has for the current interior, and what they are bound to.
    private var detail: RoomDetail?
    private var detailed = [(material: ShaderMaterial, layer: DeferredTexture)]()
    /// The moving parts of the map. Their corners are around their own origin.
    private var props = [MapProp.Kind: Node]()
    /// The other copies of the parts that a map has many of.
    private var copies = [MapProp.Kind: [Node]]()
    /// The parts that the game moved in the last frame.
    private var moved = Set<MapProp.Kind>()
    /// Whether the parts that the game moves hide the light.
    private var partsCastShadows = true

    private struct SurfaceChoice {
        /// What the mods offer, in the order of the menu.
        var looks = [String]()
        let presetLook: String
        /// The mod whose switch it follows, or nil for a surface without one.
        let mod: String?
        /// `nil` for the original.
        var look: String?
    }
    private var surfaces = [String: SurfaceChoice]()
    /// The surfaces that the mods can draw in other looks.
    package var surfaceNames: [String] { surfaces.keys.sorted() }

    private struct OpeningDraw {
        let shader: ShaderMaterial
        let enhanced: TextureMaterial
        /// What draws it in ``LightingMode/original``.
        var shaderID = OpeningFog.id
        /// How it returns the light of a room. Nil outside.
        var finish: RoomLighting.Finish?
        var surface: (any StreetSurface)?
        var looks = [SurfaceLook]()
        var isPierced = false
        /// Whether it is behind the windows of a room. It keeps the light and fog of the original.
        var isOutside = false
    }

    /// A part of the map that has other normals under the lights of Dynamic and Enhanced. See ``FlatNormals``.
    private struct SmoothedPart {
        let component: MeshComponent
        let original, lit: Mesh

        @MainActor func light(_ mode: LightingMode) { component.mesh = mode == .original ? original : lit }
    }

    /// A picture of the disc on the surfaces of the map.
    private struct Sheet {
        let atlas: Atlas
        let image: TextureAsset
        let cutouts: CutoutMap?
    }

    private var openingMaterials: [OpeningDraw] = []
    /// See ``sheet(of:named:)``.
    private var sheets: [String: Sheet] = [:]
    private var smoothedParts = [SmoothedPart]()
    private var particles: FogParticles?
    private var streetBarriers: [StreetBarrier]?
    /// The new fog can take the place of the old one wherever a map has any.
    package var supportsLayeredFog: Bool { hasFog && supportsEnhancedLighting }
    /// A prototype for the combat test's street.
    package var supportsDynamicLighting: Bool { isPractice && arena == nil && supportsEnhancedLighting }
    package var supportsEnhancedLighting: Bool { map != nil && runtime.renderer is MetalRenderer }

    private var fogMode = FogMode.original
    /// Whether Harry is in a room that has no lights of its own. Enhanced gives his flashlight another look there, see
    /// ``FlashlightLook/room``.
    private var isIndoors = false
    /// Whether such a room has the light of the day. Enhanced has a thinner fog there. See
    /// ``MapEnvironment/roomFogDensity``.
    private var isInDayRoom = false
    private var lightingMode = LightingMode.original { didSet { setColorPrecision() } }
    private var shadowStyle = ShadowStyle.soft
    /// The sky of a mod, while it is drawn.
    private var sky: StreetSky?
    private var mapBackground: SceneBackground?
    /// The light behind the end of an arena. Nil in any other map.
    private var arenaLight: OpeningLight?
    private var lights: StreetLights?
    private var roomLights: RoomLights?
    /// The lights that belong to the map, in ``LightingMode/enhanced``.
    private var pitLights: PitLights?
    private var nowhereLights: NowhereLights?
    /// Whether Combat Test shows its dark version of the street.
    private var isNight = false
    /// Draws the night in ``LightingMode/original``. The other modes have lights.
    private var night: NightStreet?
    private var hasNightShaders = false
    private(set) var lensFlare: LensFlareMesh?
    private var lampOcclusion: LampOcclusion?
    /// Who stands on the street in this frame. Only the lens flare asks.
    private var bodies: [LampOcclusion.Body] = []
    /// Where the camera of this frame stands in the space of the renderer. Nil for one that the original does not have.
    private var lens: (view: CameraView, fov: Float)?
    /// Building one smooths the normals, so keep them by model.
    private var glowSkins = [String: CharacterSkin]()
    private var skins: [String: CharacterSkin] = [:]
    /// The characters and weapons that take no fog color.
    private var maskedBodies = Set<ObjectIdentifier>()
    /// Whether the map has fog that the player can change.
    package private(set) var hasFog = true
    /// The street of the combat test has a dark version. An arena is always dark.
    package var supportsNight: Bool { isPractice && arena == nil && hasCombatPalette == true }
    /// The light of the current map, if Harry does not carry it.
    private var fixedLamp: NightStreet.Lamp?
    private var hasLitStreet = false
    private var hasLitSurface = false
    private var hasLitRoom = false
    private var hasDetailShader = false
    /// What the brightness of the options adds to the picture, in 8-bit levels. The next frame shows it.
    package var screenLift = Int(NightStreet.brightness) {
        didSet { if screenLift != oldValue, arenaLight != nil, lightingMode != .enhanced { setMapBackground() } }
    }
    /// The wind of the mods in the last frame, for the snow of ``World``.
    package var wind: AirFlow? { mods.wind }
    /// The mods that the current location can use, by ``StreetMod/id``. All of them are off at first.
    package var modIDs: [String] {
        guard let map, runtime.renderer is MetalRenderer else { return [] }

        let ids = mods.ids(in: map.location, combat: hasFights)
        return ids + Set([draft?.mod, detail?.mod].compactMap(\.self)).subtracting(ids).sorted()
    }
    private var mods: StreetMods
    private var map: MapScene?
    /// Whether Harry can use a weapon here: in the practice encounter, and in the maps where the story hands him one.
    private var hasFights: Bool {
        combatAssets != nil && (isPractice || map?.story != nil || map?.cafe != nil)
    }
    /// The current map if a boss fights there. Such a hall is dark and has a roof.
    private var arena: MapScene?
    /// The light of the current map if a mod describes it. The others share the light of the streets.
    private var room: RoomLighting?
    /// Measured when Enhanced is first chosen.
    private var roomLight: LitRoom.Light?
    private var roomBatches = [MapScene.Batch]()
    /// Who stands in the light of the room in this frame.
    private var roomShades = [RoomShade]()
    /// Where the bodies that cover nothing are, for the order of the blood.
    private var bodiesWithoutCover = [SIMD3<Float>]()
    private var draft: RoomDraft?
    private var draftSnow: DraftSnow?
    private var showsDraft = false
    private let rooms: [any RoomMod]
    /// The player's own pictures. Only the mods read them. New ones count from the next ``install(_:)``.
    package var pictures: PictureFolders
    private var snow: Snowfall?
    private var rain: Rainfall?
    private var mapParticles: ParticleMesh?
    private var water: WaterMesh?
    private var televisions: TelevisionMesh?
    private var ground: PaintedGroundMesh?
    private var screenShapes: ScreenShapeMesh?
    private var insects: InsectSwarm?
    private var glass: GlassMesh?
    private var closeUp: CloseUpMesh?
    private var flame: LighterSprite?
    private var fire: LighterFire?
    private var shade: ScreenShade?
    /// Lies over all other layers of the picture.
    private var fade: ScreenShade?
    /// Only in the last room.
    private var afterimageLayer: AfterimageLayer?
    private var softFocus: SoftFocusLayer?
    private var flameMotion = FlameMotion()
    /// The light of the streets, which fades in the alley.
    private var light = OpeningLight.street
    private var pitFire: PitFireMesh?
    /// What drips from the Split Head.
    private var drool: DroolMesh?
    /// The acid of the Twinfeeler and the marks of its digging.
    private var twinfeeler: TwinfeelerMesh?
    /// The lightning and the halo of the last boss.
    private var storm: StormMesh?
    private var pitFlame: PitFlame?
    private var pitEmbers: PitEmberMesh?
    /// The figures of a scene by their models and numbers.
    private var actors = [String: CharacterMesh]()
    /// The faces of figures that only add light, by the same names.
    private var actorGlows = [String: CharacterMesh]()
    /// The figures that mix with the picture behind them.
    private var veils = [String: VeiledBody]()
    /// Whether a scene has a haze in a map that has none.
    private var isHazy = false
    /// Harry's keys that only this map has. A scene can load others.
    private var heroKeys: HeroKeys?
    /// Those of the scenes. In an arena Harry's other keys have the numbers of the opening.
    private var sceneKeys: HeroKeys?
    private var mapNode: Node?
    /// Asks for the shader of ``LampRoom``. It is there only in Enhanced, because the other modes would look different
    /// with a lit material in the picture.
    private var lampRoomWarmup: Node?
    /// Nil for a map that is one piece.
    private var sectors: SectorNodes?
    /// Everything that the functions of the map have put into it so far.
    private var objects = [PlacedObject: Node]()
    /// Their surfaces, for those that have been there while the flashlight was on.
    private var objectShapes = [PlacedObject: StreetRay]()
    private var objectModels: MapObjects?
    /// Whether the tables of the map choose its light. See ``MapStory``.
    private var hasPresets = false
    /// What the nightmare removes from the courtyard, and what it puts there.
    private var oldSector, newSector: Node?
    /// Whether the map has the practice encounter. The story brings the same assets for its nightmare.
    private var isPractice = false
    // Keep the café's 270 m disc offset out of the view-projection transform.
    // Losing low bits here can bury even a biased decal in the wall or floor.
    private var renderOrigin = SIMD3<Float>.zero

    /// - Parameter pictures: The player's own pictures, which the mods get.
    package init(
        mods: [any StreetMod] = [], rooms: [any RoomMod] = [], pictures: PictureFolders = PictureFolders(),
        tick: @escaping @MainActor (Double) -> Void
    ) throws {
        self.mods = try StreetMods(mods)
        self.rooms = rooms
        self.pictures = pictures
        output = try RenderStage(tick: tick)
        harry = CharacterMesh(parent: output.scene.root)
        item = CharacterMesh(parent: output.scene.root)
        cherylActor = CharacterMesh(parent: output.scene.root)
        // Original SH1 uses authored lighting without character shadows.
        scene.renderSettings.shadow.isEnabled = false
        if let metal = runtime.renderer as? MetalRenderer {
            try OpeningFog.register(on: metal, shaders: self.mods.shaders)
            try Rainfall.register(on: metal)
            try InsectSwarm.register(on: metal)
            try LighterFire.register(on: metal)
            try ScreenShade.register(on: metal)
            try AfterimageLayer.register(on: metal)
            try SoftFocusLayer.register(on: metal)
            try PitFireMesh.register(on: metal)
            try PitFlame.register(on: metal)
            try PitSurface.register(on: metal)
            try LampRoom.register(on: metal)
            try TwinfeelerMesh.register(on: metal)
            try StormMesh.register(on: metal)
        }
    }

    /// - Parameters:
    ///   - sample: A pose that the character shows.
    private func installActor(
        _ model: CharacterModel, mesh character: CharacterMesh, posed sample: PoseSample
    ) {
        let atlas = model.atlas
        let image = TextureAsset(atlas)
        character.castsShadows = !model.translucent
        if model.masked {
            maskedBodies.insert(ObjectIdentifier(character))
        } else {
            maskedBodies.remove(ObjectIdentifier(character))
        }
        // Only the original light takes the normals of the disc as they are.
        let isOriginal = lightingMode == .original
        let skin = isOriginal ? model.skin : model.litSkin(posed: sample)

        // The other modes have no material for a body that lets the street through.
        if night != nil || isNight && hasNightShaders && model.translucent {
            let material = NightStreet.body(
                image: image, as: model.translucent ? .translucentBody : .body, opacityThreshold: Self.cutout)
            character.install(skin, material: material, jointOrigins: true)
            return
        }

        if model.translucent && hasTranslucentBody {
            let material = TranslucentBody.material(
                image: image, fog: hasFog && fogMode != .off, opacityThreshold: Self.cutout)
            character.install(skin, material: material)
            return
        }

        let original = TextureMaterial(
            diffuse: .generated(image), lightingEnabled: false,
            opacityThreshold: Self.cutout, cullMode: .none)
        let foggy = OpeningFog.material(
            original, image: image, enabled: fogMode != .off, actor: true, masked: model.masked)
        light(actor: foggy)
        light.apply(to: foggy, enhanced: lightingMode == .enhanced, masked: model.masked)
        character.install(skin, material: foggy)
    }

    /// Replace the location as one scene subtree. Drop previous material and
    /// actor references before constructing any of the new map's render state.
    package func install(_ world: World) {
        let map = world.map
        clearOutdoorFog()
        clearLighting()
        isNight = false
        night = nil
        maskedBodies.removeAll()
        lensFlare = nil
        lampOcclusion = nil
        shadowStyle = .soft
        mods.clear()
        self.map = map
        arena = map.isArena ? map : nil
        room = rooms.lazy.compactMap { $0.lighting(of: map.location) }.first
        roomLight = nil
        roomBatches = room == nil ? [] : map.batches + map.props.filter { $0.kind == .window }.flatMap(\.batches)
        draft = room == nil ? nil : rooms.lazy.compactMap { $0.draft(in: map.location) }.first
        showsDraft = false
        detail = roomDetail(of: map.location, pictures: pictures.rooms)
        detailed.removeAll()
        surfaces.removeAll()
        props.removeAll()
        copies.removeAll()
        moved.removeAll()
        partsCastShadows = true
        objects.removeAll()
        objectShapes.removeAll()
        objectModels = map.objects
        hasPresets = map.story != nil && !world.isPractice
        mapNode?.removeFromParent()
        harry.clear()
        cherylActor.clear()
        keepFigures(covering: [], glowing: [], blending: [])
        isHazy = false
        item.clear()
        equipped = nil
        enemies.indices.forEach(clearEnemy)
        enemyModels.removeAll()
        light = .street
        combatAssets = world.combatAssets
        isPractice = world.isPractice
        cherylModel = map.cheryl
        heroKeys = map.heroKeys
        sceneKeys = map.heroKeys ?? map.finaleKeys
        hasFog = arena == nil
        streetBarriers = supportsLayeredFog ? map.barriers : nil
        let root = Node(name: map.location.title)
        renderOrigin =
            switch map.location {
            case .opening: [0, 0, -160]
            case .cafe: [0, 0, -270]
            case .town: .zero
            case .boilerRoom: FirePit.center
            case .mall where arena != nil: [122, 0, -140]
            case .roof where arena != nil: [-120, 0, -104]
            case .carousel where arena != nil: [20, 0, -100]
            case .nowhere where arena != nil: NowhereLights.middle
            default: Self.middle(of: map)
            }
        fixedLamp = map.lamp.map {
            NightStreet.Lamp(position: $0.position - renderOrigin, direction: $0.direction)
        }
        camera.getComponent(CameraComponent.self)?.near = map.sectors.isEmpty ? 0.05 : 0.01
        let hasSnow = map.location.hasSnow || map.location == .nowhere
        if combatAssets != nil || hasSnow, hasCombatPalette == nil, let metal = runtime.renderer as? MetalRenderer {
            hasCombatPalette = (try? CombatPalette.register(on: metal)) ?? false
            hasTranslucentBody = (try? TranslucentBody.register(on: metal)) != nil
        }
        installGeometry(map, under: root)
        installFoliage(map.foliage, under: root)
        if combatAssets != nil, hasTranslucentBody { ShaderWarmup.add([TranslucentBody.id], to: root) }
        beamMesh = combatAssets.map {
            BeamMesh(parent: root, atlas: $0.beamAtlas, programmable: hasCombatPalette == true)
        }
        combatParticles = combatAssets.map {
            CombatParticles(parent: root, atlas: $0.effects, programmable: hasCombatPalette == true)
        }
        // The last scene of the last room is out in the snow.
        snow = hasSnow ? Snowfall(parent: root, programmable: hasCombatPalette == true) : nil
        draftSnow = draft.map { DraftSnow($0, map: map, parent: root) }
        rain = map.rainSprites.map { Rainfall(parent: root, sprites: $0) }
        mapParticles = map.story?.particleSheets.map { ParticleMesh(parent: root, sheets: $0) }
        water = map.water.map { WaterMesh(parent: root, water: $0, origin: renderOrigin) }
        televisions = map.story?.televisionSheets.map { TelevisionMesh(parent: root, sheets: $0) }
        ground = map.story?.groundSheet.map { PaintedGroundMesh(parent: root, sheet: $0) }
        screenShapes = map.story?.drawsShapes == true ? ScreenShapeMesh(parent: root) : nil
        insects = map.opening.map { InsectSwarm(parent: root, sprites: $0.insectSprites) }
        glass = map.cafe.map { GlassMesh(parent: root, picture: $0.glass) }
        closeUp = map.events.isEmpty ? nil : CloseUpMesh(parent: root) { map.item($0) }
        flame = map.opening.map { LighterSprite(parent: root, picture: $0.flame) }
        fire = map.opening != nil ? LighterFire(parent: root) : nil
        flameMotion = FlameMotion()
        shade = map.opening != nil || map.finale != nil ? ScreenShade(parent: root) : nil
        let metal = map.story == nil ? nil : runtime.renderer as? MetalRenderer
        afterimageLayer = metal.flatMap { AfterimageLayer(parent: root, renderer: $0) }
        softFocus = metal.flatMap { SoftFocusLayer(parent: root, renderer: $0) }
        fade = runtime.renderer is MetalRenderer ? ScreenShade(parent: root, isLast: true) : nil
        pitFire = (map.fire ?? map.story?.fireSprites).map { PitFireMesh(parent: root, sprites: $0) }
        drool = map.lamp == nil ? nil : combatAssets.map { DroolMesh(parent: root, sprites: $0.drool) }
        let hasAcid = map.location == .mall || map.location == .roof
        twinfeeler = hasAcid ? combatAssets.map { TwinfeelerMesh(parent: root, assets: $0.twinfeeler) } : nil
        storm =
            map.location == .nowhere
            ? combatAssets.map { StormMesh(parent: root, assets: $0) } : nil
        pitFlame = map.fire != nil ? PitFlame(parent: root) : nil
        pitEmbers = map.fire != nil ? PitEmberMesh(parent: root) : nil
        // The room would be black for a moment when Enhanced begins.
        if arena != nil { ShaderWarmup.add([PitSurface.id], to: root, blending: .fallbackSurface) }
        lampRoomWarmup = arena == nil ? Node(name: "Lamp room") : nil
        if let lampRoomWarmup {
            // Registered together with Enhanced, which also shows this node.
            let looks = hasPaintedLooks ? [LitSurface.id, LitSurface.lampID] : []
            ShaderWarmup.add([LampRoom.id] + looks, to: lampRoomWarmup, blending: .fallbackSurface)
            lampRoomWarmup.isVisible = lightingMode == .enhanced
            root.addChild(lampRoomWarmup)
        }
        scene.root.addChild(root)
        mapNode = root
        arenaLight = arena == nil ? nil : OpeningLight(night: map.lamp?.environment ?? .fire)
        setMapBackground()
        scene.renderSettings.fog = MapEnvironment.openingFog(enabled: false)
    }

    /// Nothing hides the end of an arena, and the grey of the brightness screen lies over the emptiness around it.
    private func setMapBackground() {
        arenaLight?.adjust(to: screenLift)
        let color = arenaLight?.background ?? OpeningFog.background
        let background = SceneBackground.color(Vector3(color.x, color.y, color.z))
        mapBackground = background
        scene.environment.background = background
    }

    private struct SurfaceGroup {
        let corners: [MapScene.Corner]
        var street: (any StreetSurface)?
        /// How it returns the light of a room, and the pattern that a mod lays over it.
        var finish: RoomLighting.Finish?
        var detail: RoomDetail.Surface?
        /// Whether the picture has holes where the corners show it.
        var hasHoles = true
        var castsShadows = true
        /// See ``PitLights/Parts/pierced``.
        var isPierced = false
        /// Whether it is behind the windows of a room.
        var isOutside = false

        static func groups(_ parts: PitLights.Parts) -> [SurfaceGroup] {
            [
                SurfaceGroup(corners: parts.solid),
                SurfaceGroup(corners: parts.pierced, isPierced: true),
                SurfaceGroup(corners: parts.floor, castsShadows: false),
            ].filter { !$0.corners.isEmpty }
        }

        /// Keeps the triangles without holes apart.
        func split(by cutouts: CutoutMap?) -> [SurfaceGroup] {
            guard let cutouts else { return [self] }

            let (solid, cutout) = cutouts.split(corners)
            return [(solid, false), (cutout, true)].filter { !$0.0.isEmpty }.map { corners, hasHoles in
                SurfaceGroup(
                    corners: corners, street: street, finish: finish, detail: detail, hasHoles: hasHoles,
                    isOutside: isOutside)
            }
        }

        /// Keeps the triangles behind the windows apart.
        func split(by view: WindowView?) -> [SurfaceGroup] {
            guard let view else { return [self] }

            let (inside, outside) = view.split(corners)
            return [(inside, false), (outside, true)].filter { !$0.0.isEmpty }.map { corners, isOutside in
                SurfaceGroup(corners: corners, street: street, finish: finish, detail: detail, isOutside: isOutside)
            }
        }
    }

    /// Keep a ready-to-switch standard material for every draw, including pages without detail maps.
    static func litTexture(_ original: TextureMaterial, hasHoles: Bool = true) -> TextureMaterial {
        TextureMaterial(
            diffuse: original.diffuseTexture, specularStrength: 0.1, roughness: 0.9,
            opacityThreshold: hasHoles ? original.opacityThreshold : 0, cullMode: original.cullMode)
    }

    /// Another node with the same meshes and materials.
    private static func copy(of node: Node) -> Node {
        let copy = Node(name: node.name)
        for child in node.children {
            guard let part = child.getComponent(MeshComponent.self) else { continue }

            let twin = MeshComponent(mesh: part.mesh)
            twin.material = part.material
            twin.depthBias = part.depthBias
            twin.castsShadows = part.castsShadows
            let shape = Node(name: child.name)
            shape.addComponent(twin)
            copy.addChild(shape)
        }
        return copy
    }

    /// The middle of the sectors of a map, on the ground.
    private static func middle(of map: MapScene) -> SIMD3<Float> {
        guard !map.sectors.isEmpty else { return .zero }

        let sum = map.sectors.reduce(SIMD2<Float>.zero) { $0 + SIMD2(Float($1.place.x), Float($1.place.y)) + 0.5 }
        let middle = sum / Float(map.sectors.count) * MapArea.sectorSize
        return [middle.x.rounded(), 0, -middle.y.rounded()]
    }

    /// Without a reflection. The disc smooths normals around hems and cuffs until they face away from the camera, and
    /// the sky would shine there as a gray rim.
    ///
    /// Gfx_MeshDraw leaves out what faces away. A triangle in the fold of an elbow turns inside out, and the engine would
    /// light its back as black.
    private static func litActor(_ original: TextureMaterial) -> TextureMaterial {
        let material = litTexture(original)
        material.specularStrength = 0
        material.cullMode = .back
        return material
    }

    private func streetMaterial(
        _ original: TextureMaterial, image: TextureAsset, atlas: Atlas, group: SurfaceGroup
    ) -> ShaderMaterial {
        let surface = group.street
        let material = OpeningFog.material(original, image: image, enabled: true)
        let looks = surface?.prepare(material, atlas: atlas, cullMode: original.cullMode) ?? []
        if let surface {
            var choice =
                surfaces[surface.name]
                ?? SurfaceChoice(presetLook: surface.presetLook, mod: mods.switchID(of: surface.name))
            choice.looks += looks.map(\.name).filter { !choice.looks.contains($0) }
            surfaces[surface.name] = choice
        }
        var draw = OpeningDraw(
            shader: material, enhanced: Self.litTexture(original, hasHoles: group.hasHoles), finish: group.finish,
            surface: surface, looks: looks, isPierced: group.isPierced, isOutside: group.isOutside)
        if let pattern = group.detail {
            // Keeps the slot until a mod is on.
            material.textures.append(contentsOf: material.textures.prefix(1))
            material.parameters.vector4.y = pattern.mode == .replaceColor ? 1 : 0
            draw.shaderID = RoomDetail.shaderID
            material.shaderID = draw.shaderID
            detailed.append((material, pattern.layer))
        }
        openingMaterials.append(draw)
        return material
    }

    private func installGeometry(_ map: MapScene, under root: Node) {
        let interior = room != nil || detail != nil ? RoomSurfaces(room, detail: detail) : nil
        let hasSurfaces = arena == nil && interior == nil && runtime.renderer is MetalRenderer
        let street = StreetSurfaces(hasSurfaces ? mods.surfaces(of: map, pictures: pictures.streets) : [])
        func add(_ batch: MapScene.Batch, under node: Node, view: WindowView? = nil) {
            install(batch, under: node, origin: renderOrigin) { corners in
                if let interior {
                    return interior.groups(corners, batch: batch).map {
                        SurfaceGroup(corners: $0.corners, finish: $0.finish, detail: $0.detail)
                    }
                }
                if arena != nil {
                    return SurfaceGroup.groups(PitLights.split(corners, atlas: batch.atlas))
                }
                return street.groups(corners, batch: batch).flatMap {
                    SurfaceGroup(corners: $1, street: $0).split(by: view)
                }
            }
        }

        let change = map.nightmare
        oldSector = change.map { _ in Node(name: "Courtyard") }
        newSector = change.map { _ in Node(name: "Nightmare") }
        newSector?.isVisible = false
        sectors = map.sectors.isEmpty ? nil : SectorNodes(map, under: root)
        for sector in map.sectors {
            let view = WindowView(from: sector.place, of: map.location)
            for batch in map.batches[sector.batches] { add(batch, under: sectors?[sector.place] ?? root, view: view) }
        }
        for (index, batch) in map.batches.enumerated() where map.sectors.isEmpty {
            add(batch, under: change?.removed.contains(index) == true ? oldSector ?? root : root)
        }
        for glow in map.glows {
            let node = glow.place.flatMap { sectors?[$0] } ?? root
            for batch in glow.batches { installGlow(batch, under: node, origin: renderOrigin) }
        }
        for batch in change?.batches ?? [] { add(batch, under: newSector ?? root) }
        for node in [oldSector, newSector] {
            if let node { root.addChild(node) }
        }

        for prop in map.props {
            let node = Node(name: "\(prop.kind)")
            node.isVisible = false
            for batch in prop.batches where prop.kind.isPlaced { add(batch, under: node) }
            for batch in prop.batches where !prop.kind.isPlaced {
                install(batch, under: node, origin: .zero) {
                    if arena != nil {
                        return SurfaceGroup.groups(PitLights.split($0, atlas: batch.atlas, isMoving: true))
                    }
                    // A part that moves can share its page with the street.
                    return street.groups($0, batch: batch).map { SurfaceGroup(corners: $1, street: $0) }
                }
            }
            for batch in prop.glows { installGlow(batch, under: node) }
            root.addChild(node)
            props[prop.kind] = node
        }
    }

    /// Batches of several sectors can show one picture of the disc, which then stays one texture.
    private func sheet(of atlas: Atlas, named name: String) -> Sheet {
        if let known = sheets[name], known.atlas == atlas { return known }

        // A room and the arena have shaders of their own, which look for the holes themselves.
        let sheet = Sheet(
            atlas: atlas, image: TextureAsset(atlas, isSmooth: true),
            cutouts: room != nil || arena != nil ? nil : CutoutMap(atlas))
        sheets[name] = sheet
        return sheet
    }

    /// In every ``LightingMode`` it adds its colors to the picture, without light and fog.
    private func installGlow(_ batch: MapScene.Batch, under root: Node, origin: SIMD3<Float> = .zero) {
        let atlas = batch.atlas, color = Self.plainColor
        let image = TextureAsset(atlas)
        let vertices = (batch.corners + batch.overlays).map { corner in
            let point = corner.position - origin
            return Vertex(
                position: Vector3(point.x, point.y, point.z), color: Vector3(color, color, color),
                uv: Vector2(corner.uv.x, corner.uv.y))
        }
        let part = MeshComponent(mesh: Mesh(vertices: vertices))
        if hasCombatPalette == true {
            part.material = ShaderMaterial(
                shaderID: CombatPalette.beamID, parameters: ShaderMaterialParameters([SIMD4(1, 0, 0, 0)]),
                textures: [.generated(image, colorEncoding: .linear)],
                fallbackLightingEnabled: false, rasterBlendMode: .alphaBlend, cullMode: .back)
        } else {
            part.material = TextureMaterial(
                diffuse: .generated(image), lightingEnabled: false, blendMode: .additive, cullMode: .back)
        }
        part.castsShadows = false
        let node = Node(name: "\(batch.texture) glow")
        node.addComponent(part)
        root.addChild(node)
    }

    /// - Parameters:
    ///   - origin: The point of the corners' space that becomes the origin of `root`.
    ///   - groups: Splits corners by the surface that they show.
    private func install(
        _ batch: MapScene.Batch, under root: Node, origin: SIMD3<Float>,
        groups: ([MapScene.Corner]) -> [SurfaceGroup]
    ) {
        let atlas = batch.atlas
        let sheet = sheet(of: atlas, named: batch.texture), image = sheet.image
        // LM packets already have CCW winding after import. A street sign
        // has separate coplanar faces for its lettering and plain backing.
        let diffuse = TextureReference.generated(image)
        let original = TextureMaterial(
            diffuse: diffuse, lightingEnabled: false, usesVertexColor: true,
            opacityThreshold: CutoutMap.threshold, cullMode: .back)
        let layers = batch.layers.sorted { $0.key < $1.key }.map { ($0.value, MeshDepthBias.layer($0.key)) }
        for (corners, bias) in layers + [(batch.overlays, .decal)] where !corners.isEmpty {
            for group in groups(corners).flatMap({ $0.split(by: sheet.cutouts) }) {
                let node = Node(name: batch.texture)
                let coordinates = group.street?.coordinates(group.corners, atlas: atlas)
                let vertices = group.corners.enumerated().map { index, corner in
                    let v = corner.position - origin, n = corner.normal
                    let layer =
                        group.street == nil
                        ? group.detail?.coordinates(corner, atlas) ?? .zero : coordinates?[index] ?? corner.uv
                    return Vertex(
                        position: Vector3(v.x, v.y, v.z),
                        color: group.street?.color(at: corner.position) ?? Vector3(1, 1, 1),
                        normal: Vector3(n.x, n.y, n.z),
                        uv: Vector2(corner.uv.x, corner.uv.y),
                        uv1: Vector2(layer.x, layer.y))
                }
                let mesh = Mesh(vertices: vertices)
                let part = MeshComponent(mesh: mesh)
                // What is behind a window keeps the light of the original.
                if !group.isOutside, let limited = FlatNormals.limit(vertices) {
                    let smoothed = SmoothedPart(component: part, original: mesh, lit: Mesh(vertices: limited))
                    smoothed.light(lightingMode)
                    smoothedParts.append(smoothed)
                }
                part.depthBias = bias
                part.castsShadows = group.castsShadows
                part.material = streetMaterial(original, image: image, atlas: atlas, group: group)
                node.addComponent(part)
                root.addChild(node)
            }
        }
    }

    /// Prepares the shader that shows the patterns. Without it, the room keeps the textures of the disc.
    private func roomDetail(of location: Location, pictures directory: URL?) -> RoomDetail? {
        guard let detail = rooms.lazy.compactMap({ $0.detail(of: location, pictures: directory) }).first,
            let metal = runtime.renderer as? MetalRenderer
        else { return nil }

        if !hasDetailShader {
            guard (try? RoomDetail.register(on: metal)) != nil else { return nil }
            hasDetailShader = true
        }
        return detail
    }

    private func updateSectors(harry: SIMD2<Float>?, camera: CameraPose) {
        let eye = SIMD2(camera.position.x, camera.position.z)
        sectors?.update(harry: harry ?? eye, camera: eye, hasFog: fogMode != .off)
    }

    /// Map_WorldObjectsUpdate. A thing that has gone keeps its node, because most of them come back.
    private func updateObjects(_ shown: [PlacedObject]) {
        for (object, node) in objects where node.isVisible && !shown.contains(object) { node.isVisible = false }
        for object in shown {
            let node = objects[object] ?? install(object)
            if node?.isVisible == false { node?.isVisible = true }
        }
    }

    private func install(_ object: PlacedObject) -> Node? {
        guard let mapNode, let objectModels else { return nil }

        // Its materials join those of the map.
        leaveNightStreet()
        let node = Node(name: object.model), first = openingMaterials.count
        for batch in objectModels.batches(of: object) {
            install(batch, under: node, origin: renderOrigin) { [SurfaceGroup(corners: $0)] }
        }
        for batch in objectModels.glows(of: object) { installGlow(batch, under: node, origin: renderOrigin) }
        for draw in openingMaterials[first...] {
            light(draw)
            applyLight(to: draw.shader)
            draw.shader.parameters.vector0.w = fogMode != .off ? 1 : 0
        }
        mapNode.addChild(node)
        objects[object] = node
        return node
    }

    private func shape(of object: PlacedObject) -> StreetRay {
        if let shape = objectShapes[object] { return shape }

        let shape = StreetRay(objectModels?.batches(of: object) ?? [])
        objectShapes[object] = shape
        return shape
    }

    private func updateSector(isChanged: Bool) {
        guard let newSector, newSector.isVisible != isChanged else { return }

        newSector.isVisible = isChanged
        oldSector?.isVisible = !isChanged
    }

    /// - Parameter shown: The parts that stand at their own places.
    private func updateProps(_ shown: Set<MapProp.Kind>, wheelchair: Wheelchair?, pit: FirePit?) {
        for (kind, node) in props where kind.isPlaced && node.isVisible != shown.contains(kind) {
            node.isVisible.toggle()
        }
        if let pit {
            place(.pitWheel, at: FirePit.wheel, turn: simd_quatf(angle: -pit.wheelYaw, axis: [0, 1, 0]))
            place(.pitSphere, at: FirePit.sphere, turn: simd_quatf(angle: -pit.sphereYaw, axis: [0, 1, 0]))
        }
        if let wheelchair, wheelchair.isPresent {
            place(.wheel, at: Wheelchair.position, turn: wheelchair.rotation)
        } else {
            props[.wheel]?.isVisible = false
        }
    }

    /// Shows a part that the game moves.
    private func place(_ kind: MapProp.Kind, at point: SIMD3<Float>, turn: simd_quatf) {
        guard let node = props[kind] else { return }

        place(node, at: point, turn: turn)
    }

    /// Shows every copy of the parts that a map has many of, and hides those that have gone.
    private func place(_ parts: [MovingPart]) {
        let groups = Dictionary(grouping: parts, by: \.kind)
        for kind in moved.subtracting(groups.keys) {
            for node in [props[kind]].compactMap(\.self) + copies[kind, default: []] { node.isVisible = false }
        }
        moved = Set(groups.keys)
        for (kind, places) in groups {
            guard let node = props[kind] else { continue }

            while copies[kind, default: []].count < places.count - 1 {
                let copy = Self.copy(of: node)
                node.parent?.addChild(copy)
                copies[kind, default: []].append(copy)
            }
            for (copy, part) in zip([node] + copies[kind, default: []], places) {
                place(copy, at: part.position, turn: part.rotation)
            }
        }
    }

    /// A scene lights its picture from behind the horses, which throw no shadows in the original.
    private func shadeParts(night: NightLight?) {
        let castsShadows = night?.lamp == nil
        guard partsCastShadows != castsShadows, !copies.isEmpty else { return }

        partsCastShadows = castsShadows
        let nodes = copies.keys.compactMap { props[$0] } + copies.values.joined()
        for node in nodes.flatMap(\.children) {
            node.getComponent(MeshComponent.self)?.castsShadows = castsShadows
        }
    }

    private func place(_ node: Node, at point: SIMD3<Float>, turn: simd_quatf) {
        node.isVisible = true
        let position = point - renderOrigin
        node.position = Vector3(position.x, position.y, position.z)
        node.orientation = Quaternion(axis: Vector3(turn.axis.x, turn.axis.y, turn.axis.z), angle: turn.angle)
    }

    /// Rebind both lighting paths without changing the billboard anchors or their night normals.
    private func refreshFoliage() {
        guard let (layer, part) = foliage, let (draw, original) = crownMaterial else { return }
        let override = mods.foliageTexture
        let image = override ?? original
        draw.shader.textures[0] = .generated(image, colorEncoding: .linear)
        draw.enhanced.diffuseTexture = .generated(image)
        let inset = SIMD2<Float>(0.5 / Float(image.width), 0.5 / Float(image.height))
        let end = SIMD2<Float>.one - inset
        let coords = override == nil ? layer.uvs : [inset, [end.x, inset.y], [inset.x, end.y], end]
        let indices = [0, 1, 2, 2, 1, 3]
        part.mesh.mutateVertices { vertices in
            for index in vertices.indices {
                let uv = coords[indices[index % 6]]
                vertices[index].uv = Vector2(uv.x, uv.y)
            }
        }
    }

    private func installFoliage(_ layer: MapScene.Foliage?, under root: Node) {
        foliage = nil
        crownMaterial = nil
        lastAngles = nil
        if let layer {
            let node = Node(name: "Tree crowns")
            let a = layer.atlas
            let texture = TextureAsset(a)
            // Where each corner of the diamond points, for the flashlight.
            let corners = [Vector2(0, 1), Vector2(1, 0), Vector2(-1, 0), Vector2(0, -1)]
            let vertices = layer.sprites.flatMap { sprite in
                let anchor = sprite.anchor - renderOrigin
                return [0, 1, 2, 2, 1, 3].map { i in
                    Vertex(
                        position: .zero, color: Vector3(anchor.x, anchor.y, anchor.z),
                        uv: Vector2(layer.uvs[i].x, layer.uvs[i].y), uv1: corners[i])
                }
            }
            let part = MeshComponent(mesh: Mesh(vertices: vertices))
            // The crowns turn with the camera, and their shadows would crawl along the road.
            part.castsShadows = false
            let original = TextureMaterial(
                diffuse: .generated(texture), lightingEnabled: false,
                opacityThreshold: 0.45, cullMode: .none)
            let foggy = OpeningFog.material(original, image: texture, enabled: true)
            // Billboards rotate with the camera. Keep their painted lighting and apply engine fog.
            var draw = OpeningDraw(shader: foggy, enhanced: original)
            // Where a room shows the street, all trees are behind its windows.
            draw.isOutside =
                map.map { map in
                    map.sectors.contains { WindowView(from: $0.place, of: map.location) != nil }
                } ?? false
            crownMaterial = (draw, texture)
            openingMaterials.append(draw)
            part.material = foggy
            node.addComponent(part)
            root.addChild(node)
            foliage = (layer, part)
        }
    }

    private func clearOutdoorFog() {
        particles?.detach()
        openingMaterials.removeAll()
        sheets.removeAll()
        smoothedParts.removeAll()
        streetBarriers = nil
        fogMode = .original
        isInDayRoom = false
        isIndoors = false
    }

    package func setFog(_ mode: FogMode) throws {
        guard mode != fogMode else { return }
        leaveNightStreet()
        if mode == .layered {
            guard supportsLayeredFog, let metal = runtime.renderer as? MetalRenderer else {
                throw FogParticles.FogError.unavailable
            }
            let fog = try particles ?? FogParticles(renderer: metal)
            particles = fog
            if let streetBarriers {
                try fog.prepareStreet(barriers: streetBarriers, origin: renderOrigin)
                self.streetBarriers = nil
            }
            fog.attach(to: camera, tint: cloudTint)
            fog.isVisible = hasClouds
        } else {
            particles?.detach()
        }
        if (fogMode == .off) != (mode == .off) {
            let enabled = mode != .off
            scene.renderSettings.fog.isEnabled = lightingMode == .enhanced && enabled
            for draw in openingMaterials { draw.shader.parameters.vector0.w = enabled ? 1 : 0 }
            mods.setFog(enabled)
            for mesh in bodyMeshes {
                (mesh.material as? ShaderMaterial)?.parameters.vector0.w = enabled ? 1 : 0
            }
        }
        fogMode = mode
        updateRoomFog()
        runtime.requestRender()
    }

    /// - Parameters:
    ///   - isIndoors: Whether Harry is in a room.
    ///   - isDay: Whether the map has a light of its own. In the dark Harry's flashlight counts.
    private func followRoom(isIndoors: Bool, isDay: Bool) {
        // A room with lights of its own has its own haze as well.
        let isIndoors = isIndoors && room == nil, isInDayRoom = isIndoors && isDay
        if isIndoors != self.isIndoors {
            self.isIndoors = isIndoors
            lights?.look = flashlightLook
            // The original has shaders of its own for the night, which must stay.
            if lightingMode == .enhanced {
                for draw in openingMaterials { light(draw) }
            }
        }
        guard isInDayRoom != self.isInDayRoom else { return }

        self.isInDayRoom = isInDayRoom
        updateRoomFog()
    }

    /// Gives Enhanced the fog of a room by day or that of the street. The clouds and the sky stay outside, because
    /// they would drift through the walls.
    private func updateRoomFog() {
        particles?.isVisible = hasClouds
        guard lightingMode == .enhanced, room == nil, arena == nil else { return }

        let street = sky?.fog ?? MapEnvironment.openingFog(enabled: true)
        scene.renderSettings.fog.density = isInDayRoom ? MapEnvironment.roomFogDensity : street.density
        scene.renderSettings.fog.startDistance = isInDayRoom ? MapEnvironment.fogStart : street.startDistance
        sky?.setFog(fogMode != .off && !isInDayRoom)
    }

    /// Whether the air of the moment has fog for the clouds. Enhanced keeps its fog in the light of the flashlight.
    private var hasClouds: Bool { lightingMode == .enhanced ? !isInDayRoom : light.hasFog }

    /// The clouds keep their distance from the fog behind them when it grows dark.
    private var cloudTint: SIMD3<Float> {
        let day = SIMD3<Float>(0.35, 0.35, 0.39), street = OpeningLight.street.backgroundLuminance
        if lightingMode == .enhanced, let room {
            return day * (simd_dot(room.haze.color, OpeningLight.luminance) / street)
        }

        // Grey clouds would look brown in the blue night of Enhanced.
        guard !isNight || lightingMode != .enhanced else {
            return light.linearBackground * (simd_dot(day, OpeningLight.luminance) / street)
        }

        // One factor for all channels, or the violet of the street's fog would leave the clouds brown.
        return day * (light.backgroundLuminance / street)
    }

    private func updateClouds() {
        particles?.setTint(cloudTint)
        particles?.isVisible = hasClouds
    }

    private var flashlightLook: FlashlightLook {
        guard lightingMode == .enhanced else { return .dynamic }
        return isIndoors ? .room : .street
    }

    /// Whether a mod draws looks for surfaces outside the rooms with a light of their own. Nothing else asks for
    /// ``LitSurface``.
    private var hasPaintedLooks: Bool { room == nil && mods.shaders.detail != nil }

    private var streetShader: String { lightingMode == .dynamic ? LitStreet.id : OpeningFog.id }

    /// Everybody who may be in the picture, with what they hold.
    private var bodyMeshes: [CharacterMesh] { [cherylActor] + nightBodies }
    /// The bodies that take the light of the night.
    private var nightBodies: [CharacterMesh] {
        [harry, item] + enemies + glows.values + actors.values + actorGlows.values
    }

    private func clearLighting() {
        lights?.remove()
        lights = nil
        roomLights?.remove()
        roomLights = nil
        pitLights?.remove()
        pitLights = nil
        nowhereLights?.remove()
        nowhereLights = nil
        clearSky()
        lightingMode = .original
        scene.environment.ambientLight = .rendererDefault
        scene.renderSettings.shadow.isEnabled = false
    }

    /// The night fog of Enhanced spans about ten steps of an 8-bit display. Rounding after each translucent layer adds up
    /// to blotches with hard edges, so the frame stays in floating point until one dithered step at the end. The other
    /// modes keep the rounding of their shaders.
    private func setColorPrecision() {
        let isFine = lightingMode == .enhanced
        runtime.renderer.hdrOrdering = isFine ? .always : .temporalOnly
        runtime.renderer.outputDithering = isFine
    }

    private func clearSky() {
        guard let sky, let metal = runtime.renderer as? MetalRenderer else { return }

        sky.hide(from: metal)
        self.sky = nil
        if let mapBackground { scene.environment.background = mapBackground }
    }

    /// Switches the look of the current location. ``install(_:)`` returns to the original one.
    package func setLighting(_ mode: LightingMode) throws {
        guard mode != lightingMode else { return }
        leaveNightStreet()
        switch mode {
        case .original:
            break
        case .dynamic:
            guard supportsDynamicLighting, let metal = runtime.renderer as? MetalRenderer else {
                throw LitStreet.LightingError.unavailable
            }
            try registerLitStreet(on: metal)
        case .enhanced:
            guard supportsEnhancedLighting, let metal = runtime.renderer as? MetalRenderer else {
                throw LitStreet.LightingError.unavailable
            }
            if room == nil {
                try registerLitStreet(on: metal)
                try registerLitSurface(on: metal)
            } else {
                try registerLitRoom(on: metal)
            }
        }
        clearLighting()
        lightingMode = mode
        combatParticles?.fadesSmoothly = mode == .enhanced
        lampRoomWarmup?.isVisible = mode == .enhanced
        try lightScene()
        updateRoomFog()
        updateClouds()
        for draw in openingMaterials { light(draw) }
        for part in smoothedParts { part.light(mode) }
        for material in mods.materials { light(material) }
        // They come back with the normals of the new light. A translucent body has no light.
        for mesh in bodyMeshes {
            guard let material = mesh.material as? ShaderMaterial, material.shaderID != TranslucentBody.id else {
                continue
            }
            mesh.clear()
        }
        runtime.requestRender()
    }

    private func registerLitRoom(on metal: MetalRenderer) throws {
        guard !hasLitRoom else { return }

        try LitRoom.register(on: metal, shaders: RoomDetail.shaders)
        hasLitRoom = true
    }

    private func registerLitStreet(on metal: MetalRenderer) throws {
        guard !hasLitStreet else { return }

        try LitStreet.register(on: metal, shaders: mods.shaders)
        hasLitStreet = true
    }

    private func registerLitSurface(on metal: MetalRenderer) throws {
        guard !hasLitSurface, hasPaintedLooks else { return }

        try LitSurface.register(on: metal, shaders: mods.shaders)
        hasLitSurface = true
    }

    /// In Enhanced, the original and the looks with a material of their own use standard materials. The engine lights the
    /// other surfaces in the same way, see ``enhancedShader(for:look:)``.
    private func light(_ draw: OpeningDraw) {
        guard !draw.isOutside else { return }

        let enhanced = lightingMode == .enhanced
        // Finer patterns have a shader of their own, which knows only the original light and that of a room.
        guard room == nil, draw.shaderID == OpeningFog.id || enhanced else {
            draw.shader.shaderID = draw.shaderID
            draw.shader.baked = nil
            if enhanced, let finish = draw.finish { light(inRoom: draw.shader, finish: finish) }
            return
        }

        if enhanced, arena != nil, !draw.isPierced {
            draw.shader.shaderID = PitSurface.id
            draw.shader.baked = nil
            return
        }

        let chosen = draw.surface.flatMap { surfaces[$0.name]?.look }
        let look = draw.looks.first { $0.name == chosen }
        let special = enhanced ? enhancedShader(for: draw, look: look) : nil
        LitStreet.setDistanceFog(special == LitStreet.id, on: draw.shader)
        draw.shader.shaderID = special ?? streetShader
        draw.shader.baked = enhanced && special == nil ? look?.material ?? draw.enhanced : nil
    }

    /// The shader of a surface that no standard material can draw in Enhanced, or nil for one that it can.
    private func enhancedShader(for draw: OpeningDraw, look: SurfaceLook?) -> String? {
        let isPainted = look != nil && look?.material == nil
        // The crowns of the trees have no light of their own. A standard material would show them in the same color
        // everywhere, also in the flashlight.
        guard draw.enhanced.lightingEnabled else { return isNight || isPainted ? LitStreet.id : nil }

        let isLampRoom = isNight && isIndoors && fixedLamp == nil
        if isPainted { return isLampRoom ? LitSurface.lampID : LitSurface.id }
        return isLampRoom && look == nil ? LampRoom.id : nil
    }

    private func light(actor material: ShaderMaterial) {
        guard let original = material.nonRasterFallback, material.shaderID != TranslucentBody.id else { return }

        let enhanced = lightingMode == .enhanced
        if enhanced, room != nil {
            light(inRoom: material, finish: .cloth)
        } else {
            material.shaderID = streetShader
            material.baked = enhanced ? Self.litActor(original) : nil
        }
    }

    private func light(inRoom material: ShaderMaterial, finish: RoomLighting.Finish) {
        guard let room, let roomLight else { return }

        LitRoom.prepare(material, for: room, light: roomLight, finish: finish, origin: renderOrigin)
        material.shaderID = LitRoom.id
    }

    private func shadeRoom() {
        guard roomLights != nil else { return }

        for draw in openingMaterials where draw.finish != nil { LitRoom.shade(draw.shader, by: roomShades) }
    }

    private func lightRoom(_ room: RoomLighting) {
        roomLight = roomLight ?? LitRoom.Light(RoomProbes(room, batches: roomBatches))
        scene.environment.ambientLight = .none
        scene.renderSettings.fog = LitRoom.fog(room.haze, enabled: fogMode != .off)
        scene.renderSettings.shadow = StreetLights.shadows(shadowStyle)
        lights = StreetLights(parent: scene.root, sun: nil, look: .street)
        roomLights = RoomLights(room, parent: scene.root, origin: renderOrigin)
    }

    /// Sets the lights, fog and sky of the current mode.
    private func lightScene() throws {
        let enhanced = lightingMode == .enhanced
        if enhanced, let room {
            lightRoom(room)
            return
        }

        scene.renderSettings.fog = MapEnvironment.openingFog(enabled: enhanced && hasFog && fogMode != .off)
        if arena != nil, let mapBackground {
            // The brightness screen does not lie over Enhanced, so the emptiness around the room is black.
            scene.environment.background = enhanced ? .color(.zero) : mapBackground
        }
        guard lightingMode != .original else {
            if light != .street { applyLight() }
            return
        }

        if enhanced {
            setAmbientLight()
        }
        if enhanced, let sky = mods.sky, let metal = runtime.renderer as? MetalRenderer {
            try sky.show(in: scene, camera: camera, renderer: metal, fog: fogMode != .off)
            self.sky = sky
        }

        let sun = sky?.sunLight ?? (enhanced ? StreetLights.enhancedSun : 1)
        lights = StreetLights(
            parent: scene.root, sun: arena == nil ? sun : nil,
            flash: fixedLamp == nil ? StreetLights.flashIntensity : PitLights.flashIntensity,
            look: flashlightLook)
        if storm != nil && arena != nil {
            nowhereLights = NowhereLights(parent: scene.root)
        } else {
            pitLights = fixedLamp.map {
                PitLights(parent: scene.root, lamp: $0, pit: FirePit.center - renderOrigin)
            }
        }
        scene.renderSettings.shadow = StreetLights.shadows(shadowStyle)
        if light != .street { applyLight() }
    }

    /// What the brightness screen adds at night. Enhanced is darker than what the default setting leaves.
    private var nightBrightness: Float {
        let brightness = Float(screenLift)
        return lightingMode == .enhanced ? max(0, brightness - NightStreet.brightness) : brightness
    }

    /// What is left of ``nightBrightness`` in five bits a channel, 0 to 1: the darkest that a pixel of the night can be.
    private var nightLevel: Float { max(0, nightBrightness - 4) / 248 }

    /// What no lamp of the room gives, in linear RGB.
    private var lampAmbient: SIMD3<Float> { storm == nil ? PitLights.ambient : NowhereLights.ambient }

    private func setAmbientLight() {
        let color = fixedLamp == nil ? Self.ambientLight * light.gain : lampAmbient
        scene.environment.ambientLight = .color(Vector3(color.x, color.y, color.z))
    }

    /// The light of a room by day.
    private func dayLight(_ day: DayLight, pose: CharacterPose?, placement: simd_float4x4) -> OpeningLight {
        let harry = pose.map { NightStreet.Lamp(pose: $0, at: .zero, yaw: 0).direction }
        let carried = harry.map { placement * SIMD4($0, 0) }.map { SIMD3($0.x, $0.y, $0.z) }
        return OpeningLight(day: day.preset, sunlight: day.sunlight ?? carried ?? .zero)
    }

    /// Follows the darkness of the alley and Harry's lighter, or the light that the map asks for.
    private func setLight(
        day: DayLight?, darkness: Float, lighter: Lighter, night: NightLight?, pose: CharacterPose?,
        placement: simd_float4x4
    ) {
        let isOriginal = lightingMode == .original
        var next =
            night.map { night in
                let environment = isOriginal ? night.environment : night.steady
                return night.preset.map { OpeningLight(night: environment, of: $0) }
                    ?? OpeningLight(night: environment, isIndoors: isIndoors)
            }
            ?? day.map { dayLight($0, pose: pose, placement: placement) }
            ?? OpeningLight(darkness: darkness, lighter: lighter.light)
        // The other modes have a light for the flashlight, and their materials do not ask where it is.
        next.adjust(to: screenLift)
        if let pose, night == nil || isOriginal { next.lamp?.follow(pose, placement: placement) }
        guard next != light else { return }

        light = next
        applyLight()
    }

    private func applyLight() {
        // A room keeps the color of its textures, and its lights do the rest.
        let gain = fixedLamp == nil ? light.gain : .one
        for draw in openingMaterials {
            applyLight(to: draw.shader)
            // The crowns of the trees keep their painted light in Enhanced too.
            guard !draw.enhanced.lightingEnabled else { continue }
            draw.enhanced.colorEncoding = .linear
            draw.enhanced.color = Vector3(gain.x, gain.y, gain.z)
        }
        for mesh in bodyMeshes {
            guard let material = mesh.material as? ShaderMaterial else { continue }
            applyLight(to: material, masked: maskedBodies.contains(ObjectIdentifier(mesh)))
        }
        for material in mods.materials { applyLight(to: material) }
        for material in mods.fogMaterials { light.applyFog(to: material, enhanced: lightingMode == .enhanced) }
        updateClouds()
        lights?.dim(light.gain)
        let side = lightingMode == .enhanced ? light.sideLight : nil
        lights?.shine(side?.way, color: Self.ambientLight * (side?.gain ?? .zero))
        applyLightToScene()
    }

    private func applyLight(to material: ShaderMaterial, masked: Bool = false) {
        guard !NightStreet.draws(material), material.shaderID != TranslucentBody.id else { return }

        light.apply(to: material, enhanced: lightingMode == .enhanced, masked: masked)
    }

    private func applyLightToScene() {
        guard fixedLamp == nil else { return }

        let color = light.background, background = SceneBackground.color(Vector3(color.x, color.y, color.z))
        mapBackground = background
        if let sky, let metal = runtime.renderer as? MetalRenderer {
            sky.setDimming(light.dimming, in: scene, renderer: metal)
            return
        }

        guard arena == nil else {
            if lightingMode == .enhanced { setAmbientLight() } else { scene.environment.background = background }
            return
        }

        scene.environment.background = background
        let haze = MapEnvironment.openingFog(enabled: true, under: light).color
        scene.renderSettings.fog.color = haze
        guard lightingMode == .enhanced else { return }

        scene.environment.background = .color(haze, colorEncoding: .linear)
        setAmbientLight()
    }

    /// The fog of a scene in a map that has none, and the light that comes with it.
    private func setHaze(_ preset: LightPreset?) {
        guard arena != nil, preset != nil || isHazy else { return }

        let isEnhanced = lightingMode == .enhanced
        isHazy = preset != nil
        guard let preset else {
            scene.renderSettings.fog = MapEnvironment.openingFog(enabled: false)
            if let mapBackground { scene.environment.background = isEnhanced ? .color(.zero) : mapBackground }
            if isEnhanced { setAmbientLight() }
            return
        }
        guard isEnhanced else {
            let color = light.background
            scene.environment.background = .color(Vector3(color.x, color.y, color.z))
            return
        }

        let fog = MapEnvironment.openingFog(
            enabled: preset.environment.hasFog && fogMode != .off, under: light, haste: light.haste)
        let ambient = Self.ambientLight * light.gain
        scene.renderSettings.fog = fog
        scene.environment.background = .color(fog.color, colorEncoding: .linear)
        scene.environment.ambientLight = .color(Vector3(ambient.x, ambient.y, ambient.z))
    }

    /// The mod whose switch a surface follows, or `nil` for a surface without one.
    /// - Parameter name: One of ``surfaceNames``.
    package func mod(ofSurface name: String) -> String? { surfaces[name]?.mod }

    /// The look that a surface gets with its mod.
    func presetLook(of name: String) -> String? { surfaces[name]?.presetLook }

    /// The looks of a surface beside the original.
    /// - Parameter name: One of ``surfaceNames``.
    package func looks(of name: String) -> [String] { surfaces[name]?.looks ?? [] }

    /// Whether a look appears only with ``LightingMode/enhanced``. The other modes show the original instead.
    package func lookNeedsEnhancedLighting(_ look: String, of name: String) -> Bool {
        openingMaterials.contains { draw in
            draw.surface?.name == name && draw.looks.contains { $0.name == look && $0.material != nil }
        }
    }

    /// Changes the look of a surface. ``install(_:)`` returns to the original one.
    /// - Parameter look: One of ``looks(of:)``, or `nil` for the original.
    package func setSurfaceLook(_ look: String?, for name: String) {
        guard let choice = surfaces[name], look.map(choice.looks.contains) ?? true else { return }

        leaveNightStreet()
        surfaces[name]?.look = look
        for draw in openingMaterials {
            guard let surface = draw.surface, surface.name == name else { continue }

            surface.show(look, on: draw.shader)
            light(draw)
        }
        runtime.requestRender()
    }

    /// Changes the shadows of ``LightingMode/dynamic`` and ``LightingMode/enhanced``, now or once one is chosen.
    package func setShadows(_ style: ShadowStyle) {
        shadowStyle = style
        guard lightingMode != .original else { return }

        scene.renderSettings.shadow = StreetLights.shadows(style)
        runtime.requestRender()
    }

    /// Turns a mod on or off. ``install(_:)`` turns all of them off again.
    /// - Parameter id: One of ``modIDs``.
    package func setMod(_ id: String, enabled: Bool) throws {
        guard !enabled || modIDs.contains(id) else { throw StreetMods.ModError.unavailable }

        if id == draft?.mod { showsDraft = enabled }
        if let detail, id == detail.mod { show(enabled ? detail : nil) }
        if enabled != mods.isShown(id), let map, mods.ids(in: map.location, combat: hasFights).contains(id) {
            try setStreetMod(id, enabled: enabled, in: map)
        }
        runtime.requestRender()
    }

    /// Draws the artwork of a room, or the textures of the disc with nil.
    private func show(_ detail: RoomDetail?) {
        if detail != nil { DeferredTexture.load(detailed.map(\.layer)) }
        for (material, layer) in detailed {
            guard let detail, let reference = layer.reference else {
                material.parameters.vector4.x = 0
                continue
            }

            material.textures[RoomDetail.slot] = reference
            material.parameters.vector4.x = detail.strength
        }
    }

    private func setStreetMod(_ id: String, enabled: Bool, in map: MapScene) throws {
        leaveNightStreet()
        let addition = enabled ? try show(id, in: map) : mods.hide(id)
        if enabled {
            let drawn = openingMaterials.compactMap(\.surface).filter { surfaces[$0.name]?.mod == id }
            DeferredTexture.load(drawn.flatMap(\.textures))
        }
        for (name, choice) in surfaces where choice.mod == id {
            setSurfaceLook(enabled ? choice.presetLook : nil, for: name)
        }
        if addition?.foliageTexture != nil { refreshFoliage() }
        if let layer = addition?.layer {
            for draw in openingMaterials { SurfaceLayer.set(enabled ? layer : nil, on: draw.shader) }
        }
        combatParticles?.hidesGunfire = mods.replacesGunfire
        combatParticles?.hidesSpray = mods.replacesSpray
        if addition?.sky != nil, lightingMode == .enhanced {
            lights?.remove()
            clearSky()
            try lightScene()
            updateRoomFog()
        }
    }

    private func show(_ id: String, in map: MapScene) throws -> StreetAddition {
        guard let mapNode, let metal = runtime.renderer as? MetalRenderer else {
            throw StreetMods.ModError.unavailable
        }

        let scene = StreetScene(map: map, origin: renderOrigin, renderer: metal, pictures: pictures.streets)
        let shown = try mods.show(id, in: scene, under: mapNode)
        shown.setFog(fogMode != .off)
        for material in shown.materials {
            light(material)
            applyLight(to: material)
        }
        for material in shown.fogMaterials { light.applyFog(to: material, enhanced: lightingMode == .enhanced) }
        return shown
    }

    /// What a preset chooses in the current location. Enhanced turns on everything the location has.
    package func settings(for preset: GraphicsPreset) -> GraphicsSettings {
        var settings = GraphicsSettings()
        guard preset == .enhanced else { return settings }

        if supportsLayeredFog { settings.fog = .layered }
        if supportsEnhancedLighting { settings.lighting = .enhanced }
        for (name, choice) in surfaces { settings[surface: name] = choice.presetLook }
        for id in modIDs { settings[mod: id] = true }
        return settings
    }

    /// Mods take the street's lighting.
    private func light(_ material: ShaderMaterial) {
        material.shaderID = streetShader
        material.baked = lightingMode == .enhanced ? material.nonRasterFallback.map { Self.litTexture($0) } : nil
    }

    /// Changes between the day and the dark version of the street.
    private func setNight(_ enabled: Bool) {
        guard enabled != isNight,
            !enabled || supportsNight || (arena != nil || fixedLamp != nil || hasPresets) && hasCombatPalette == true
        else {
            return
        }

        isNight = enabled
        if enabled {
            guard let metal = runtime.renderer as? MetalRenderer, registerNightShaders(on: metal) else { return }

            // Only the flashlight shines into the camera.
            if fixedLamp == nil, let mapNode, let atlas = combatAssets?.lensFlare {
                lensFlare = LensFlareMesh(parent: mapNode, atlas: atlas)
            }
            lampOcclusion = map.map { LampOcclusion(street: $0, origin: renderOrigin) }
        } else {
            leaveNightStreet()
            lensFlare?.remove()
            lensFlare = nil
            lampOcclusion = nil
            skins.removeAll()
            glowSkins.removeAll()
            combatParticles?.setNight(nil)
            beamMesh?.brightness = 0
            lights?.updateFlashlight(nil, share: 0)
        }

        for draw in openingMaterials where lightingMode == .enhanced || !draw.enhanced.lightingEnabled { light(draw) }
        lastAngles = nil
        clearBodies()
        runtime.requestRender()
    }

    /// Moves the flashlight, and lights what no other light reaches.
    private func lightNight(_ light: NightLight, lamp: NightStreet.Lamp) {
        let environment = light.environment
        let hasFog = fogMode != .off
        let brightness = nightBrightness * light.brightness
        let haze = light.preset.map { SIMD3<Float>($0.fog) } ?? .zero
        night?.update(environment, lamp: lamp, fog: hasFog, brightness: brightness, haze: haze)
        for body in nightBodies {
            guard let material = body.material as? ShaderMaterial, NightStreet.draws(material) else { continue }

            // The fog does not lie over a body that keeps the mask bit.
            let isMasked = maskedBodies.contains(ObjectIdentifier(body))
            NightStreet.light(
                material, environment, lamp: lamp, fog: hasFog, brightness: brightness, haze: isMasked ? .zero : haze)
        }
        for veil in veils.values {
            NightStreet.light(veil.material, environment, lamp: lamp, fog: hasFog, brightness: brightness)
        }

        for draw in openingMaterials where LampRoom.draws(draw.shader) {
            LampRoom.light(draw.shader, lamp: lamp, share: Float(light.steady.spot) / 4096)
        }
        if fixedLamp == nil { lights?.updateFlashlight(lamp, share: Self.share(of: light)) }
        combatParticles?.setNight(environment, brightness: brightness)
        beamMesh?.brightness = brightness
    }

    /// - Parameter lamp: Harry's flashlight or the lamp of the map.
    private func airLight(_ night: NightLight?, lamp: NightStreet.Lamp?) -> AirLight {
        var air = AirLight(origin: renderOrigin)
        if lightingMode == .enhanced, let roomLight {
            air.base = .room(roomLight.probes)
        } else {
            air.base = .even(fixedLamp == nil ? AirLight.day * light.gain : lampAmbient)
        }
        if let fixedLamp {
            air.lamp = storm == nil ? PitLights.air(under: fixedLamp) : NowhereLights.air(under: lamp ?? fixedLamp)
        }
        if fixedLamp == nil, let night, let lamp { air.beam = SnowBeam(lamp: lamp, share: Self.share(of: night)) }
        return air
    }

    /// How far the flashlight has come on, from 0 to 1.
    private static func share(of light: NightLight) -> Float {
        Float(light.steady.spot) / Float(LightEnvironment.on.spot)
    }

    /// The lamp hangs on Harry's chest, so his arms and weapon would throw shadows across the whole picture whenever
    /// he aims.
    private func shadeHarry(night: NightLight?) {
        let holdsLight =
            fixedLamp == nil && night?.lamp == nil && lightingMode != .original
            && night.map { Self.share(of: $0) > 0 } == true
        for mesh in [harry, item] { mesh.castsShadows = !holdsLight }
    }

    /// - Parameters:
    ///   - cover: See ``World/snowCover``.
    ///   - setback: See ``World/snowSetback``.
    private func updateSnow(
        _ flakes: [SnowFlake], cover: Float?, setback: Float, night: NightLight?, lamp: NightStreet.Lamp?,
        view: CameraView, fov: Float
    ) {
        // Preset 1 has a grey for the snow, the others a color.
        var color = night.map { SIMD3<Float>($0.snow) } ?? SIMD3(repeating: light.snow)
        var beam: SnowBeam?
        if lightingMode != .original, let night, night.preset == nil, let lamp {
            color = SnowBeam.sky
            beam = SnowBeam(lamp: lamp, share: Self.share(of: night))
        }

        snow?.update(
            flakes, view: view, origin: renderOrigin, fov: fov, color: color, beam: beam, cover: cover,
            setback: setback,
            isRound: lightingMode != .original)
    }

    private func registerNightShaders(on metal: MetalRenderer) -> Bool {
        guard !hasNightShaders else { return true }

        hasNightShaders = (try? NightStreet.register(on: metal)) != nil
        return hasNightShaders
    }

    /// - Parameter keys: Nil for the keys that the map has from the start.
    private func use(_ keys: HeroKeys?) {
        guard let keys else { return }

        heroKeys = keys
        sceneKeys = keys
    }

    /// Gives the street to ``NightStreet`` when the night has the original light. What a mod draws keeps its material,
    /// which knows the lamp as well.
    private func enterNightStreet() {
        guard isNight, night == nil, lightingMode == .original, hasNightShaders else { return }

        let street = NightStreet()
        for draw in openingMaterials {
            if !draw.enhanced.lightingEnabled {
                street.take(draw.shader, as: .crown)
            } else if !mods.hasLayer, draw.surface.flatMap({ surfaces[$0.name]?.look }) == nil {
                street.take(draw.shader, as: .street)
            }
        }
        night = street
        clearBodies()
    }

    /// Before any option changes a material. The next frame enters again.
    private func leaveNightStreet() {
        guard let night else { return }

        night.restore()
        self.night = nil
        clearBodies()
        applyLight()
    }

    /// They come back with the material of the new light.
    private func clearBodies() {
        nightBodies.forEach { $0.clear() }
        equipped = nil
        enemyModels.removeAll()
    }

    private func updateActor(
        _ actor: CharacterMesh, model: CharacterModel, pose: CharacterPose?,
        at position: SIMD3<Float> = .zero, yaw: Float = 0, height: Float = 0, fade: Float = 0,
        sample: PoseSample = PoseSample(frame: 0)
    ) {
        if !actor.isInstalled { installActor(model, mesh: actor, posed: sample) }
        let place = position + [0, height, 0] - renderOrigin
        var anchor = SIMD3<Float>.zero
        if let pose {
            var joints = pose.joints
            if let material = actor.material as? ShaderMaterial, material.shaderID == OpeningFog.id {
                anchor = BoneOrigins.anchor(of: joints)
                for index in joints.indices { joints[index].columns.3 -= SIMD4(anchor, 0) }
                BoneOrigins.apply(joints, to: material)
            }
            let origin = place + simd_quatf(angle: -yaw, axis: [0, 1, 0]).act(anchor)
            let near = lens.map { NearProjection($0.view, fov: $0.fov, place: origin, yaw: yaw) }
            if let near, near.concerns(joints) {
                actor.pose(joints, variants: pose.variants) { near.apply(to: &$0) }
            } else {
                actor.pose(joints, variants: pose.variants)
            }
            if roomLights != nil, actor !== item, let shade = RoomShade(joints: pose.joints, place: place, yaw: yaw) {
                roomShades.append(shade)
            }
            if lampOcclusion != nil {
                let skin = skins[model.name] ?? model.skin
                skins[model.name] = skin
                if model.hasGlow && glowSkins[model.name] == nil { glowSkins[model.name] = model.glow }
                bodies.append(
                    LampOcclusion.Body(
                        skin: skin, atlas: model.atlas, pose: pose, position: place, yaw: yaw,
                        fade: model.translucent ? fade : nil, glow: glowSkins[model.name]))
            }
        }
        // The mesh turns around its own origin.
        actor.place(at: place + simd_quatf(angle: -yaw, axis: [0, 1, 0]).act(anchor), yaw: yaw)
    }

    /// Returns the pose that Harry shows.
    ///
    /// - Parameter held: What he has in his right hand without fighting with it.
    private func updateHarry(
        _ player: TownPlayer?, combat: CombatScene?, weapon: Weapon?, prop: CharacterModel?, hero: CharacterModel
    ) -> CharacterPose? {
        guard let player, mapNode != nil else {
            if harry.isInstalled { harry.clear() }
            return nil
        }

        let hero = combatAssets?.hero ?? hero
        let running = player.action == .run || player.action == .runLeft || player.action == .runRight
        let style = mods.playerStyle(for: hero)?.raised(by: player.heightOverFloor)
        let pose: CharacterPose?
        if let combat, let weapon, let arm = combatAssets?[weapon] {
            let action = combat.fullBody, fadingTorso = action == nil ? player.fadingTorso : nil
            pose = arm.pose(
                hero: hero, locomotion: action ?? player.sample,
                from: action == nil ? player.previous : combat.actionFrom,
                blend: action == nil ? player.blend : combat.actionBlend,
                upper: combat.actionUpper ?? fadingTorso ?? (action == nil ? combat.torsoPose : nil),
                weight: action != nil ? 1 - combat.actionBlend : fadingTorso != nil ? 1 - player.blend : 1,
                pitch: combat.pitch, yaw: combat.twist,
                running: running && combat.overlay == nil && action == nil,
                mapBank: (combat.reacting ? combat.reaction : player.leftReaction)
                    .flatMap { combatAssets?.bank($0, story: heroKeys) } ?? (player.isStaged ? sceneKeys?.bank : nil),
                story: player.leavesScene ? sceneKeys : nil, style: style)
            updateActor(
                item, model: arm.model, pose: pose, at: player.position,
                yaw: player.yaw, height: hero.rootHeight)
        } else if let combat, let action = combat.fall ?? combat.fullBody, let combatAssets {
            pose = combatAssets.deathPose(
                action, from: combat.actionFrom, blend: combat.actionBlend,
                reaction: combat.reaction, story: heroKeys, raisesLighter: player.carriesLighter)
        } else if let reaction = player.leftReaction, let combatAssets {
            pose = combatAssets.deathPose(
                player.sample, from: player.previous, blend: player.blend, reaction: reaction, story: heroKeys,
                raisesLighter: player.carriesLighter)
        } else {
            pose = hero.pose(
                sample: player.sample, from: player.previous, blend: player.blend,
                style: style, story: player.isStaged || player.leavesScene ? sceneKeys : heroKeys,
                headYaw: player.headYaw, running: running,
                raisesLighter: player.carriesLighter)
            if let prop {
                updateActor(
                    item, model: prop, pose: pose, at: player.position, yaw: player.yaw,
                    height: hero.rootHeight)
            }
        }
        updateActor(
            harry, model: hero, pose: pose, at: player.position,
            yaw: player.yaw, height: hero.rootHeight)

        return pose
    }

    private func nightLamp(_ player: TownPlayer, hero: CharacterModel, pose: CharacterPose) -> NightStreet.Lamp {
        NightStreet.Lamp(
            pose: pose, at: player.position + [0, hero.rootHeight, 0] - renderOrigin, yaw: player.yaw)
    }

    /// From Harry's own space to the renderer's, as ``CharacterMesh/place(at:yaw:)`` puts him there.
    private func harryPlacement(_ player: TownPlayer, hero: CharacterModel) -> simd_float4x4 {
        let origin = player.position + [0, hero.rootHeight, 0] - renderOrigin
        var placement = simd_float4x4(simd_quatf(angle: -player.yaw, axis: [0, 1, 0]))
        placement.columns.3 = SIMD4(origin, 1)
        return placement
    }

    /// Only Enhanced draws a new flame. The others keep the sprite, but no light with shadows follows its jumps.
    /// - Parameter view: In the renderer's space.
    private func updateFlame(
        _ lighter: Lighter, pose: CharacterPose?, placement: simd_float4x4, time: Double, view: CameraView
    ) {
        let isEnhanced = lightingMode == .enhanced
        flame?.update(isEnhanced ? nil : lighter.flame, pose: pose, placement: placement, view: view)

        let hand = lighter.flame.flatMap { _ in pose }.map { pose in
            let point = pose.joints[LighterSprite.hand] * SIMD4(LighterFlame.rest, 1)
            return SIMD3(point.x, point.y, point.z)
        }
        flameMotion.follow(hand, placement: placement, time: time)
        lights?.updateLighter(flameMotion, share: lighter.light)
        if isEnhanced {
            fire?.update(flameMotion, share: lighter.light, time: time, view: view)
        } else {
            fire?.hide()
        }
    }

    /// Enhanced draws new flames and embers instead of the disc's sprites.
    /// - Parameter view: In the renderer's space.
    private func updatePitFire(_ pit: FirePit?, time: Double, view: CameraView, fov: Float) {
        let particles = pit?.particles ?? []
        let isEnhanced = lightingMode == .enhanced && !particles.isEmpty
        pitFire?.update(
            isEnhanced ? [] : particles, view: view, origin: renderOrigin, fov: fov, lift: light.lift)
        guard isEnhanced else {
            pitFlame?.hide()
            pitEmbers?.hide()
            return
        }

        let center = FirePit.center - renderOrigin
        pitFlame?.update(at: center, strength: PitLights.strength(of: particles), time: time, view: view)
        pitEmbers?.update(at: center, time: time, view: view)
    }

    /// - Parameter view: In the renderer's space.
    private func updateStorm(
        _ combat: CombatScene?, night: NightLight?, lamp: NightStreet.Lamp?, view: CameraView, fov: Float,
        isStaged: Bool
    ) {
        guard let storm else { return }

        let isEnhanced = lightingMode == .enhanced, lightning = combat?.lightning, halo = combat?.halo ?? []
        storm.update(
            lightning, halo: halo,
            shot: StormMesh.Shot(
                view: view, origin: renderOrigin, fov: fov, isSmooth: isEnhanced, isStaged: isStaged,
                brightness: nightBrightness / 255))
        if let lamp, let night {
            nowhereLights?.update(
                night.steady, lamp: lamp, lightning: lightning, halo: halo, origin: renderOrigin)
        }
    }

    private func updateEnemies(_ combat: CombatScene?) {
        let figures = combat?.figures ?? []
        // A slot without a figure has nothing to show, such as a Stalker whose body is gone.
        for slot in enemyModels.keys where slot >= figures.count || figures[slot] == nil {
            clearEnemy(in: slot)
            enemyModels[slot] = nil
        }

        for (slot, figure) in figures.enumerated() {
            guard let figure else { continue }

            while enemies.count <= slot { enemies.append(CharacterMesh(parent: scene.root)) }
            let mesh = enemies[slot], look = "\(figure.model.name) \(figure.look)"
            if enemyModels[slot] != look {
                clearEnemy(in: slot)
                enemyModels[slot] = look
            }
            if figure.look == .solid && !figure.model.isGlow || !isNight || !hasNightShaders {
                updateActor(
                    mesh, model: figure.model, pose: figure.pose, at: figure.position, yaw: figure.yaw,
                    height: figure.height, fade: figure.fade)
                TranslucentBody.setFade(figure.fade, on: mesh.material)
            }
            updateGlow(of: figure, in: slot)
        }
    }

    private func clearEnemy(in slot: Int) {
        enemies[slot].clear()
        glows[slot]?.clear()
    }

    private func updateGlow(of figure: EnemyFigure, in slot: Int) {
        guard isNight, hasNightShaders, figure.look == .glows || figure.model.hasGlow else { return }

        let mesh = glows[slot] ?? CharacterMesh(parent: scene.root)
        glows[slot] = mesh
        let place = figure.position + [0, figure.height, 0] - renderOrigin
        if !mesh.isInstalled, let faces = figure.look == .glows ? figure.model.blendingSkin : figure.model.glow {
            install(faces, of: figure.model, glowingOn: mesh)
        }
        showGlow(mesh, pose: figure.pose, at: place, yaw: figure.yaw, fade: figure.fade)
    }

    private func install(_ faces: CharacterSkin, of model: CharacterModel, glowingOn mesh: CharacterMesh) {
        let atlas = model.atlas
        let image = TextureAsset(atlas)
        mesh.castsShadows = false
        mesh.install(
            faces, material: NightStreet.body(image: image, as: .glow, opacityThreshold: Self.cutout),
            jointOrigins: true)
    }

    /// Every lighting mode takes the light of the original, as for a body that covers nothing.
    private func showGlow(
        _ mesh: CharacterMesh, pose: CharacterPose, at place: SIMD3<Float>, yaw: Float, fade: Float
    ) {
        TranslucentBody.setFade(fade, on: mesh.material)
        mesh.pose(pose.joints, variants: pose.variants)
        mesh.place(at: place, yaw: yaw)
        bodiesWithoutCover.append(place)
    }

    /// Tells the figures of a scene apart, also two with the same model.
    private static func key(_ figure: StoryFigure) -> String { "\(figure.model.name) \(figure.id)" }

    /// Those of a scene take turns with nobody, so each one keeps a mesh of its own.
    /// - Parameter view: In the renderer's space.
    private func updateFigures(_ figures: [StoryFigure], view: CameraView) {
        var covering = Set<String>(), glowing = Set<String>(), blending = Set<String>()
        for figure in figures {
            let name = Self.key(figure), look = hasNightShaders ? figure.look : .solid
            if look == .blends {
                blending.insert(name)
                blend(figure, view: view)
                continue
            }

            if look == .solid {
                covering.insert(name)
                cover(figure)
            }
            if hasNightShaders, look == .glows || figure.model.hasGlow && !figure.model.isGlow {
                glowing.insert(name)
                glow(figure)
            }
        }
        keepFigures(covering: covering, glowing: glowing, blending: blending)
    }

    /// The figures that a scene no longer shows leave the picture, and those that mix with it in another way now.
    private func keepFigures(covering: Set<String>, glowing: Set<String>, blending: Set<String>) {
        for name in Set(actors.keys).subtracting(covering) { actors.removeValue(forKey: name)?.clear() }
        for name in Set(actorGlows.keys).subtracting(glowing) { actorGlows.removeValue(forKey: name)?.clear() }
        for name in Set(veils.keys).subtracting(blending) { veils.removeValue(forKey: name)?.remove() }
    }

    private func cover(_ figure: StoryFigure) {
        let name = Self.key(figure), mesh = actors[name] ?? CharacterMesh(parent: scene.root)
        actors[name] = mesh
        updateActor(
            mesh, model: figure.model, pose: figure.pose, at: figure.position, yaw: figure.yaw,
            height: figure.model.rootHeight, sample: figure.sample)
        TranslucentBody.setFade(figure.fade, on: mesh.material, darkensSolid: true)
    }

    /// All faces of a figure that a scene has made transparent, or those of its model that always are.
    private func glow(_ figure: StoryFigure) {
        let name = Self.key(figure), mesh = actorGlows[name] ?? CharacterMesh(parent: scene.root)
        actorGlows[name] = mesh
        if !mesh.isInstalled, let faces = figure.look == .glows ? figure.model.blendingSkin : figure.model.glow {
            install(faces, of: figure.model, glowingOn: mesh)
        }
        showGlow(mesh, pose: figure.pose, at: place(of: figure), yaw: figure.yaw, fade: figure.fade)
    }

    /// - Parameter view: In the renderer's space.
    private func blend(_ figure: StoryFigure, view: CameraView) {
        let name = Self.key(figure)
        let body =
            veils[name] ?? VeiledBody(parent: scene.root, model: figure.model, opacityThreshold: Self.cutout)
        veils[name] = body
        body.update(figure.pose, at: place(of: figure), yaw: figure.yaw, fade: figure.fade, view: view)
        bodiesWithoutCover.append(place(of: figure))
    }

    /// What the lamp of the night gives to the ground.
    private func placedFloorLight(_ night: NightLight?, lamp: NightStreet.Lamp?) -> FloorLight? {
        guard let night, let lamp else { return nil }

        return FloorLight(
            MapLamp(
                position: lamp.position + renderOrigin, direction: lamp.direction, environment: night.environment))
    }

    /// In the renderer's space.
    private func place(of figure: StoryFigure) -> SIMD3<Float> {
        figure.position + [0, figure.model.rootHeight, 0] - renderOrigin
    }

    package func render(
        camera pose: CameraPose, fov: Float, player: TownPlayer?, hero: CharacterModel,
        sceneTime: Double = 0, cheryl: OpeningCheryl? = nil, combat: CombatScene? = nil,
        weather: StreetWeather = StreetWeather(), darkness: Float = 0, drops: [RainDrop] = [],
        rainColor: SIMD3<Int>? = nil, flakes: [SnowFlake] = [], particles picture: ParticlePicture? = nil,
        televisions screens: [TelevisionScreen] = [], ground painted: PaintedGround? = nil,
        shapes: [ScreenShape] = [], heroKeys loadedKeys: HeroKeys? = nil,
        snowCover: Float? = nil, snowSetback: Float = 0, figures: [StoryFigure] = [], prop: CharacterModel? = nil,
        parts: Set<MapProp.Kind> = [], lighter: Lighter = Lighter(),
        moving: [MovingPart] = [], wheelchair: Wheelchair? = nil, insects swarm: [Insect] = [],
        shards: [GlassShard] = [], closeUp shownItem: ItemCloseUp? = nil, pit: FirePit? = nil,
        objects: [PlacedObject] = [],
        day: DayLight? = nil, isIndoors: Bool = false, hidesHarry: Bool = false, hidesWeapon: Bool = false,
        hidesFlare: Bool = false,
        hasChangedSector: Bool = false,
        lostLevels: Int = 0, tint: SIMD3<Int> = .zero, afterimage: Afterimage? = nil, blackness: Float = 0,
        isSoft: Bool = false, isFreeCamera: Bool = false
    ) {
        // Only the original fades its flashlight. A lamp with a light of its own is on at once.
        let night = lightingMode == .original ? combat?.night : combat?.night?.withoutFade
        setNight(night != nil)
        followRoom(isIndoors: isIndoors, isDay: night == nil && day != nil)
        updateObjects(objects)
        use(loadedKeys)
        enterNightStreet()
        updateSectors(harry: player.map { [$0.position.x, $0.position.z] }, camera: pose)
        bodies.removeAll(keepingCapacity: true)
        roomShades.removeAll(keepingCapacity: true)
        bodiesWithoutCover.removeAll(keepingCapacity: true)
        updateSector(isChanged: hasChangedSector)
        let view = CameraView(pose, origin: renderOrigin)
        lens = isFreeCamera ? nil : (view, fov)
        updateEnemies(combat)
        let showsWeapon = player != nil && combat?.showsWeapon == true && !hidesWeapon
        let weapon = showsWeapon ? combat?.weapon : nil
        let held = weapon.flatMap { combatAssets?[$0].model.name } ?? prop?.name
        if equipped != held {
            item.clear()
            equipped = held
        }
        updateFigures(figures, view: view)
        let harryPose = updateHarry(player, combat: combat, weapon: weapon, prop: prop, hero: hero)
        shadeHarry(night: night)
        harry.isVisible = !hidesHarry
        item.isVisible = !hidesHarry
        let placement = player.map { harryPlacement($0, hero: hero) } ?? matrix_identity_float4x4
        setLight(
            day: day, darkness: darkness, lighter: lighter, night: night, pose: harryPose, placement: placement)
        // The haze of a night stays when the day comes out of it.
        setHaze(night?.preset ?? (isHazy ? day?.preset : nil).flatMap { $0.environment.hasFog ? $0 : nil })
        if let cheryl, let model = cherylModel, mapNode != nil {
            let pose = model.pose(sample: cheryl.sample, from: cheryl.blend.previous, blend: cheryl.blend.weight)
            updateActor(
                cherylActor, model: model, pose: pose,
                at: cheryl.position, yaw: cheryl.yaw, height: model.rootHeight)
        } else if cherylActor.isInstalled {
            cherylActor.clear()
        }
        updateProps(parts, wheelchair: wheelchair, pit: pit)
        place(moving)
        shadeParts(night: night)
        shadeRoom()
        if let combat {
            combatParticles?.update(
                combat.effects, view: view, origin: renderOrigin, fog: fogMode != .off, bodies: bodiesWithoutCover)
        }
        let placedLamp = night?.lamp.map {
            NightStreet.Lamp(position: $0.position - renderOrigin, direction: $0.direction)
        }
        let lamp =
            placedLamp ?? fixedLamp
            ?? player.flatMap { player in harryPose.map { nightLamp(player, hero: hero, pose: $0) } }
        if let lamp, let night { lightNight(night, lamp: lamp) }
        if night == nil {
            // The dark alley has no fog either.
            let lift = lightingMode == .enhanced ? light.enhancedLift : light.lift
            combatParticles?.setDark(tint: light.fog == .zero ? light.tint * 128 : nil, lift: lift)
        }
        lights?.update(combat?.effects.flash, origin: renderOrigin)
        updateFlame(
            lighter, pose: harryPose, placement: placement, time: sceneTime, view: view)
        let walkers = (player.map { [$0.position] } ?? []) + (combat?.standing ?? [])
        mods.update(
            StreetFrame(
                view: view, combat: combat, time: sceneTime, walkers: walkers, light: airLight(night, lamp: lamp)))
        beamMesh?.isDark = night?.isOn == false
        beamMesh?.update(
            combat?.effects.beam, cord: combat?.effects.starterCord, view: view, origin: renderOrigin, fov: fov)
        updateSnow(
            flakes, cover: snowCover, setback: snowSetback, night: night, lamp: lamp, view: view, fov: fov)
        draftSnow?.update(
            parts: showsDraft && lightingMode == .enhanced ? parts : [], time: sceneTime, view: view,
            origin: renderOrigin, fov: fov, color: SIMD3(repeating: light.snow))
        if let lamp, let light = night?.environment {
            // After everything that can stand in front of the lamp.
            let effects = LampOcclusion.Effects(particles: combatParticles, beams: beamMesh, snow: snow)
            let shines = !hidesFlare && (placedLamp == nil || night?.hasFlare == true)
            lensFlare?.matchesLamp = lightingMode != .original
            lensFlare?.update(
                lamp: lamp, intensity: shines ? Float(light.flare) / 4096 : 0,
                camera: pose, view: view,
                fov: fov, time: sceneTime
            ) {
                lampOcclusion?.hides(
                    lamp, light: light, view: view, bodies: bodies, moving: moving, objects: objects.map(shape),
                    effects: effects) ?? false
            }
        }
        rain?.update(
            drops, view: CameraView(pose), origin: renderOrigin, fov: fov, splashShift: weather.splashShift,
            color: rainColor.map { SIMD3<Float>($0) }
                ?? (lighter.isBurning ? Rainfall.litDrop : SIMD3(repeating: light.rain)),
            isLit: lighter.isBurning)
        mapParticles?.update(picture, view: view, origin: renderOrigin, brightness: nightLevel)
        let shinesOnWater = (night?.environment.flare ?? 0) > 0 && (placedLamp == nil || night?.hasFlare == true)
        water?.update(
            lamp: shinesOnWater ? lamp : nil, view: view, fov: fov, time: sceneTime, brightness: nightLevel)
        televisions?.update(
            screens, origin: renderOrigin, isSmooth: lightingMode == .enhanced, brightness: nightBrightness / 255)
        ground?.update(
            painted, light: placedFloorLight(night, lamp: lamp), view: view, origin: renderOrigin,
            isSmooth: lightingMode == .enhanced, brightness: nightLevel)
        screenShapes?.update(shapes, view: view, fov: fov, brightness: nightLevel)
        insects?.update(swarm, view: CameraView(pose), origin: renderOrigin, fov: fov, light: light)
        glass?.update(shards, view: view, origin: renderOrigin, fov: fov)
        closeUp?.update(shownItem, view: view)
        // The tint of a scene goes under the brightness screen, which only the original look has.
        let hasTint = tint != .zero, grey = lightingMode == .original ? NightStreet.brightness : 0
        shade?.update(
            levels: hasTint ? tint : SIMD3(repeating: lostLevels), brightness: hasTint ? grey : 0, view: view)
        afterimageLayer?.update(
            afterimage, time: sceneTime, blackness: blackness, brightness: nightLevel, size: output.pictureSize,
            view: view)
        softFocus?.update(
            isOn: isSoft, size: output.pictureSize,
            brightness: lightingMode == .original ? (night == nil ? 0 : NightStreet.brightness) : nil, view: view)
        fade?.fade(blackness, view: view)
        if let pit, let night { pitLights?.update(night.steady, particles: pit.particles) }
        updatePitFire(pit, time: sceneTime, view: view, fov: fov)
        if pit == nil {
            pitFire?.update(picture?.flames ?? [], view: view, origin: renderOrigin, lift: light.lift)
        }
        drool?.update(
            combat?.effects,
            light: night.flatMap { night in night.lamp.map { LampLevel($0, environment: night.environment) } },
            shot: DroolMesh.Shot(view: view, origin: renderOrigin, fov: fov))
        updateStorm(
            combat, night: night, lamp: lamp, view: view, fov: fov, isStaged: player?.isStaged == true)
        twinfeeler?.update(
            combat?.effects,
            shot: lamp.flatMap { lamp in
                night.map { night in
                    TwinfeelerMesh.Shot(
                        view: view, origin: renderOrigin, fov: fov,
                        lamp: MapLamp(
                            position: lamp.position + renderOrigin, direction: lamp.direction,
                            environment: night.environment),
                        brightness: nightBrightness / 255)
                }
            })
        if let (layer, part) = foliage, lastAngles != pose.angles {
            lastAngles = pose.angles
            part.mesh.mutateVertices { vertices in
                for (i, sprite) in layer.sprites.enumerated() {
                    let x = view.pictureRight * sprite.halfWidth, y = view.pictureUp * sprite.halfHeight
                    for (k, offset) in [y, x, -x, -x, x, -y].enumerated() {
                        let v = sprite.foot - renderOrigin + y + offset
                        vertices[i * 6 + k].position = Vector3(v.x, v.y, v.z)
                        // Rounded toward the viewer at night, so that the flashlight finds a side to light.
                        let normal = simd_normalize(simd_normalize(offset) - view.forward)
                        vertices[i * 6 + k].normal =
                            isNight ? Vector3(normal.x, normal.y, normal.z) : Self.crownNormal
                    }
                }
            }
        }
        output.present(camera: pose, origin: renderOrigin, fov: fov, stretch: PALCamera.stretch)
    }
}
