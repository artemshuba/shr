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
    /// The plain Enhanced look, in linear light.
    private static let ambientLight = SIMD3<Float>(0.70, 0.71, 0.88)

    private let harry: CharacterMesh
    private let item: CharacterMesh
    private var equipped: Weapon?
    private var combatAssets: CombatAssets?
    private var enemies = [CharacterMesh]()
    private var enemyModels: [Int: String] = [:]
    var visibleEnemies: Int { enemies.filter(\.isVisible).count }
    private(set) var combatParticles: CombatParticles?
    private var beamMesh: BeamMesh?
    private(set) var hasCombatPalette: Bool?
    private var hasTranslucentBody = false
    private let cherylActor: CharacterMesh
    private var cherylModel: CharacterModel?
    private var cherylHeight: Float = 0
    private var foliage: (MapScene.Foliage, MeshComponent)?
    private var lastAngles: SIMD2<Float>?
    private struct TextureVariant {
        let part: MeshComponent
        let original, enhanced: TextureMaterial
    }
    private var variants: [TextureVariant] = []
    package var hasEnhancedTextures: Bool { !variants.isEmpty }

    private struct SurfaceInstances {
        let hasWear: Bool
        var mode = LayeredMaterial.Mode.original
        var materials = [ShaderMaterial]()
    }

    private var surfaces = [String: SurfaceInstances]()
    package var surfaceNames: [String] { surfaces.keys.sorted() }
    package func hasWear(_ name: String) -> Bool { surfaces[name]?.hasWear == true }

    private struct OpeningDraw {
        let shader: ShaderMaterial
        let enhanced: TextureMaterial
        /// One of ``surfaceNames``.
        var surface: String?
    }

    private var openingMaterials: [OpeningDraw] = []
    private var particles: FogParticles?
    private var streetBarriers: [StreetBarrier]?
    package private(set) var supportsLayeredFog = false
    /// A prototype for the combat test's street.
    package var supportsDynamicLighting: Bool {
        opening != nil && combatAssets != nil && runtime.renderer is MetalRenderer
    }
    package var supportsEnhancedLighting: Bool { opening != nil && runtime.renderer is MetalRenderer }

    private var fogMode = FogMode.original
    private var lightingMode = LightingMode.original
    private var shadowStyle = ShadowStyle.soft
    private var overcastSky = false
    /// Set while the overcast sky is drawn.
    private var air: StreetAir?
    private var hasAirShader = false
    private var mapBackground: SceneBackground?
    private var lights: StreetLights?
    private var hasLitStreet = false
    /// An enhancement for the combat test's street.
    package var supportsSurfaceImpacts: Bool { supportsDynamicLighting }
    var bulletMarks: Int { impacts?.marks.count ?? 0 }
    private var impacts: SurfaceImpacts?
    /// An enhancement for the opening street.
    package var supportsLitter: Bool { opening != nil && runtime.renderer is MetalRenderer }
    /// Kept while the option is off, since the placement takes a moment.
    private var litter: StreetLitter?
    private var showsLitter = false
    private var streetFoliage: MapScene.Foliage?
    private var streetPapers: [PaperPicture] = []
    private var hasImpactShader = false
    private var streetBatches: [MapScene.Batch] = []
    private var snow: Snowfall?
    private var rain: Rainfall?
    private var flame: LighterSprite?
    private var fire: LighterFire?
    private var flameMotion = FlameMotion()
    /// The light of the opening street, which fades in the alley.
    private var light = OpeningLight.street
    private var opening: OpeningTrack?
    private var mapNode: Node?
    // Keep the café's 270 m disc offset out of the view-projection transform.
    // Losing low bits here can bury even a biased decal in the wall or floor.
    private var renderOrigin = SIMD3<Float>.zero

    package init(tick: @escaping @MainActor (Double) -> Void) throws {
        output = try RenderStage(tick: tick)
        harry = CharacterMesh(parent: output.scene.root)
        item = CharacterMesh(parent: output.scene.root)
        cherylActor = CharacterMesh(parent: output.scene.root)
        // Original SH1 uses authored lighting without character shadows.
        scene.renderSettings.shadow.isEnabled = false
        if let metal = runtime.renderer as? MetalRenderer {
            try OpeningFog.register(on: metal)
            try Rainfall.register(on: metal)
            try LighterFire.register(on: metal)
        }
    }

    private func installActor(_ model: CharacterModel, mesh character: CharacterMesh) {
        let atlas = model.atlas
        let image = TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: atlas.rgba)
        character.castsShadows = !model.translucent
        if model.translucent && hasTranslucentBody {
            let fog = opening != nil && fogMode != .off
            let material = TranslucentBody.material(image: image, fog: fog, opacityThreshold: Self.cutout)
            character.install(model.skin, material: material)
            return
        }

        let original = TextureMaterial(
            diffuse: .generated(image), lightingEnabled: false,
            opacityThreshold: Self.cutout, cullMode: .none)
        guard opening != nil else {
            character.install(model.skin, material: original)
            return
        }

        let street = OpeningFog.material(original, image: image, enabled: fogMode != .off, actor: true)
        street.shaderID = streetShader
        if lightingMode == .enhanced { street.baked = Self.litActor(original) }
        applyLight(to: street)
        character.install(model.skin, material: street)
    }

    /// Replace the location as one scene subtree. Drop previous material and
    /// actor references before constructing any of the new map's render state.
    package func install(_ world: World, materialDirectory: URL? = nil) {
        let map = world.map
        clearOutdoorFog()
        clearLighting()
        shadowStyle = .soft
        overcastSky = false
        clearSurfaceImpacts()
        litter = nil
        showsLitter = false
        streetBatches = map.opening != nil ? map.batches : []
        streetFoliage = map.opening != nil ? map.foliage : nil
        streetPapers = map.papers
        variants.removeAll()
        surfaces.removeAll()
        mapNode?.removeFromParent()
        harry.clear()
        cherylActor.clear()
        item.clear()
        equipped = nil
        enemies.forEach { $0.clear() }
        enemyModels.removeAll()
        light = .street
        combatAssets = world.combatAssets
        cherylModel = map.cheryl
        // Anchor once at the idle sole, preserving vertical motion thereafter.
        cherylHeight = -(cherylModel?.positions(frame: 0).map { $0.y }.min() ?? 0) / 256
        opening = map.opening
        supportsLayeredFog = map.location != .cafe && runtime.renderer is MetalRenderer
        streetBarriers = supportsLayeredFog ? map.barriers : nil
        let root = Node(name: map.location.rawValue)
        renderOrigin =
            switch map.location {
            case .opening: [0, 0, -160]
            case .cafe: [0, 0, -270]
            case .town: .zero
            }
        camera.getComponent(CameraComponent.self)?.near = map.location == .town ? 0.01 : 0.05
        let environment = MapEnvironment(location: map.location)
        installGeometry(map, under: root, environment: environment, materialDirectory: materialDirectory)
        installFoliage(map.foliage, under: root)
        if combatAssets != nil, hasCombatPalette == nil, let metal = runtime.renderer as? MetalRenderer {
            hasCombatPalette = (try? CombatPalette.register(on: metal)) ?? false
            hasTranslucentBody = (try? TranslucentBody.register(on: metal)) != nil
        }
        beamMesh = combatAssets.map {
            BeamMesh(parent: root, atlas: $0.beamAtlas, programmable: hasCombatPalette == true)
        }
        combatParticles = combatAssets.map {
            CombatParticles(parent: root, atlas: $0.effects, programmable: hasCombatPalette == true)
        }
        snow = map.location == .opening ? Snowfall(parent: root) : nil
        rain = map.opening.map { Rainfall(parent: root, sprites: $0.rainSprites) }
        flame = map.opening.map { LighterSprite(parent: root, picture: $0.flame) }
        fire = map.opening != nil ? LighterFire(parent: root) : nil
        flameMotion = FlameMotion()
        scene.root.addChild(root)
        mapNode = root
        mapBackground = .color(environment.background)
        scene.environment.background = .color(environment.background)
        scene.renderSettings.fog = environment.fog
    }

    private struct SurfaceGroup {
        let corners: [MapScene.Corner]
        var cafe = CafeTextures.Surface.original
        var street: StreetMaterials.Binding?
    }

    /// Keep a ready-to-switch standard material for every draw, including pages without detail maps.
    private static func litTexture(_ original: TextureMaterial) -> TextureMaterial {
        TextureMaterial(
            diffuse: original.diffuseTexture, specularStrength: 0.1, roughness: 0.9,
            opacityThreshold: original.opacityThreshold, cullMode: original.cullMode)
    }

    /// Without a reflection. The disc smooths normals around hems and cuffs until they face away from the camera, and
    /// the sky would shine there as a gray rim.
    private static func litActor(_ original: TextureMaterial) -> TextureMaterial {
        let material = litTexture(original)
        material.specularStrength = 0
        return material
    }

    private func streetMaterial(
        _ original: TextureMaterial, image: TextureAsset, atlas: Atlas, binding: StreetMaterials.Binding?
    ) -> ShaderMaterial {
        let material = OpeningFog.material(original, image: image, enabled: true)
        if let binding {
            binding.apply(to: material, atlas: atlas)
            let instances = SurfaceInstances(hasWear: binding.surface.hasWear)
            surfaces[binding.name, default: instances].materials.append(material)
        }
        let pbr = binding?.physicalMaterial(atlas: atlas, cullMode: original.cullMode)
        openingMaterials.append(
            OpeningDraw(shader: material, enhanced: pbr ?? Self.litTexture(original), surface: binding?.name))
        return material
    }

    private func installGeometry(
        _ map: MapScene, under root: Node, environment: MapEnvironment, materialDirectory: URL?
    ) {
        let cafe = map.location == .cafe ? CafeTextures() : nil
        let street = StreetMaterials(
            directory: opening != nil && runtime.renderer is MetalRenderer ? materialDirectory : nil)
        for batch in map.batches {
            let atlas = batch.atlas
            let image = TextureAsset(width: atlas.atlasWidth, height: atlas.atlasHeight, bytes: atlas.rgba)
            // LM packets already have CCW winding after import. A street sign
            // has separate coplanar faces for its lettering and plain backing.
            let diffuse = TextureReference.generated(image)
            let original = TextureMaterial(
                diffuse: diffuse, lightingEnabled: false, usesVertexColor: true,
                opacityThreshold: 0.4, cullMode: .back)
            for (corners, bias) in [(batch.corners, MeshDepthBias.none), (batch.overlays, .decal)]
            where !corners.isEmpty {
                let groups =
                    cafe != nil
                    ? CafeTextures.groups(corners, batch: batch).map { SurfaceGroup(corners: $1, cafe: $0) }
                    : street.groups(corners, batch: batch).map { SurfaceGroup(corners: $1, street: $0) }
                for group in groups {
                    let node = Node(name: batch.texture)
                    let mesh = Mesh(
                        vertices: group.corners.map {
                            let v = $0.position - renderOrigin, n = $0.normal
                            return Vertex(
                                position: Vector3(v.x, v.y, v.z),
                                color: group.street == nil ? environment.light : StreetPatches.color(at: $0.position),
                                normal: Vector3(n.x, n.y, n.z),
                                uv: Vector2($0.uv.x, $0.uv.y),
                                uv1: group.street == nil
                                    ? group.cafe.coordinates($0, atlas: atlas) : Vector2($0.uv.x, $0.uv.y))
                        })
                    let part = MeshComponent(mesh: mesh)
                    part.depthBias = bias
                    if opening != nil {
                        part.material = streetMaterial(original, image: image, atlas: atlas, binding: group.street)
                    } else {
                        part.material = original
                    }
                    if let detail = cafe?[group.cafe] {
                        let enhanced = TextureMaterial(
                            diffuse: diffuse, lightmapTexture: detail,
                            lightLayerWeights: [CafeTextures.weight], lightingEnabled: false,
                            usesVertexColor: true, opacityThreshold: 0.4, cullMode: .back)
                        variants.append(TextureVariant(part: part, original: original, enhanced: enhanced))
                    }
                    node.addComponent(part)
                    root.addChild(node)
                }
            }
        }
    }

    private func installFoliage(_ layer: MapScene.Foliage?, under root: Node) {
        foliage = nil
        lastAngles = nil
        if let layer {
            let node = Node(name: "Tree crowns")
            let a = layer.atlas
            let texture = TextureAsset(width: a.atlasWidth, height: a.atlasHeight, bytes: a.rgba)
            let vertices = layer.sprites.flatMap { _ in
                [0, 1, 2, 2, 1, 3].map { i in
                    Vertex(position: .zero, color: Vector3(1, 1, 1), uv: Vector2(layer.uvs[i].x, layer.uvs[i].y))
                }
            }
            let part = MeshComponent(mesh: Mesh(vertices: vertices))
            // The crowns turn with the camera, and their shadows would crawl along the road.
            part.castsShadows = false
            let original = TextureMaterial(
                diffuse: .generated(texture), lightingEnabled: false,
                opacityThreshold: 0.45, cullMode: .none)
            let street = opening.map { _ in OpeningFog.material(original, image: texture, enabled: true) }
            if let street {
                // Billboards rotate with the camera. Keep their painted lighting and apply engine fog.
                openingMaterials.append(OpeningDraw(shader: street, enhanced: original))
            }
            part.material = street ?? original
            node.addComponent(part)
            root.addChild(node)
            foliage = (layer, part)
        }
    }

    private func clearOutdoorFog() {
        particles?.detach()
        openingMaterials.removeAll()
        supportsLayeredFog = false
        streetBarriers = nil
        fogMode = .original
    }

    package func setFog(_ mode: FogMode) throws {
        guard mode != fogMode else { return }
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
        } else {
            particles?.detach()
        }
        if (fogMode == .off) != (mode == .off) {
            let enabled = mode != .off
            if opening != nil {
                scene.renderSettings.fog.isEnabled = lightingMode == .enhanced && enabled
                air?.isVisible = enabled
                for draw in openingMaterials { draw.shader.parameters.vector0.w = enabled ? 1 : 0 }
                impacts?.setFog(enabled)
                litter?.setFog(enabled)
                for mesh in [harry, cherylActor, item] + enemies {
                    (mesh.material as? ShaderMaterial)?.parameters.vector0.w = enabled ? 1 : 0
                }
            } else {
                scene.renderSettings.fog.isEnabled = enabled
            }
        }
        fogMode = mode
        runtime.requestRender()
    }

    /// The clouds of the opening keep their distance from the fog behind them when it grows dark.
    private var cloudTint: SIMD3<Float> {
        guard opening != nil else { return [0.57, 0.60, 0.63] }

        // One factor for all channels, or the violet of the street's fog would leave the clouds brown.
        return [0.35, 0.35, 0.39] * (light.backgroundLuminance / OpeningLight.street.backgroundLuminance)
    }

    private var streetShader: String { lightingMode == .dynamic ? LitStreet.id : OpeningFog.id }

    private func clearLighting() {
        lights?.remove()
        lights = nil
        clearAtmosphere()
        lightingMode = .original
        scene.environment.ambientLight = .rendererDefault
        scene.renderSettings.shadow.isEnabled = false
    }

    private func clearAtmosphere() {
        guard let air else { return }

        air.remove()
        self.air = nil
        if let metal = runtime.renderer as? MetalRenderer {
            metal.setEnvironmentTexture(nil, sourceURL: nil)
            metal.environmentIntensity = 1
        }
        if let mapBackground { scene.environment.background = mapBackground }
    }

    /// Switches the look of the current location. ``install(_:materialDirectory:)`` returns to the original one.
    package func setLighting(_ mode: LightingMode) throws {
        guard mode != lightingMode else { return }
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
            try registerLitStreet(on: metal)
        }
        clearLighting()
        lightingMode = mode
        combatParticles?.fadesSmoothly = mode == .enhanced
        try lightScene()
        let enhanced = mode == .enhanced
        for draw in openingMaterials { light(draw) }
        for material in [impacts?.marks.material, litter?.material].compactMap({ $0 }) { light(material) }
        for mesh in [harry, cherylActor, item] + enemies {
            guard let shader = mesh.material as? ShaderMaterial, let original = shader.nonRasterFallback else {
                continue
            }
            shader.shaderID = streetShader
            shader.baked = enhanced ? Self.litActor(original) : nil
        }
        runtime.requestRender()
    }

    private func registerLitStreet(on metal: MetalRenderer) throws {
        guard !hasLitStreet else { return }

        try LitStreet.register(on: metal)
        hasLitStreet = true
    }

    /// In Enhanced, a surface with a chosen detail mode keeps the look it has in Dynamic. The others use the standard
    /// materials.
    private func light(_ draw: OpeningDraw) {
        let enhanced = lightingMode == .enhanced
        let detailed = draw.surface.flatMap { surfaces[$0] }.map { $0.mode != .original } ?? false
        let painted = enhanced && detailed
        LitStreet.setDistanceFog(painted, on: draw.shader)
        draw.shader.shaderID = painted ? LitStreet.id : streetShader
        draw.shader.baked = enhanced && !detailed ? draw.enhanced : nil
    }

    /// Sets the lights, fog and sky of the current mode.
    private func lightScene() throws {
        let enhanced = lightingMode == .enhanced
        scene.renderSettings.fog = MapEnvironment.openingFog(enabled: enhanced && fogMode != .off)
        guard lightingMode != .original else {
            if light != .street { applyLight() }
            return
        }

        if enhanced {
            setAmbientLight()
        }
        if enhanced, overcastSky, let metal = runtime.renderer as? MetalRenderer {
            try StreetAtmosphere.apply(to: scene, renderer: metal, fog: fogMode != .off)
            let air = StreetAir(camera: camera)
            air.isVisible = fogMode != .off
            self.air = air
        }

        let sun = air != nil ? StreetAtmosphere.sunLight : enhanced ? StreetLights.enhancedSun : 1
        lights = StreetLights(parent: scene.root, sun: sun)
        scene.renderSettings.shadow = StreetLights.shadows(shadowStyle)
        if light != .street { applyLight() }
    }

    private func setAmbientLight() {
        let color = Self.ambientLight * light.gain
        scene.environment.ambientLight = .color(Vector3(color.x, color.y, color.z))
    }

    /// Follows the darkness of the alley and Harry's lighter. The world has none anywhere else.
    private func setLight(darkness: Float, lighter: Lighter, pose: CharacterPose?, placement: simd_float4x4) {
        guard opening != nil else { return }

        var next = OpeningLight(darkness: darkness, lighter: lighter.light)
        if let pose { next.lamp?.follow(pose, placement: placement) }
        guard next != light else { return }

        light = next
        applyLight()
    }

    private func applyLight() {
        for draw in openingMaterials {
            applyLight(to: draw.shader)
            // The crowns of the trees keep their painted light in Enhanced too.
            guard !draw.enhanced.lightingEnabled else { continue }
            draw.enhanced.colorEncoding = .linear
            draw.enhanced.color = Vector3(light.gain.x, light.gain.y, light.gain.z)
        }
        for mesh in [harry, cherylActor, item] {
            if let material = mesh.material as? ShaderMaterial { applyLight(to: material) }
        }
        if let litter { applyLight(to: litter.material) }
        particles?.setTint(cloudTint)
        lights?.dim(light.gain)
        applyLightToScene()
    }

    private func applyLight(to material: ShaderMaterial) {
        light.apply(to: material, enhanced: lightingMode == .enhanced)
    }

    private func applyLightToScene() {
        let color = light.background
        mapBackground = .color(Vector3(color.x, color.y, color.z))
        if let air, let metal = runtime.renderer as? MetalRenderer {
            air.setLight(light)
            StreetAtmosphere.setLight(light, in: scene, renderer: metal)
            return
        }

        if let mapBackground { scene.environment.background = mapBackground }
        let haze = MapEnvironment.openingFog(enabled: true, under: light).color
        scene.renderSettings.fog.color = haze
        guard lightingMode == .enhanced else { return }

        scene.environment.background = .color(haze, colorEncoding: .linear)
        setAmbientLight()
    }

    private func registerAirShader() throws {
        guard !hasAirShader, let metal = runtime.renderer as? MetalRenderer else { return }

        try StreetAir.register(on: metal)
        hasAirShader = true
    }

    /// Gives ``LightingMode/enhanced`` a sky that brightens above the fog, now or once that mode is chosen.
    /// ``install(_:materialDirectory:)`` turns this off again.
    package func setOvercastSky(_ enabled: Bool) throws {
        guard enabled != overcastSky else { return }
        if enabled { try registerAirShader() }

        overcastSky = enabled
        guard lightingMode == .enhanced else { return }

        lights?.remove()
        clearAtmosphere()
        try lightScene()
        runtime.requestRender()
    }

    package func setSurfaceMode(_ mode: LayeredMaterial.Mode, for name: String) {
        guard let surface = surfaces[name], mode != .layered || surface.hasWear else { return }
        surfaces[name]?.mode = mode
        for material in surface.materials { LayeredMaterial.setMode(mode, on: material) }
        for draw in openingMaterials where draw.surface == name { light(draw) }
        runtime.requestRender()
    }

    /// Changes the shadows of ``LightingMode/dynamic`` and ``LightingMode/enhanced``, now or once one is chosen.
    package func setShadows(_ style: ShadowStyle) {
        shadowStyle = style
        guard lightingMode != .original else { return }

        scene.renderSettings.shadow = StreetLights.shadows(style)
        runtime.requestRender()
    }

    /// Lets the street answer stray bullets. ``install(_:materialDirectory:)`` turns this off again.
    package func setSurfaceImpacts(_ enabled: Bool, combat: CombatScene?) throws {
        guard enabled != (impacts != nil) else { return }
        if enabled {
            guard supportsSurfaceImpacts, let mapNode, let metal = runtime.renderer as? MetalRenderer else {
                throw SurfaceImpacts.ImpactError.unavailable
            }
            if !hasImpactShader {
                try ImpactShader.register(on: metal)
                hasImpactShader = true
            }
            let impacts = SurfaceImpacts(
                parent: mapNode, batches: streetBatches, fog: fogMode != .off, after: combat?.strayShots)
            light(impacts.marks.material)
            self.impacts = impacts
        } else {
            clearSurfaceImpacts()
        }
        runtime.requestRender()
    }

    private func clearSurfaceImpacts() {
        impacts?.remove()
        impacts = nil
    }

    /// Strews leaves and paper over the street. ``install(_:materialDirectory:)`` turns this off again.
    package func setLitter(_ enabled: Bool) throws {
        guard enabled != showsLitter else { return }
        if enabled {
            guard supportsLitter, let mapNode else { throw StreetLitter.LitterError.unavailable }

            let litter =
                litter
                ?? StreetLitter(
                    batches: streetBatches, foliage: streetFoliage, papers: streetPapers, origin: renderOrigin,
                    fog: fogMode != .off)
            light(litter.material)
            applyLight(to: litter.material)
            litter.show(in: mapNode)
            self.litter = litter
        } else {
            litter?.hide()
        }
        for draw in openingMaterials { litter?.setSilt(enabled, on: draw.shader) }
        showsLitter = enabled
        runtime.requestRender()
    }

    /// What a preset chooses in the current location. Enhanced turns on everything the location has.
    package func settings(for preset: GraphicsPreset) -> GraphicsSettings {
        var settings = GraphicsSettings()
        guard preset == .enhanced else { return settings }

        if supportsLayeredFog { settings.fog = .layered }
        if supportsEnhancedLighting {
            settings.lighting = .enhanced
            settings.overcastSky = true
        }
        for name in surfaceNames { settings[surface: name] = hasWear(name) ? .layered : .upscaled }
        settings.surfaceImpacts = supportsSurfaceImpacts
        settings.litter = supportsLitter
        settings.enhancedTextures = hasEnhancedTextures
        return settings
    }

    /// Marks and litter take the street's lighting.
    private func light(_ material: ShaderMaterial) {
        material.shaderID = streetShader
        material.baked = lightingMode == .enhanced ? material.nonRasterFallback.map(Self.litTexture) : nil
    }

    package func setEnhancedTextures(_ enabled: Bool) {
        for variant in variants {
            variant.part.material = enabled ? variant.enhanced : variant.original
        }
        runtime.requestRender()
    }

    private func updateActor(
        _ actor: CharacterMesh, model: CharacterModel, pose: CharacterPose?,
        at position: SIMD3<Float> = .zero, yaw: Float = 0, height: Float = 0
    ) {
        if !actor.isVisible { installActor(model, mesh: actor) }
        if let pose {
            actor.pose(pose.joints, variants: pose.variants)
            if opening != nil, let material = actor.material as? ShaderMaterial, material.shaderID == OpeningFog.id {
                BoneOrigins.apply(pose.joints, to: material)
            }
        }
        actor.place(at: position + [0, height, 0] - renderOrigin, yaw: yaw)
    }

    /// Returns the pose that Harry shows.
    private func updateHarry(
        _ player: TownPlayer?, combat: CombatScene?, weapon: Weapon?, hero: CharacterModel
    ) -> CharacterPose? {
        guard let player, mapNode != nil else {
            if harry.isVisible { harry.clear() }
            return nil
        }

        let hero = combatAssets?.hero ?? hero
        let pose: CharacterPose?
        if let combat, let weapon, let arm = combatAssets?[weapon] {
            let running = player.action == .run || player.action == .runLeft || player.action == .runRight
            let action = combat.fullBody
            pose = arm.pose(
                hero: hero, locomotion: action ?? player.sample,
                from: action == nil ? player.previous : combat.actionFrom,
                blend: action == nil ? player.blend : combat.actionBlend,
                upper: combat.actionUpper ?? (action == nil ? combat.torsoPose : nil),
                weight: action == nil ? 1 : 1 - combat.actionBlend,
                pitch: combat.pitch, yaw: combat.twist,
                running: running && combat.overlay == nil && action == nil,
                mapBank: combat.reacting ? combatAssets?.bank(combat.reaction) : nil)
            updateActor(
                item, model: arm.model, pose: pose, at: player.position,
                yaw: player.yaw, height: HeroStance.originHeight)
        } else if let combat, let fall = combat.fall, let combatAssets {
            pose = combatAssets.deathPose(
                fall, from: combat.actionFrom, blend: combat.actionBlend,
                reaction: combat.reaction)
        } else {
            pose = hero.pose(
                sample: player.sample, from: player.previous, blend: player.blend,
                stabilizeIdle: true, opening: opening, headYaw: player.headYaw,
                raisesLighter: player.carriesLighter)
        }
        updateActor(
            harry, model: hero, pose: pose, at: player.position,
            yaw: player.yaw, height: HeroStance.originHeight)

        return pose
    }

    /// From Harry's own space to the renderer's, as ``CharacterMesh/place(at:yaw:)`` puts him there.
    private func harryPlacement(_ player: TownPlayer) -> simd_float4x4 {
        let origin = player.position + [0, HeroStance.originHeight, 0] - renderOrigin
        var placement = simd_float4x4(simd_quatf(angle: -player.yaw, axis: [0, 1, 0]))
        placement.columns.3 = SIMD4(origin, 1)
        return placement
    }

    /// Only Enhanced draws a new flame. The others keep the sprite, but no light with shadows follows its jumps.
    /// - Parameter camera: In the renderer's space.
    private func updateFlame(
        _ lighter: Lighter, pose: CharacterPose?, placement: simd_float4x4, time: Double, camera: CameraPose
    ) {
        let isEnhanced = lightingMode == .enhanced
        flame?.update(
            isEnhanced ? nil : lighter.flame, pose: pose, placement: placement, eye: camera.position, yaw: camera.yaw,
            pitch: camera.pitch)

        let hand = lighter.flame.flatMap { _ in pose }.map { pose in
            let point = pose.joints[LighterSprite.hand] * SIMD4(LighterFlame.rest, 1)
            return SIMD3(point.x, point.y, point.z)
        }
        flameMotion.follow(hand, placement: placement, time: time)
        lights?.updateLighter(flameMotion, share: lighter.light)
        if isEnhanced {
            fire?.update(
                flameMotion, share: lighter.light, time: time, eye: camera.position, yaw: camera.yaw,
                pitch: camera.pitch)
        } else {
            fire?.hide()
        }
    }

    private func updateEnemies(_ combat: CombatScene?) {
        let figures = combat?.figures ?? []
        for i in enemies.indices where i >= figures.count && enemies[i].isVisible {
            enemies[i].clear()
            enemyModels[i] = nil
        }

        for (slot, figure) in figures.enumerated() {
            guard let figure else { continue }

            if enemies.count == slot { enemies.append(CharacterMesh(parent: scene.root)) }
            let mesh = enemies[slot]
            if enemyModels[slot] != figure.model.name {
                mesh.clear()
                enemyModels[slot] = figure.model.name
            }
            updateActor(
                mesh, model: figure.model, pose: figure.pose, at: figure.position, yaw: figure.yaw,
                height: figure.height)
            TranslucentBody.setFade(figure.fade, on: mesh.material)
        }
    }

    package func render(
        camera pose: CameraPose, fov: Float, player: TownPlayer?, hero: CharacterModel,
        sceneTime: Double = 0, cheryl: OpeningCheryl? = nil, combat: CombatScene? = nil,
        weather: StreetWeather = StreetWeather(), darkness: Float = 0, drops: [RainDrop] = [],
        lighter: Lighter = Lighter()
    ) {
        updateEnemies(combat)
        let weapon = player != nil && combat?.fall == nil ? combat?.weapon : nil
        if equipped != weapon {
            item.clear()
            equipped = weapon
        }
        let harryPose = updateHarry(player, combat: combat, weapon: weapon, hero: hero)
        let placement = player.map { harryPlacement($0) } ?? matrix_identity_float4x4
        setLight(darkness: darkness, lighter: lighter, pose: harryPose, placement: placement)
        if let cheryl, let model = cherylModel, mapNode != nil {
            let pose = model.pose(sample: cheryl.sample, from: cheryl.blend.previous, blend: cheryl.blend.weight)
            updateActor(
                cherylActor, model: model, pose: pose,
                at: cheryl.position, yaw: cheryl.yaw, height: cherylHeight)
        } else if cherylActor.isVisible {
            cherylActor.clear()
        }
        let p = pose.position - renderOrigin, yaw = pose.yaw, pitch = pose.pitch
        lights?.update(combat?.effects.flash, origin: renderOrigin)
        updateFlame(
            lighter, pose: harryPose, placement: placement, time: sceneTime,
            camera: CameraPose(position: p, yaw: yaw, pitch: pitch))
        if let combat {
            combatParticles?.update(
                combat.effects, eye: p, origin: renderOrigin, yaw: yaw, pitch: pitch, fog: fogMode != .off)
            impacts?.update(
                combat.strayShots,
                view: ImpactBurst.View(
                    eye: p, right: SIMD3(cos(yaw), 0, sin(yaw)),
                    up: SIMD3(sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch))),
                origin: renderOrigin)
        }
        beamMesh?.update(
            combat?.effects.beam, cord: combat?.effects.starterCord, eye: p,
            origin: renderOrigin, yaw: yaw, pitch: pitch, fov: fov)
        snow?.setWeather(share: Float(weather.flakes) / Float(StreetWeather.particleCount), strength: light.snow)
        rain?.update(
            drops, camera: pose, origin: renderOrigin, fov: fov, splashShift: weather.splashShift, light: light,
            isLit: lighter.isBurning)
        snow?.update(eye: p, yaw: yaw, pitch: pitch, fov: fov, time: Float(sceneTime))
        if let (layer, part) = foliage, lastAngles != SIMD2(yaw, pitch) {
            lastAngles = SIMD2(yaw, pitch)
            let right = SIMD3<Float>(cos(yaw), 0, sin(yaw))
            let up = SIMD3<Float>(sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch))
            part.mesh.mutateVertices { vertices in
                for (i, sprite) in layer.sprites.enumerated() {
                    let x = right * sprite.halfWidth, y = up * sprite.halfHeight
                    for (k, offset) in [y, x, -x, -x, x, -y].enumerated() {
                        let v = sprite.center - renderOrigin + offset
                        vertices[i * 6 + k].position = Vector3(v.x, v.y, v.z)
                    }
                }
            }
        }
        output.present(camera: pose, origin: renderOrigin, fov: fov)
    }
}
