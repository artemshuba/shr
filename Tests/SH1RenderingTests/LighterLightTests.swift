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
