import AtomicBase
import Foundation
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
@testable import Mods
@testable import SH1Game
@testable import SH1Rendering

/// What the mods add grows dark with the alley, also when it is turned on in the dark, and comes back unchanged.
@Test(.needsDisc, .needsMetal, arguments: [OvercastSky() as any StreetMod, StreetLitter()])
@MainActor func modsFollowTheDarkness(_ mod: any StreetMod) async throws {
    let disc = try TestDisc.library()
    let hero = try disc.model("HERO")
    let world = World(map: try TestDisc.map(.opening))
    let stage = try Stage(mods: [mod]) { _ in }
    stage.install(world)
    try stage.setLighting(.enhanced)
    let camera = CameraPose(position: [-263, 2.2, -237], yaw: 0, pitch: -0.3)

    func picture(_ darkness: Float) async throws -> [UInt8] {
        stage.render(camera: camera, fov: world.defaultFOV, player: nil, hero: hero, darkness: darkness)
        let image = await stage.output.renderImage(size: CGSize(width: 320, height: 180))
        return try #require(image).rgba8Pixels
    }
    func mean(_ pixels: [UInt8]) -> Double {
        Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count) - 255.0 / 4
    }

    let plain = try await picture(1)
    try stage.setMod(mod.title, enabled: true)
    let night = try await picture(1)
    let bright = try await picture(0)
    #expect(mean(night) < mean(bright) * 0.6)
    #expect(try await picture(1) == night)

    try stage.setMod(mod.title, enabled: false)
    #expect(try await picture(1) == plain)
    try stage.setMod(mod.title, enabled: true)
    #expect(try await picture(0) == bright)
}

/// The looks of the asphalt and the darkness share the vectors of one material.
@Test @MainActor func darknessKeepsTheDetailVectors() {
    let image = TextureAsset(width: 1, height: 1, bytes: [0, 0, 0, 255])
    let original = TextureMaterial(diffuse: .generated(image), lightingEnabled: false)
    let material = OpeningFog.material(original, image: image, enabled: true)
    let region = SIMD4<Float>(1, 2, 3, 4)
    material.parameters.vector4 = region
    material.parameters.vector14 = region

    OpeningLight(darkness: 1, lighter: 1).apply(to: material, enhanced: true)
    #expect(material.parameters.vector4 == region && material.parameters.vector14 == region)
}
