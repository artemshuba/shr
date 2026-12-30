import AtomicBase
import CoreGraphics
import Metal
import SH1TestSupport
import SHRendering
import Testing
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

/// Every map with its story draws its first pictures. With `MTL_DEBUG_LAYER=1` Metal checks each draw, as it does in
/// Xcode, and stops at one that lacks what its shader reads.
@MainActor
struct MapPictureTests {
    private static let size = CGSize(width: 160, height: 120)
    /// The first one asks for the shaders, the next ones draw with them.
    private static let pictures = 3

    @Test(.needsDisc, .needsMetal, arguments: Location.all) func mapDraws(_ location: Location) async throws {
        let assets = try TestDisc.combatAssets()
        var world = World(map: try TestDisc.map(location), combatAssets: assets, isPractice: false)
        let stage = try Stage { _ in }
        stage.install(world)

        for lighting in [LightingMode.original, .enhanced] {
            try stage.setLighting(lighting)
            for _ in 0..<Self.pictures {
                world.advance(seconds: 1.0 / 50, controls: [], running: false)
                stage.render(
                    camera: world.camera, fov: world.fieldOfView(gameplay: world.defaultFOV),
                    player: world.visiblePlayer, hero: assets.hero, combat: world.combat, objects: world.objects)
                #expect(await stage.output.renderImage(size: Self.size, shaderTime: 0) != nil)
            }
        }
    }

    /// The two layers that keep a picture read a texture. Without one Metal stops as soon as the first map draws.
    @Test(.needsDisc, .needsMetal) func warmUpBringsWhatTheShadersRead() throws {
        let stage = try Stage { _ in }
        stage.install(World(map: try TestDisc.map(.town)))
        var nodes = [stage.output.scene.root], textures = [String: Int]()
        while let node = nodes.popLast() {
            nodes += node.children
            guard node.name == ShaderWarmup.nodeName,
                let material = node.getComponent(MeshComponent.self)?.material as? ShaderMaterial
            else { continue }

            textures[material.shaderID] = material.textures.count
        }

        #expect(textures["shr.softfocus"] == 1 && textures["shr.afterimage"] == 1, "\(textures)")
    }

    /// The engine draws a plain surface while a shader is not ready, with the texture of the layer before still bound.
    /// That surface expects one without layers. A still waits for its shaders and never meets this.
    @Test(.needsMetal) func pictureMemoryHasNoLayers() throws {
        let renderer = try #require(try Stage { _ in }.output.runtime.renderer as? MetalRenderer), size = SIMD2(64, 48)
        let memory = try #require(PictureMemory("Test", size: size, pictures: 2, on: renderer))
        let texture = memory.texture, tiles = (texture.width / size.x) * (texture.height / size.y)
        #expect(texture.textureType == .type2D && tiles == 2 * max(1, renderer.rasterSampleCount))
        #expect(memory.fits(size) && !memory.fits([64, 47]))
    }
}
