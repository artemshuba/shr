import AtomicBase
import Foundation
import SH1Assets
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Game
@testable import SH1Rendering

// WorldEnvRender_LightTransform, func_80057658, func_8005A478 and the light part of Gfx_BillboardDraw at ae9ba34 (EUR),
// compiled from C with the GTE's RTPS, NCS, DPCL and GPF written from its register description. The lamp stands at the
// origin and points 15 degrees down along the view. Assumed: a square root that rounds down.

/// A vertex 1 m below the lamp. The colors are 16 times the five-bit mean over the dither pattern, for the texel
/// (16, 10, 4), with the brightness screen on top.
@Test(.needsMetal)
@MainActor func nightLightMatchesPackets() async throws {
    let wall = try NightWall()
    // The rounding of the levels and of the 8-bit picture, in the same units.
    let tolerance: Float = 6
    for row in packets {
        let street = try await wall.color(.street, light: row.light, at: row.place, normal: normals[row.normal])
        #expect(simd_reduce_max(simd_abs(street - row.street)) <= tolerance, "\(row): \(street)")
        let body = try await wall.color(.body, light: row.light, at: row.place, normal: normals[row.normal])
        #expect(simd_reduce_max(simd_abs(body - row.body)) <= tolerance, "\(row): \(body)")
    }
}

/// The light that ``LampOcclusion`` computes for a body, against the same packets.
@Test func nightBodyLightMatchesPackets() {
    let lamp = NightStreet.Lamp(position: .zero, direction: SIMD3(0, -1060, -3956) / 4096)
    for row in packets {
        let origin = SIMD3(row.place.x, -1, -row.place.y), inward = simd_normalize(normals[row.normal])
        let light = NightBodyLight(row.light.environment, lamp: lamp, origin: origin, depth: row.place.y)
        let color = light.color(normal: [-inward.x, inward.y, inward.z])
        // The mean of the dither and the brightness screen, as in the packets.
        let packet = simd_min(simd_max(SIMD3<Float>(16, 10, 4) * 8 * color - 4, .zero) / 8 + 3, [31, 31, 31])
        #expect(simd_reduce_max(simd_abs(packet * 16 - row.body)) <= 6, "\(row): \(packet * 16)")
    }
}

/// The corners of a tree crown: top, right, left and bottom, as the colors of the packet.
@Test(.needsMetal)
@MainActor func nightCrownsMatchPackets() async throws {
    let wall = try NightWall()
    let corners: [SIMD2<Float>] = [[0, 1], [1, 0], [-1, 0], [0, -1]]
    for row in crowns {
        for (corner, color) in zip(corners, row.colors) {
            let shown = try await wall.crown(light: row.light, at: row.place, corner: corner)
            let packet = simd_min(simd_max(NightWall.texel * 8 * color / 128 - 4, .zero) / 8 + 3, [31, 31, 31])
            #expect(simd_reduce_max(simd_abs(shown - packet * 16)) <= 5, "\(row) \(corner): \(shown)")
        }
    }
}

/// The subtracting body takes what the opaque one would add, and never more than the picture has below the
/// brightness screen.
@Test(.needsMetal)
@MainActor func nightTranslucentBody() async throws {
    let wall = try NightWall()
    let place = SIMD2<Float>(1, 4), floor = SIMD3<Float>(repeating: 48)
    for behind: Float in [0.8, 0.2] {
        let background = try await wall.empty(behind)
        for fade: Float in [0, 0.5, 1] {
            let light = Night.on
            let body = try await wall.color(.body, light: light, at: place, normal: normals[0], fade: fade)
            let shown = try await wall.color(
                .translucentBody, light: light, at: place, normal: normals[0], fade: fade, background: behind)
            let expected = simd_max(background - (body - floor), simd_min(floor, background))
            #expect(simd_reduce_max(simd_abs(shown - expected)) <= 6, "\(behind) \(fade): \(shown), \(expected)")
        }
    }
}

/// Faces that add their texture to the picture bring on it what an opaque one shows, up to white.
@Test(.needsMetal)
@MainActor func nightGlow() async throws {
    let wall = try NightWall()
    let place = SIMD2<Float>(1, 4), floor = SIMD3<Float>(repeating: 48)
    for behind: Float in [0, 0.2, 0.8] {
        let background = try await wall.empty(behind)
        let body = try await wall.color(.body, light: .on, at: place, normal: normals[0])
        let shown = try await wall.color(.glow, light: .on, at: place, normal: normals[0], background: behind)
        let expected = simd_min(background + body - floor, SIMD3(repeating: 31 * 16))
        #expect(simd_reduce_max(simd_abs(shown - expected)) <= 6, "\(behind): \(shown), \(expected)")
        #expect(simd_reduce_max(body - floor) > 30)
    }
}

/// BlendMode_Average: half of the picture stays, and half of what an opaque body would show comes on it.
@Test(.needsMetal)
@MainActor func nightVeil() async throws {
    let wall = try NightWall(), place = SIMD2<Float>(1, 4)
    let body = try await wall.color(.body, light: .on, at: place, normal: normals[0])
    for behind: Float in [0, 0.2, 0.8] {
        let background = try await wall.empty(behind)
        let shown = try await wall.color(.veil, light: .on, at: place, normal: normals[0], background: behind)
        #expect(simd_reduce_max(simd_abs(shown - (background + body) / 2)) <= 6, "\(behind): \(shown)")
    }
}

/// The street by night, back by day, and the Larval Stalkers in each light.
@Test(.needsDisc, .needsMetal)
@MainActor func nightOnTheStreet() async throws {
    let resources = try TestDisc.combatAssets()
    var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let stage = try Stage { _ in }
    stage.install(world)
    #expect(stage.supportsNight)

    func restart(_ time: TimeOfDay) {
        var rules = CombatRules(opponents: .larvalStalkers)
        rules.time = time
        world.reset(combatRules: rules)
        for _ in 0..<90 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    }
    /// The frame, and its change by the enemies per changed channel.
    func picture() async throws -> (pixels: [UInt8], contrast: Float) {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            sceneTime: world.sceneTime, combat: world.combat)
        let bodies = stage.output.scene.root.children.filter { $0.name == "Character" }
        let size = CGSize(width: 320, height: 200)
        let full = try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
        // Harry, his weapon and Cheryl come before the enemies.
        for body in bodies.dropFirst(3) { body.isVisible = false }
        let empty = try #require(await stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
        for body in bodies.dropFirst(3) { body.isVisible = true }
        let changes = zip(full, empty).map { abs(Float($0) - Float($1)) }.filter { $0 > 0 }
        #expect(!changes.isEmpty)
        return (full, changes.reduce(0, +) / Float(max(1, changes.count)))
    }
    func hasFlare() -> Bool {
        stage.output.scene.root.children.contains { node in
            node.children.contains { $0.name == "Lens flare" }
        }
    }
    func mean(_ pixels: [UInt8]) -> Float {
        let color = pixels.indices.filter { $0 % 4 != 3 }
        return color.reduce(0) { $0 + Float(pixels[$1]) } / Float(color.count)
    }

    restart(.day)
    // One channel of the first frame differs from every later one, so it is no reference.
    _ = try await picture()
    restart(.day)
    let day = try await picture()
    restart(.night)
    let lamp = try await picture()
    #expect(hasFlare() && stage.beamMesh?.isDark == false)
    world.toggleFlashlight()
    for _ in 0..<60 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    let dark = try await picture()
    #expect(stage.beamMesh?.isDark == true)
    restart(.day)
    let again = try await picture()
    #expect(!hasFlare())

    #expect(zip(day.pixels, again.pixels).allSatisfy(==))
    #expect(mean(day.pixels) > 2 * mean(lamp.pixels) && mean(lamp.pixels) > mean(dark.pixels) + 5)
    // Without the light the children hardly differ from the road.
    #expect(day.contrast > 4 * dark.contrast, "\(day.contrast) \(lamp.contrast) \(dark.contrast)")
}

/// Dynamic and Enhanced have a light for the flashlight. The night goes on when the lighting changes.
@Test(.needsDisc, .needsMetal, arguments: [LightingMode.dynamic, .enhanced])
@MainActor func nightUnderEveryLighting(_ mode: LightingMode) async throws {
    let resources = try TestDisc.combatAssets()
    var world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: resources)
    let stage = try Stage { _ in }
    stage.install(world)

    func restart(_ time: TimeOfDay) {
        var rules = CombatRules(opponents: .larvalStalkers)
        rules.time = time
        world.reset(combatRules: rules)
        wait()
    }
    func wait() {
        for _ in 0..<60 { world.advance(seconds: 1.0 / 120, controls: [], running: false) }
    }
    func picture() async throws -> [UInt8] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            sceneTime: world.sceneTime, combat: world.combat)
        let image = await stage.output.renderImage(size: CGSize(width: 320, height: 200), shaderTime: 0)
        return try #require(image).rgba8Pixels
    }
    func mean(_ pixels: [UInt8]) -> Float {
        let color = pixels.indices.filter { $0 % 4 != 3 }
        return color.reduce(0) { $0 + Float(pixels[$1]) } / Float(color.count)
    }
    /// The intensity of the flashlight's light, or nil while it is off.
    func beam() -> Float? {
        let node = stage.output.scene.root.children.first { $0.name == "Flashlight light" && $0.isVisible }
        return node?.getComponent(LightComponent.self)?.intensity
    }
    func isLit() -> Bool { beam() != nil }

    restart(.night)
    // The first frame may round one channel differently.
    _ = try await picture()
    let original = try await picture()
    #expect(!isLit() && stage.lensFlare?.matchesLamp == false)

    try stage.setLighting(mode)
    let lamp = try await picture()
    #expect(isLit() && lamp != original && stage.lensFlare?.matchesLamp == true)
    // His arms would shade the whole street from the lamp on his chest.
    #expect(!stage.harry.castsShadows && !stage.item.castsShadows)
    // The switch works at once, while the original still fades.
    let full = beam()
    for isOn in [false, true] {
        world.toggleFlashlight()
        world.advance(seconds: 1.0 / 60, controls: [], running: false)
        _ = try await picture()
        #expect(beam() == (isOn ? full : nil))
        #expect(isOn || world.combat?.night?.environment != .off)
    }
    wait()
    let settled = try await picture()

    try stage.setLighting(.original)
    #expect(try await picture() != settled)
    try stage.setLighting(mode)
    #expect(try await picture() == settled)
    world.toggleFlashlight()
    wait()
    let dark = try await picture()
    #expect(!isLit() && stage.harry.castsShadows && stage.item.castsShadows)

    restart(.day)
    let day = try await picture()
    #expect(!isLit() && stage.harry.castsShadows && stage.item.castsShadows)
    #expect(mean(day) > 2 * mean(lamp), "\(mean(day)) \(mean(lamp))")
    // The beam is narrow: it lights a part of the picture and leaves most of it dark.
    let lit = zip(lamp, dark).count { Int($0) > Int($1) + 10 }
    let share = Float(lit) / Float(lamp.count)
    #expect(share > 0.03 && share < 0.4, "\(share)")

    // The day after a night is the same as one without.
    let fresh = try Stage { _ in }
    fresh.install(world)
    try fresh.setLighting(mode)
    for _ in 0..<2 {
        fresh.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: resources.hero,
            sceneTime: world.sceneTime, combat: world.combat)
        _ = await fresh.output.renderImage(size: CGSize(width: 320, height: 200), shaderTime: 0)
    }
    let plain = await fresh.output.renderImage(size: CGSize(width: 320, height: 200), shaderTime: 0)
    #expect(try #require(plain).rgba8Pixels == day)
}

/// The states of the light. `burst` is a shot in the dark and `shot` one with the flashlight.
private enum Night {
    case off, early, half, on, burst, shot

    var environment: LightEnvironment {
        switch self {
        case .off: .off
        case .early: .off.mixed(with: .on, weight: 1024)
        case .half: .off.mixed(with: .on, weight: 2048)
        case .on: .on
        case .burst: .shot
        case .shot: .on.brightened(by: 1228)
        }
    }
}

/// A small wall in front of the lamp, seen from below the lamp.
@MainActor private struct NightWall {
    static let texel = SIMD3<Float>(16, 10, 4)

    private static let side = 32
    private static let fov: Float = 2
    /// The wall covers the middle pixels only, so its corners share a level.
    private static let halfSize: Float = 0.004

    private let output: RenderStage
    private let mesh: CharacterMesh
    private let crown: MeshComponent
    private let image: TextureAsset

    init() throws {
        output = try RenderStage { _ in }
        let renderer = try #require(output.runtime.renderer as? MetalRenderer)
        try NightStreet.register(on: renderer)
        mesh = CharacterMesh(parent: output.scene.root)
        crown = MeshComponent(mesh: Mesh(vertices: []))
        let node = Node(name: "Crown")
        node.addComponent(crown)
        output.scene.root.addChild(node)

        // The atlas widens five bits to eight like this.
        let color = [Self.texel.x, Self.texel.y, Self.texel.z].map { UInt8(Int($0) * 255 / 31) } + [255]
        image = TextureAsset(width: 4, height: 4, bytes: Array(repeating: color, count: 16).flatMap { $0 })
    }

    func empty(_ background: Float) async throws -> SIMD3<Float> {
        mesh.clear()
        crown.mesh.mutateVertices { $0 = [] }
        return try await middle(at: 0, background: background)
    }

    /// - Parameter normal: In the disc's axes, into the surface.
    func color(
        _ surface: NightStreet.Surface, light: Night, at place: SIMD2<Float>, normal: SIMD3<Float>, fade: Float = 0,
        background: Float = 0
    ) async throws -> SIMD3<Float> {
        crown.mesh.mutateVertices { $0 = [] }
        let material = NightStreet.body(
            image: image, as: [.translucentBody, .glow, .veil].contains(surface) ? surface : .body,
            opacityThreshold: 0.4)
        material.shaderID = surface.rawValue
        NightStreet.light(material, light.environment, lamp: Self.lamp)
        TranslucentBody.setFade(fade, on: material)
        if surface == .body { material.parameters.vector0.x = 1 - fade }

        // The bone's own axes are the disc's, in 1/256 m.
        let depth = place.y, half = Self.halfSize * depth * 256
        let corners = Self.square.map { corner in
            CharacterSkin.Corner(
                joint: 0, point: SIMD3(corner.x * half, -corner.y * half, 0), normal: -simd_normalize(normal),
                uv: [0.5, 0.5])
        }
        mesh.install(
            CharacterSkin(jointCount: 1, parts: [.init(corners: corners)]), material: material,
            jointOrigins: surface != .street)
        let scale: Float = 1 / 256
        mesh.pose([
            simd_float4x4([scale, 0, 0, 0], [0, -scale, 0, 0], [0, 0, -scale, 0], [place.x, -1, -depth, 1])
        ])
        return try await middle(at: place.x, background: background)
    }

    func crown(light: Night, at place: SIMD2<Float>, corner: SIMD2<Float>) async throws -> SIMD3<Float> {
        mesh.clear()
        let material = NightStreet.body(image: image, as: .body, opacityThreshold: 0.4)
        material.shaderID = NightStreet.Surface.crown.rawValue
        NightStreet.light(material, light.environment, lamp: Self.lamp)
        crown.material = material
        let anchor = Vector3(place.x, -1, -place.y), half = Self.halfSize * place.y
        crown.mesh.mutateVertices { vertices in
            vertices = Self.square.map {
                Vertex(
                    position: anchor + Vector3($0.x * half, $0.y * half, 0), color: anchor, uv: Vector2(0.5, 0.5),
                    uv1: Vector2(corner.x, corner.y))
            }
        }
        return try await middle(at: place.x, background: 0)
    }

    private static let square: [SIMD2<Float>] = [[-1, -1], [1, -1], [1, 1], [1, 1], [-1, 1], [-1, -1]]
    private static let lamp = NightStreet.Lamp(
        position: .zero, direction: SIMD3(0, -1060, -3956) / 4096)

    /// The middle pixel in 1/16 of a five-bit step.
    private func middle(at x: Float, background: Float) async throws -> SIMD3<Float> {
        output.scene.environment.background = .color(Vector3(background, background, background))
        output.present(camera: CameraPose(position: [x, -1, 0], yaw: 0, pitch: 0), origin: .zero, fov: Self.fov)
        let size = CGSize(width: Self.side, height: Self.side)
        let shot = try #require(await output.renderImage(size: size, shaderTime: 0))
        let middle = (Self.side * Self.side / 2 + Self.side / 2) * 4
        let bytes = shot.rgba8Pixels[middle..<(middle + 3)].map { Float($0) * 31 * 16 / 255 }
        return [bytes[0], bytes[1], bytes[2]]
    }
}

/// In the disc's axes, into the surface.
private let normals: [SIMD3<Float>] = [[0, 0, 127], [0, 127, 0], [0, 90, 90], [73, 0, 104]]

/// The place holds the metres to the right of the lamp and in front of it.
private let packets: [(light: Night, place: SIMD2<Float>, normal: Int, street: SIMD3<Float>, body: SIMD3<Float>)] = [
    (.off, [0, 1], 1, [82, 86, 66], [82, 86, 66]),
    (.off, [1, 1], 0, [82, 86, 66], [82, 86, 66]),
    (.off, [1, 1], 3, [82, 86, 66], [82, 86, 66]),
    (.off, [2, 1], 2, [82, 86, 66], [82, 86, 66]),
    (.off, [0, 2], 1, [76, 78, 62], [74, 78, 62]),
    (.off, [1, 2], 0, [76, 78, 62], [74, 78, 62]),
    (.off, [1, 2], 3, [76, 78, 62], [74, 78, 62]),
    (.off, [2, 2], 2, [76, 78, 62], [74, 78, 62]),
    (.off, [0, 4], 1, [66, 68, 56], [66, 68, 56]),
    (.off, [1, 4], 0, [66, 68, 56], [66, 68, 56]),
    (.off, [1, 4], 3, [66, 68, 56], [66, 68, 56]),
    (.off, [2, 4], 2, [66, 68, 56], [66, 68, 56]),
    (.off, [0, 8], 1, [50, 52, 48], [50, 52, 48]),
    (.off, [1, 8], 0, [50, 52, 48], [50, 52, 48]),
    (.off, [1, 8], 3, [50, 52, 48], [50, 52, 48]),
    (.off, [2, 8], 2, [50, 52, 48], [50, 52, 48]),
    (.early, [0, 1], 1, [306, 282, 166], [294, 270, 160]),
    (.early, [1, 1], 0, [182, 170, 108], [174, 162, 104]),
    (.early, [1, 1], 3, [218, 202, 124], [204, 188, 118]),
    (.early, [2, 1], 2, [110, 102, 72], [106, 100, 72]),
    (.early, [0, 2], 1, [128, 120, 82], [122, 116, 80]),
    (.early, [1, 2], 0, [144, 134, 90], [136, 124, 86]),
    (.early, [1, 2], 3, [152, 142, 94], [140, 130, 88]),
    (.early, [2, 2], 2, [104, 98, 70], [100, 94, 68]),
    (.early, [0, 4], 1, [72, 70, 56], [68, 66, 54]),
    (.early, [1, 4], 0, [82, 78, 60], [78, 72, 58]),
    (.early, [1, 4], 3, [82, 78, 60], [76, 72, 58]),
    (.early, [2, 4], 2, [74, 70, 56], [72, 68, 56]),
    (.early, [0, 8], 1, [52, 50, 48], [50, 50, 48]),
    (.early, [1, 8], 0, [52, 50, 48], [50, 50, 48]),
    (.early, [1, 8], 3, [52, 50, 48], [50, 50, 48]),
    (.early, [2, 8], 2, [52, 50, 48], [50, 50, 48]),
    (.half, [0, 1], 1, [376, 302, 166], [496, 358, 166]),
    (.half, [1, 1], 0, [358, 290, 162], [330, 268, 152]),
    (.half, [1, 1], 3, [376, 302, 166], [410, 332, 166]),
    (.half, [2, 1], 2, [168, 140, 88], [158, 132, 86]),
    (.half, [0, 2], 1, [224, 184, 110], [204, 168, 104]),
    (.half, [1, 2], 0, [268, 218, 128], [236, 192, 116]),
    (.half, [1, 2], 3, [286, 232, 134], [250, 206, 120]),
    (.half, [2, 2], 2, [162, 136, 86], [148, 124, 82]),
    (.half, [0, 4], 1, [80, 70, 54], [76, 68, 54]),
    (.half, [1, 4], 0, [118, 100, 70], [106, 92, 66]),
    (.half, [1, 4], 3, [116, 100, 70], [104, 90, 64]),
    (.half, [2, 4], 2, [96, 82, 62], [86, 76, 58]),
    (.half, [0, 8], 1, [52, 50, 48], [48, 48, 48]),
    (.half, [1, 8], 0, [54, 50, 48], [50, 48, 48]),
    (.half, [1, 8], 3, [52, 50, 48], [50, 48, 48]),
    (.half, [2, 8], 2, [52, 50, 48], [48, 48, 48]),
    (.on, [0, 1], 1, [496, 358, 166], [496, 358, 166]),
    (.on, [1, 1], 0, [496, 358, 166], [496, 358, 166]),
    (.on, [1, 1], 3, [496, 358, 166], [496, 358, 166]),
    (.on, [2, 1], 2, [344, 240, 126], [308, 216, 116]),
    (.on, [0, 2], 1, [496, 358, 166], [476, 326, 164]),
    (.on, [1, 2], 0, [496, 358, 166], [496, 358, 166]),
    (.on, [1, 2], 3, [496, 358, 166], [496, 358, 166]),
    (.on, [2, 2], 2, [388, 270, 138], [346, 240, 126]),
    (.on, [0, 4], 1, [158, 118, 72], [144, 110, 68]),
    (.on, [1, 4], 0, [342, 240, 126], [304, 214, 114]),
    (.on, [1, 4], 3, [332, 232, 122], [296, 210, 112]),
    (.on, [2, 4], 2, [236, 170, 96], [212, 152, 88]),
    (.on, [0, 8], 1, [78, 66, 50], [54, 50, 48]),
    (.on, [1, 8], 0, [118, 92, 62], [106, 84, 58]),
    (.on, [1, 8], 3, [110, 86, 60], [100, 80, 56]),
    (.on, [2, 8], 2, [98, 78, 56], [88, 72, 54]),
    (.shot, [0, 1], 1, [496, 358, 166], [496, 358, 166]),
    (.shot, [1, 1], 0, [496, 358, 166], [496, 358, 166]),
    (.shot, [1, 1], 3, [496, 358, 166], [496, 358, 166]),
    (.shot, [2, 1], 2, [408, 282, 144], [368, 256, 134]),
    (.shot, [0, 2], 1, [496, 358, 166], [476, 326, 164]),
    (.shot, [1, 2], 0, [496, 358, 166], [496, 358, 166]),
    (.shot, [1, 2], 3, [496, 358, 166], [496, 358, 166]),
    (.shot, [2, 2], 2, [456, 316, 158], [408, 282, 144]),
    (.shot, [0, 4], 1, [180, 132, 80], [168, 124, 76]),
    (.shot, [1, 4], 0, [410, 284, 144], [364, 252, 132]),
    (.shot, [1, 4], 3, [398, 276, 142], [354, 246, 128]),
    (.shot, [2, 4], 2, [292, 206, 112], [258, 184, 102]),
    (.shot, [0, 8], 1, [88, 72, 54], [62, 54, 48]),
    (.shot, [1, 8], 0, [142, 106, 68], [128, 98, 64]),
    (.shot, [1, 8], 3, [134, 102, 66], [120, 92, 62]),
    (.shot, [2, 8], 2, [116, 90, 62], [106, 84, 58]),
    (.burst, [0, 1], 1, [150, 118, 80], [252, 192, 116]),
    (.burst, [1, 1], 0, [150, 118, 80], [232, 176, 108]),
    (.burst, [1, 1], 3, [150, 118, 80], [270, 202, 122]),
    (.burst, [2, 1], 2, [150, 118, 80], [150, 118, 80]),
    (.burst, [0, 2], 1, [150, 118, 80], [200, 154, 98]),
    (.burst, [1, 2], 0, [150, 118, 80], [218, 166, 104]),
    (.burst, [1, 2], 3, [150, 118, 80], [228, 172, 106]),
    (.burst, [2, 2], 2, [150, 118, 80], [154, 120, 80]),
    (.burst, [0, 4], 1, [118, 96, 68], [114, 92, 66]),
    (.burst, [1, 4], 0, [140, 112, 76], [134, 106, 74]),
    (.burst, [1, 4], 3, [140, 110, 76], [132, 106, 74]),
    (.burst, [2, 4], 2, [122, 98, 68], [118, 96, 68]),
    (.burst, [0, 8], 1, [92, 76, 58], [88, 72, 56]),
    (.burst, [1, 8], 0, [92, 76, 58], [90, 74, 58]),
    (.burst, [1, 8], 3, [92, 76, 58], [90, 74, 58]),
    (.burst, [2, 8], 2, [92, 76, 58], [90, 74, 58]),
]

private let crowns: [(light: Night, place: SIMD2<Float>, colors: [SIMD3<Float>])] = [
    (.off, [1, 1], [[21, 38, 55], [21, 38, 55], [21, 38, 55], [21, 38, 55]]),
    (.off, [1, 2], [[17, 31, 45], [17, 31, 45], [17, 31, 45], [17, 31, 45]]),
    (.off, [1, 4], [[13, 23, 33], [13, 23, 33], [13, 23, 33], [13, 23, 33]]),
    (.off, [1, 8], [[5, 10, 14], [5, 10, 14], [5, 10, 14], [5, 10, 14]]),
    (.early, [1, 1], [[58, 84, 112], [23, 33, 45], [56, 81, 108], [21, 30, 41]]),
    (.early, [1, 2], [[45, 65, 87], [30, 43, 60], [45, 64, 87], [29, 41, 57]]),
    (.early, [1, 4], [[16, 23, 32], [15, 22, 30], [16, 23, 32], [14, 21, 29]]),
    (.early, [1, 8], [[5, 8, 11], [5, 8, 11], [5, 8, 11], [5, 8, 11]]),
    (.half, [1, 1], [[92, 116, 142], [24, 31, 38], [88, 111, 136], [20, 25, 32]]),
    (.half, [1, 2], [[65, 82, 101], [36, 46, 56], [64, 81, 100], [33, 42, 52]]),
    (.half, [1, 4], [[23, 30, 37], [19, 25, 31], [23, 30, 38], [18, 24, 30]]),
    (.half, [1, 8], [[4, 6, 7], [4, 6, 7], [4, 6, 7], [4, 6, 7]]),
    (.on, [1, 1], [[158, 167, 180], [23, 25, 26], [150, 158, 170], [14, 16, 17]]),
    (.on, [1, 2], [[145, 153, 165], [65, 68, 74], [142, 150, 162], [57, 60, 65]]),
    (.on, [1, 4], [[79, 84, 91], [56, 59, 63], [80, 85, 92], [51, 55, 59]]),
    (.on, [1, 8], [[28, 30, 32], [24, 26, 27], [28, 31, 33], [22, 24, 26]]),
    (.shot, [1, 1], [[158, 167, 180], [23, 25, 26], [150, 158, 170], [14, 16, 17]]),
    (.shot, [1, 2], [[164, 173, 186], [71, 75, 81], [161, 170, 183], [62, 66, 71]]),
    (.shot, [1, 4], [[88, 93, 101], [62, 65, 71], [89, 94, 102], [57, 61, 66]]),
    (.shot, [1, 8], [[37, 40, 43], [32, 34, 36], [38, 41, 44], [30, 32, 34]]),
    (.burst, [1, 1], [[81, 93, 118], [35, 40, 51], [78, 89, 113], [32, 37, 47]]),
    (.burst, [1, 2], [[81, 92, 117], [54, 61, 78], [80, 91, 115], [51, 58, 74]]),
    (.burst, [1, 4], [[44, 51, 65], [40, 46, 60], [45, 51, 66], [40, 46, 59]]),
    (.burst, [1, 8], [[24, 27, 36], [24, 27, 35], [24, 27, 36], [24, 27, 35]]),
]

/// In a dark room of Enhanced the flashlight shows the wall in front of Harry about as well as in the original, and
/// what is behind him stays black.
@Test(.needsDisc, .needsMetal)
@MainActor func enhancedRoomsAreBlackBehindTheFlashlight() async throws {
    let map = try TestDisc.map(Location(MapName(1, 0))), hero = try TestDisc.library().model("HERO")
    #expect(map.area?.isInterior == true)
    // The first aid room of the school. Harry looks along its wall.
    let door = try #require(
        map.story?.playableRows.compactMap { row -> (place: SIMD2<Float>, yaw: Float)? in
            guard case .room(let entry) = row.target else { return nil }
            return (entry.position, entry.yaw)
        }.first)
    var belongings = Belongings(), condition = StoryCondition()
    belongings.take(.flashlight, count: 1)
    condition.isFlashlightOn = true
    var world = World(map: map, combatAssets: try TestDisc.combatAssets(), isPractice: false)
    world.restart(
        from: StorySave(flags: [], position: door.place, yaw: door.yaw, belongings: belongings, condition: condition))
    for _ in 0..<40 { world.advance(seconds: 1.0 / 30, controls: [], running: false) }
    let stage = try Stage { _ in }
    stage.install(world)

    /// The mean of a picture from Harry's head, to his front or to his back.
    func brightness(toBack: Bool) async throws -> Float {
        var camera = world.camera
        camera.position = [world.player.groundPosition.x, 1.6, world.player.groundPosition.y]
        camera.yaw = world.player.yaw + (toBack ? .pi : 0)
        camera.pitch = 0
        stage.render(
            camera: camera, fov: 60, player: world.visiblePlayer, hero: hero, combat: world.combat,
            isIndoors: world.isIndoors, hidesHarry: true, hidesFlare: true)
        let frame = await stage.output.renderImage(size: CGSize(width: 160, height: 90), shaderTime: 0)
        let pixels = try #require(frame).rgba8Pixels
        return pixels.indices.reduce(0) { $1 % 4 == 3 ? $0 : $0 + Float(pixels[$1]) } / Float(pixels.count / 4 * 3)
    }

    let original = try await brightness(toBack: false)
    try stage.setLighting(.enhanced)
    let front = try await brightness(toBack: false), back = try await brightness(toBack: true)
    #expect(front > original * 0.4 && front < original * 1.6)
    #expect(back < front / 4)

    // Without the flashlight, all of its lights are out.
    func lamps() -> [Node] {
        stage.output.scene.root.children.filter { $0.name.hasPrefix("Flashlight") }.flatMap { [$0] + $0.children }
    }
    #expect(lamps().count == 4 && lamps().allSatisfy(\.isVisible))
    world.toggleFlashlight()
    for _ in 0..<20 { world.advance(seconds: 1.0 / 30, controls: [], running: false) }
    #expect(try await brightness(toBack: false) < front / 4)
    #expect(lamps().allSatisfy { !$0.isVisible })
}

/// The mall belongs to the streets of its town, but in its halls Enhanced has the flashlight and the darkness of rooms.
/// They follow Harry in and out, and the original look knows no difference.
@Test(.needsDisc, .needsMetal)
@MainActor func enhancedFollowsHarryIntoTheMall() async throws {
    let map = try TestDisc.map(.mall), hero = try TestDisc.library().model("HERO")
    var belongings = Belongings(), condition = StoryCondition()
    belongings.take(.flashlight, count: 1)
    condition.isFlashlightOn = true
    var world = World(map: map, combatAssets: try TestDisc.combatAssets(), isPractice: false)
    // The end of an escalator.
    world.restart(
        from: StorySave(
            flags: [], position: [165.8, -59], yaw: 0, belongings: belongings, condition: condition))
    for _ in 0..<40 { world.advance(seconds: 1.0 / 30, controls: [], running: false) }
    #expect(map.area?.isInterior == false && world.isIndoors)
    let stage = try Stage { _ in }
    stage.install(world)

    func pixels(isIndoors: Bool) async throws -> [UInt8] {
        stage.render(
            camera: world.camera, fov: world.defaultFOV, player: world.visiblePlayer, hero: hero,
            combat: world.combat, isIndoors: isIndoors)
        let frame = await stage.output.renderImage(size: CGSize(width: 160, height: 120), shaderTime: 0)
        return try #require(frame).rgba8Pixels
    }
    func haze() -> Float { stage.output.scene.renderSettings.fog.color.z }

    // The first frame may round one channel differently.
    _ = try await pixels(isIndoors: true)
    #expect(try await pixels(isIndoors: true) == pixels(isIndoors: false))

    try stage.setLighting(.enhanced)
    let hall = try await pixels(isIndoors: true), black = haze()
    let street = try await pixels(isIndoors: false)
    #expect(hall != street && black < haze() / 4)
    #expect(try await pixels(isIndoors: true) == hall)
}

/// The disc turns the normals at the ends of a bench away from its back. The lamp in front of it leaves no black corner.
@Test(.needsDisc, .needsMetal)
@MainActor func benchHasNoBlackCorner() async throws {
    let map = try TestDisc.map(.mall)
    var belongings = Belongings(), condition = StoryCondition()
    belongings.take(.flashlight, count: 1)
    condition.isFlashlightOn = true
    var world = World(map: map, combatAssets: try TestDisc.combatAssets(), isPractice: false)
    // In front of the bench by the railing.
    world.restart(
        from: StorySave(
            flags: [], position: [117.7, 102.8], yaw: .pi / 2, belongings: belongings, condition: condition))
    for _ in 0..<40 { world.advance(seconds: 1.0 / 30, controls: [], running: false) }
    let stage = try Stage { _ in }
    stage.install(world)

    /// The mean of a small picture of the back of the bench, near its end or farther in.
    func brightness(z: Float) async throws -> Float {
        var camera = world.camera
        camera.position = [119, 0.6, z]
        camera.yaw = .pi / 2
        camera.pitch = 0
        stage.render(
            camera: camera, fov: 8, player: world.visiblePlayer, hero: try TestDisc.library().model("HERO"),
            combat: world.combat, isIndoors: true, hidesHarry: true, hidesFlare: true)
        let frame = await stage.output.renderImage(size: CGSize(width: 32, height: 32), shaderTime: 0)
        let pixels = try #require(frame).rgba8Pixels
        return pixels.indices.reduce(0) { $1 % 4 == 3 ? $0 : $0 + Float(pixels[$1]) } / Float(pixels.count / 4 * 3)
    }

    let original = try await (end: brightness(z: 101.15), middle: brightness(z: 101.9))
    try stage.setLighting(.enhanced)
    let enhanced = try await (end: brightness(z: 101.15), middle: brightness(z: 101.9))
    #expect(original.end > original.middle / 4 && enhanced.end > enhanced.middle / 4, "\(original) \(enhanced)")

    try stage.setLighting(.original)
    #expect(try await abs(brightness(z: 101.15) - original.end) < 1)
}

/// Only what leans too far changes, and it keeps its direction along the face.
@Test func flatNormalsStayNearTheirFaces() throws {
    let face = SIMD3<Float>(0, 0, 1), far = simd_normalize(SIMD3<Float>(0.9, 0, 0.4))
    let limited = try #require(FlatNormals.limit(far, to: face))
    #expect(abs(simd_length(limited) - 1) < 0.001 && abs(limited.z - FlatNormals.least) < 0.001)
    #expect(limited.x > 0 && limited.y == 0)
    for kept in [face, simd_normalize(SIMD3<Float>(0.4, 0, 0.9)), -face, .zero] {
        #expect(FlatNormals.limit(kept, to: face) == nil)
    }
}
