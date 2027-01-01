import AtomicBase
import CoreGraphics
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

@Test func lighterReplacesTheDarkness() throws {
    let light = OpeningLight(darkness: 1, lighter: 1)
    let lamp = try #require(light.lamp)
    #expect(light.tint * 128 == [128, 102, 76] && light.fog == .zero && light.rampOffset == -1)
    #expect(light.lift == 24 && light.rain == 18)
    #expect(lamp.base == 0 && lamp.levelMax == 146 && lamp.intensity == 0.5)
    #expect(OpeningLight(darkness: 1).lamp == nil)

    // The fog and the brightest level wait for the second half.
    let half = OpeningLight(darkness: 1, lighter: 0.5)
    #expect(half.lamp?.base == 28 && half.lamp?.levelMax == 255 && half.lamp?.intensity == 0.25)
    #expect(half.rampOffset == OpeningLight(darkness: 1).rampOffset)
    let late = OpeningLight(darkness: 1, lighter: 0.75)
    #expect(late.rampOffset < half.rampOffset && late.rampOffset > -1)
}

@Test func boneOriginsShareNumbers() {
    let origins = (0..<BoneOrigins.limit).map { SIMD3(Float($0) / 10 - 1, 1.7 - Float($0) / 9, Float($0) / 200) }
    let vectors = BoneOrigins.packed(origins)
    #expect(vectors.count == 7)
    // The arithmetic of bone_coordinate in OpeningFog.metal.
    func coordinate(_ index: Int) -> Float {
        let pair = vectors[index / 8][index / 2 % 4]
        return (index % 2 == 0 ? pair.truncatingRemainder(dividingBy: 4096) : (pair / 4096).rounded(.down)) / 512 - 4
    }
    for (index, origin) in origins.enumerated() {
        let unpacked = SIMD3(coordinate(index * 3), coordinate(index * 3 + 1), coordinate(index * 3 + 2))
        #expect(simd_distance(unpacked, origin) < 0.002)
    }
}

@Test func boneOriginsFollowDistantBodies() {
    func joint(_ point: SIMD3<Float>) -> simd_float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(point, 1)
        return matrix
    }

    let root = SIMD3<Float>(-251, 0.8, -219)
    #expect(BoneOrigins.anchor(of: [joint(root), joint(root + [0, 0.4, 0])]) == root)
    #expect(BoneOrigins.anchor(of: [joint([0, 1.1, 0]), joint([0.3, 1.4, 0])]) == .zero)
    #expect(BoneOrigins.anchor(of: []) == .zero)
}

@Test(.needsDisc, .needsMetal)
@MainActor func lighterLightsTheAlley() async throws {
    let disc = try TestDisc.library()
    let hero = try disc.model("HERO")
    let map = try TestDisc.map(.opening)
    let world = World(map: map)
    let stage = try Stage { _ in }
    stage.install(world)

    // Beside the wall of the second room, with the camera in front of Harry.
    let collision = TownCollision(map: map)
    var player = TownPlayer(collision: collision)
    player.place(at: [-259, -238], facing: .pi, collision: collision)
    player.carryLighter()
    let camera = CameraPose(position: player.position + [-0.8, 1.5, 2.4], yaw: 0.3, pitch: 0.1)
    var lighter = Lighter()
    lighter.ignite()
    _ = lighter.spread(raw: 2100)

    /// The mean of each channel.
    func picture(_ lighter: Lighter) async throws -> SIMD3<Float> {
        stage.render(
            camera: camera, fov: world.defaultFOV, player: player, hero: hero, darkness: 1, lighter: lighter)
        let image = await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: 0)
        let pixels = try #require(image).rgba8Pixels
        var sum = SIMD3<Float>.zero
        for p in stride(from: 0, to: pixels.count, by: 4) {
            sum += SIMD3(Float(pixels[p]), Float(pixels[p + 1]), Float(pixels[p + 2]))
        }
        return sum / Float(pixels.count / 4)
    }

    let dark = try await picture(Lighter())
    let lit = try await picture(lighter)
    // From a cold remainder of daylight to a warm light.
    #expect(dark.z > dark.x && lit.x > lit.z && lit.x > dark.x + 3)
    #expect(try await picture(Lighter()) == dark)

    try stage.setLighting(.enhanced)
    let enhanced = try await picture(lighter)
    #expect(enhanced.x > enhanced.z)
    try stage.setLighting(.original)
    #expect(try await picture(lighter) == lit)
}

// The flame of Enhanced stands upright in the world: a tall drop from the side, a round one from above.
@Test(.needsDisc, .needsMetal)
@MainActor func flameStandsUpright() async throws {
    let hero = try TestDisc.library().model("HERO")
    let map = try TestDisc.map(.opening)
    let world = World(map: map)
    let stage = try Stage { _ in }
    stage.install(world)
    try stage.setLighting(.enhanced)
    let collision = TownCollision(map: map)
    var player = TownPlayer(collision: collision)
    player.place(at: [-259, -238], facing: .pi, collision: collision)
    player.carryLighter()
    var lighter = Lighter()
    lighter.ignite()
    _ = lighter.spread(raw: 4096)
    let hand = try #require(player.lighterHand)

    /// The height of the flame in the picture over its width.
    func proportion(pitch: Float) async throws -> Float {
        let angles = CameraPose(position: .zero, yaw: 0.5, pitch: pitch), width = 480
        let camera = CameraPose(position: hand - CameraView(angles).forward * 0.7, yaw: 0.5, pitch: pitch)
        stage.render(
            camera: camera, fov: world.defaultFOV, player: player, hero: hero, sceneTime: 1, darkness: 1,
            lighter: lighter)
        let image = await stage.output.renderImage(size: CGSize(width: width, height: 360), shaderTime: 0)
        let pixels = try #require(image).rgba8Pixels
        // Nothing else comes close to its yellow.
        let bright = (0..<(pixels.count / 4)).filter { pixels[$0 * 4] > 240 && pixels[$0 * 4 + 1] > 180 }
        let columns = bright.map { $0 % width }, rows = bright.map { $0 / width }
        let left = try #require(columns.min()), right = try #require(columns.max())
        let top = try #require(rows.min()), bottom = try #require(rows.max())
        return Float(bottom - top + 1) / Float(right - left + 1)
    }

    #expect(try await proportion(pitch: 0) > 2.5)
    #expect(try await proportion(pitch: 1.5) < 1.5)
}

/// A live frame draws a white surface for a shader that is not ready, so no effect may ask for its shader only when it
/// appears.
@Test(.needsDisc, .needsMetal)
@MainActor func effectsHaveTheirShadersReady() throws {
    let world = World(map: try TestDisc.map(.opening, loadStory: false), combatAssets: try TestDisc.combatAssets())
    let stage = try Stage { _ in }
    stage.install(world)

    var effects = Set<String>(), ready = Set<String>()
    func visit(_ node: Node, isVisible: Bool) {
        let isVisible = isVisible && node.isVisible
        if let part = node.getComponent(MeshComponent.self), let material = part.material as? ShaderMaterial {
            if node.name == "Shader warm-up" {
                if isVisible { ready.insert(material.shaderID) }
            } else if material.rasterBlendMode == .alphaBlend {
                effects.insert(material.shaderID)
            } else {
                // The street itself waits in black.
                #expect(material.fallbackSurface.baseColor == .zero)
            }
        }
        for child in node.children { visit(child, isVisible: isVisible) }
    }

    visit(stage.output.scene.root, isVisible: true)
    #expect(effects.count >= 6 && effects.isSubset(of: ready), "\(effects.subtracting(ready))")
    #expect(ready.contains(TranslucentBody.id))
}

// Screen_BackgroundMotionBlur: every channel loses whole levels of 31, so the dark parts go black first.
@Test(.needsDisc, .needsMetal, arguments: [false, true])
@MainActor func heldPictureLosesLevels(_ isEnhanced: Bool) async throws {
    let hero = try TestDisc.library().model("HERO")
    let world = World(map: try TestDisc.map(.opening))
    let stage = try Stage { _ in }
    stage.install(world)
    if isEnhanced { try stage.setLighting(.enhanced) }
    let camera = CameraPose(position: [-5.5, 1.65, -155.5], yaw: .pi, pitch: 0.1)
    // Drops in front of the camera, from near to far. The layer covers them as well.
    let view = CameraView(camera)
    let drops = (0..<40).map { index -> RainDrop in
        let depth = 1.5 + Float(index) / 8
        let point = view.eye + view.forward * depth + view.right * (Float(index % 9) - 4) * depth / 10
        return .falling(from: point + [0, 0.3, 0], to: point)
    }

    func picture(_ levels: Int, drops: [RainDrop]) async throws -> [UInt8] {
        stage.render(
            camera: camera, fov: world.defaultFOV, player: nil, hero: hero, drops: drops, lostLevels: levels)
        return try #require(await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: 0))
            .rgba8Pixels
    }

    let full = try await picture(0, drops: drops)
    let dry = try await picture(0, drops: [])
    #expect(full.indices.count { full[$0] > dry[$0] } > 300)
    #expect(full.contains { $0 > 60 })
    for levels in [6, 24] {
        let held = try await picture(levels, drops: drops)
        let loss = Double(levels) * 255 / 31
        let wrong = full.indices.count { index in
            index % 4 != 3 && abs(max(0, Double(full[index]) - loss) - Double(held[index])) > 2.5
        }
        #expect(wrong < 100, "\(levels) levels, \(wrong) channels")
    }
    #expect(try await picture(0, drops: drops) == full)
}

// Screen_FadeUpdate takes the same amount from every pixel. No part of the picture gets brighter on the way.
@Test(.needsDisc, .needsMetal, arguments: [false, true])
@MainActor func fadeOnlyDarkensThePicture(_ isEnhanced: Bool) async throws {
    let hero = try TestDisc.library().model("HERO")
    let world = World(map: try TestDisc.map(.opening))
    let stage = try Stage { _ in }
    stage.install(world)
    if isEnhanced { try stage.setLighting(.enhanced) }
    let camera = CameraPose(position: [-5.5, 1.65, -155.5], yaw: .pi, pitch: 0.1)

    func picture(_ blackness: Float, levels: Int = 0) async throws -> [Double] {
        stage.render(
            camera: camera, fov: world.defaultFOV, player: nil, hero: hero, lostLevels: levels, blackness: blackness)
        let image = try #require(await stage.output.renderImage(size: CGSize(width: 320, height: 180), shaderTime: 0))
        return image.rgba8Pixels.enumerated().filter { $0.offset % 4 != 3 }.map { Double($0.element) }
    }

    // The fade comes after the levels that a held picture loses.
    for levels in [0, 6] {
        let full = try await picture(0, levels: levels)
        #expect(full.contains { $0 > 60 })
        for blackness: Float in [0.05, 0.3, 0.7, 1] {
            let faded = try await picture(blackness, levels: levels), loss = Double(blackness) * 255
            let wrong = zip(full, faded).count { abs(max(0, $0 - loss) - $1) > 2.5 }
            #expect(wrong < 100, "\(blackness) with \(levels) levels, \(wrong) channels")
        }
    }
}
