import AtomicBase
import CoreGraphics
import SH1Assets
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Game
@testable import SH1Rendering

/// The light follows all flames together. They stay close to their mean, and without them it is dark.
@Test @MainActor func pitGlowFollowsTheFlames() {
    var pit = FirePit(), sum: Float = 0
    let pictures = 1500
    for _ in 0..<pictures {
        pit.update(raw: PitFire.picture)
        let glow = PitLights.glow(of: pit.particles)
        #expect((0.85...1.15).contains(glow))
        sum += glow
    }
    #expect(abs(sum / Float(pictures) - 1) < 0.02)

    let spark = FireParticle(shape: .spark, position: .zero, tint: [255, 255, 255])
    #expect(PitLights.glow(of: [spark]) == 0)
}

/// The room in Enhanced against its original look.
@Test(.needsDisc, .needsMetal)
@MainActor func boilerRoomLights() async throws {
    let room = try LitRoom()
    #expect(room.stage.supportsEnhancedLighting && !room.stage.supportsDynamicLighting)
    var expected = GraphicsSettings()
    expected.lighting = .enhanced
    #expect(room.stage.settings(for: .enhanced) == expected && room.stage.modTitles.isEmpty)
    #expect(throws: LitStreet.LightingError.self) { try room.stage.setLighting(.dynamic) }

    let original = try await room.picture()
    try room.stage.setLighting(.enhanced)
    let lit = try await room.picture()
    #expect(lit != original)
    #expect(try await room.picture() == lit)

    // Harry stands in both lights and throws a shadow on the floor behind him.
    let empty = try await room.picture(showsHarry: false)
    #expect(room.level(lit, at: room.shadow) < 0.6 * room.level(empty, at: room.shadow))
    #expect(abs(room.level(lit, at: room.openFloor) - room.level(empty, at: room.openFloor)) < 1)

    // The fire gives most of the light, and the lamp the rest.
    let full = room.level(lit, at: room.openFloor)
    let embers = try await room.picture(glow: 0.5)
    #expect(room.level(embers, at: room.openFloor) < 0.8 * full)
    let dimmed = try await room.picture(lamp: 0)
    #expect(room.level(dimmed, at: room.openFloor) < 0.95 * full)

    // Another look or another map leaves nothing behind.
    try room.stage.setLighting(.original)
    #expect(try await room.picture() == original)
    #expect(room.lights.isEmpty)
    try room.stage.setLighting(.enhanced)
    #expect(room.lights.count == 2)
    room.stage.install(World(map: try TestDisc.map(.town, loadStory: false)))
    #expect(room.lights.isEmpty)
}

/// The light comes from the pit and fades on the way to the walls.
@Test(.needsDisc, .needsMetal)
@MainActor func boilerRoomGetsDarkerFromTheFireToTheWalls() async throws {
    let room = try LitRoom()
    try room.stage.setLighting(.enhanced)
    let levels = try await room.floorLevels(at: [2.6, 4, 5.5, 7])
    #expect(zip(levels, levels.dropFirst()).allSatisfy { $0 > 1.15 * $1 }, "\(levels)")
    #expect(levels[0] > 3 * levels[3] && levels[3] > 3, "\(levels)")
}

/// The fire lights nothing in the original. Its light in Enhanced must not make the floor by the pit brighter than there.
@Test(.needsDisc, .needsMetal)
@MainActor func boilerRoomIsAsDarkAsTheOriginal() async throws {
    let room = try LitRoom()
    let original = try await room.floorLevels(at: [2])[0]
    try room.stage.setLighting(.enhanced)
    let lit = try await room.floorLevels(at: [2])[0]
    #expect(abs(lit - original) < 0.1 * original, "\(lit) against \(original)")
}

/// The original light takes the normals of the disc as they are. The light of Enhanced corrects those that the disc has
/// smoothed too far around a fold.
@Test(.needsDisc, .needsMetal)
@MainActor func boilerRoomLightsHarryByTheRightNormals() async throws {
    let room = try LitRoom()
    func normals() async throws -> [SIMD3<Float>] {
        _ = try await room.picture()
        return try room.harryNormals()
    }

    let original = try await normals()
    try room.stage.setLighting(.enhanced)
    let lit = try await normals()
    let hero = try TestDisc.combatAssets().hero
    let pairs = zip(try #require(hero.skin.parts.first).corners, try #require(hero.litSkin().parts.first).corners)
    let wrong = pairs.map { simd_distance($0.normal, $1.normal) > 0.01 }
    #expect(wrong.contains(true) && original.count == wrong.count && lit.count == wrong.count)
    #expect(zip(original, lit).map { simd_distance($0, $1) > 0.01 } == wrong)

    try room.stage.setLighting(.original)
    #expect(try await normals() == original)
}

/// The shader of the room is there for its speed. It must draw what the engine's own material draws.
@Test(.needsDisc, .needsMetal)
@MainActor func boilerRoomLooksLikeTheEnginesMaterial() async throws {
    let room = try LitRoom()
    try room.stage.setLighting(.enhanced)
    let own = room.nodes.filter { $0.name != "Shader warm-up" }.compactMap {
        $0.getComponent(MeshComponent.self)?.material as? ShaderMaterial
    }
    .filter { $0.shaderID == PitSurface.id }
    #expect(own.count >= 6 && own.allSatisfy { $0.baked == nil })

    let views: [CameraPose?] = [nil, CameraPose(position: FirePit.center + [3, 2, 6], yaw: 0.4, pitch: 0.2)]
    for view in views {
        for material in own { material.baked = nil }
        let fast = try await room.picture(from: view)
        for material in own { material.baked = material.nonRasterFallback.map { Stage.litTexture($0) } }
        let slow = try await room.picture(from: view)
        #expect(fast != slow)
        let distances = zip(fast, slow).map { abs(Int($0) - Int($1)) }
        #expect(distances.count { $0 > 24 } < distances.count / 1000)
        #expect(Float(distances.reduce(0, +)) / Float(distances.count) < 1)
    }

    try room.stage.setLighting(.original)
    #expect(own.allSatisfy { $0.shaderID != PitSurface.id && $0.baked == nil })
}

/// Which lights burn, how they change with the world, and what throws shadows.
@Test(.needsDisc, .needsMetal)
@MainActor func boilerRoomLightsFollowTheWorld() async throws {
    let room = try LitRoom()
    try room.stage.setLighting(.enhanced)
    _ = try await room.picture()
    let ambient = PitLights.ambient
    #expect(room.stage.output.scene.environment.ambientLight == .color(Vector3(ambient.x, ambient.y, ambient.z)))
    // Harry has no flashlight here.
    let nodes = room.nodes
    #expect(nodes.filter { $0.name.hasPrefix("Flashlight") }.allSatisfy { !$0.isVisible })

    let first = room.intensities
    for _ in 0..<40 { room.tick() }
    _ = try await room.picture()
    let second = room.intensities
    #expect(first.count == 2 && zip(first, second).allSatisfy { abs($0 - $1) > 0.01 })

    // Every part of the floor lies flat, and nothing else does without a shadow.
    let parts = nodes.compactMap { $0.getComponent(MeshComponent.self) }.filter { $0.mesh.vertices.count > 300 }
    let flat = parts.filter { part in part.mesh.vertices.allSatisfy { abs($0.position.y) < 0.02 } }
    #expect(!flat.isEmpty && flat.allSatisfy { !$0.castsShadows })
    #expect(parts.contains { $0.castsShadows })
}

/// A mod works everywhere unless it lists its locations.
@Test(.needsDisc, .needsMetal)
@MainActor func modsChooseTheirLocations() throws {
    struct Anywhere: StreetMod { let title = "Anywhere" }
    struct Outside: StreetMod {
        let title = "Outside"
        let locations = ModLocations.only([.opening])
    }

    let resources = try TestDisc.combatAssets()
    let stage = try Stage(mods: [Anywhere(), Outside()]) { _ in }
    stage.install(World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources))
    #expect(stage.modTitles == ["Anywhere", "Outside"])
    stage.install(World(map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: resources))
    #expect(stage.modTitles == ["Anywhere"])
}

/// A shot lights the room, as on the street.
@Test(.needsDisc, .needsMetal)
@MainActor func boilerRoomFlash() async throws {
    let room = try LitRoom()
    try room.stage.setLighting(.enhanced)
    let before = try await room.picture()
    try room.fire()
    let flash = try await room.picture()
    #expect(room.level(flash, at: room.muzzle) > room.level(before, at: room.muzzle) + 5)
}

/// The two layers of the floor would shade each other in stripes, so they throw no shadows.
@Test(.needsDisc) @MainActor func boilerRoomFloorThrowsNoShadow() throws {
    let map = try TestDisc.map(.boilerRoom, loadStory: false)
    var floor = 0, rest = 0
    for batch in map.batches {
        let split = PitLights.split(batch.drawnCorners, atlas: batch.atlas)
        #expect(split.pierced.isEmpty)
        floor += split.floor.count / 3
        rest += split.solid.count / 3
    }
    // Counted by height in SU00FF.IPD.
    #expect(floor == 512 && rest == 852)
}

/// The shader of the room can only throw solid shadows, so whatever lets light through stays with the engine's material.
@Test(.needsDisc) @MainActor func boilerRoomKnowsWhatLetsLightThrough() throws {
    let map = try TestDisc.map(.boilerRoom, loadStory: false)
    let grates = map.batches.map { PitLights.split($0.overlays, atlas: $0.atlas).pierced.count / 3 }
    #expect(grates.reduce(0, +) == 64)
    for prop in map.props {
        for batch in prop.batches {
            let split = PitLights.split(batch.drawnCorners, atlas: batch.atlas, isMoving: true)
            #expect(split.floor.isEmpty && !split.solid.isEmpty && !split.pierced.isEmpty, "\(prop.kind)")
        }
    }
}

@MainActor private final class LitRoom {
    private static let size = CGSize(width: 480, height: 360)
    /// Half the side of a measured square, in pixels.
    static let reach = 8

    let stage: Stage
    private var world: World
    private let hero: CharacterModel
    private let camera: CameraPose

    /// On the floor: behind Harry as seen from the pit, far from him, and under his weapon.
    var shadow: SIMD3<Float> { harry + [0, 0, 1.4] }
    var openFloor: SIMD3<Float> { harry + [2.6, 0, 0.4] }
    var muzzle: SIMD3<Float> { harry + [0.7, 0, -0.6] }

    private var harry: SIMD3<Float> { world.visiblePlayer?.position ?? .zero }

    /// The nodes of the map's own lights.
    var lights: [Node] {
        stage.output.scene.root.children.filter { ["Boiler room lamp", "Pit fire light"].contains($0.name) }
    }

    var intensities: [Float] { lights.compactMap { $0.getComponent(LightComponent.self)?.intensity } }

    var nodes: [Node] {
        func below(_ node: Node) -> [Node] { node.children + node.children.flatMap(below) }
        return below(stage.output.scene.root)
    }

    init() throws {
        let resources = try TestDisc.combatAssets()
        world = World(map: try TestDisc.map(.boilerRoom, loadStory: false), combatAssets: resources)
        hero = resources.hero
        // From above, with Harry's back to the lower edge.
        let start = try #require(world.visiblePlayer).position
        camera = CameraPose(position: start + [0.8, 5.5, 3.2], yaw: 0, pitch: 1.05)
        stage = try Stage { _ in }
        stage.install(world)
        for _ in 0..<120 { tick() }
    }

    func tick() { world.advance(seconds: 1.0 / 120, controls: [], running: false) }

    func fire() throws {
        world.combatKey(.attack, down: true)
        for _ in 0..<240 where world.combat?.effects.flash == nil { tick() }
        world.combatKey(.attack, down: false)
        _ = try #require(world.combat?.effects.flash)
    }

    /// - Parameters:
    ///   - other: Another camera than the one over Harry.
    ///   - glow: What is left of the flames' color.
    ///   - lamp: What is left of the lamp.
    func picture(
        from other: CameraPose? = nil, showsHarry: Bool = true, glow: Float = 1, lamp: Float = 1
    ) async throws -> [UInt8] {
        // The first frame after a change still compiles and uploads.
        for _ in 0..<2 {
            render(from: other ?? camera, showsHarry: showsHarry, glow: glow, lamp: lamp)
            _ = await stage.output.renderImage(size: Self.size, shaderTime: 0)
        }
        return try #require(await stage.output.renderImage(size: Self.size, shaderTime: 0)).rgba8Pixels
    }

    /// The mean 8-bit value of the picture around a point of the room.
    func level(
        _ pixels: [UInt8], at point: SIMD3<Float>, from other: CameraPose? = nil, reach: Int = LitRoom.reach
    ) -> Float {
        let view = CameraView(other ?? camera), offset = point - view.eye
        let depth = simd_dot(offset, view.forward) * tan(world.defaultFOV * .pi / 360)
        let half = SIMD2(Float(Self.size.width), Float(Self.size.height)) / 2
        let x = Int(half.x + simd_dot(offset, view.right) / depth * half.y)
        let y = Int(half.y - simd_dot(offset, view.up) / depth * half.y)

        var sum = 0
        for row in y - reach..<y + reach {
            for column in x - reach..<x + reach {
                let start = (row * Int(Self.size.width) + column) * 4
                sum += pixels[start..<start + 3].reduce(0) { $0 + Int($1) }
            }
        }
        return Float(sum) / Float(3 * 4 * reach * reach)
    }

    /// The mean 8-bit values of the floor on circles around the pit, because its texture changes from place to place.
    func floorLevels(at radii: [Float]) async throws -> [Float] {
        let above = CameraPose(position: FirePit.center + [0, 20, 0.1], yaw: 0, pitch: .pi / 2 - 0.01)
        let pixels = try await picture(from: above, showsHarry: false)
        let angles = stride(from: Float(0), to: 2 * .pi, by: .pi / 24)

        return radii.map { metres in
            let sum = angles.reduce(Float(0)) { sum, angle in
                let point = FirePit.center + metres * [cos(angle), 0, sin(angle)]
                return sum + level(pixels, at: point, from: above, reach: 3)
            }
            return sum / 48
        }
    }

    /// The normals of Harry's body in his pose, by corner.
    func harryNormals() throws -> [SIMD3<Float>] {
        // Harry's node is the first of the characters.
        let harry = try #require(nodes.first { $0.name == "Character" }), body = try #require(harry.children.first)
        let vertices = try #require(body.getComponent(MeshComponent.self)).mesh.deformedVertices
        return vertices.map { SIMD3($0.normal.x, $0.normal.y, $0.normal.z) }
    }

    private func render(from camera: CameraPose, showsHarry: Bool, glow: Float, lamp: Float) {
        stage.render(
            camera: camera, fov: world.defaultFOV, player: showsHarry ? world.visiblePlayer : nil, hero: hero,
            sceneTime: 0, combat: world.combat, pit: world.pit)
        guard glow != 1 || lamp != 1 else { return }

        for node in lights {
            guard let light = node.getComponent(LightComponent.self) else { continue }
            light.intensity *= light.type == .spot ? lamp : glow
        }
    }
}
