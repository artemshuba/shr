import AtomicBase
import Foundation
import SH1Assets
import SH1TestSupport
import Testing
@testable import SH1Rendering
@testable import SHR

/// The flashlight leaves some light on the far side of everything in its beam. Apart from that, a dark room looks as the
/// engine's own material draws it.
@Test(.needsDisc, .needsMetal)
@MainActor func flashlightReachesFacesTurnedAway() async throws {
    let session = Session(defaults: MemoryDefaults(), isMuted: true, saveFile: .temporary)
    session.choose(.enhanced)
    session.open(try #require(TestDisc.url), initial: .motel)
    try await session.finishLoading()
    let game = try #require(session.game)
    for _ in 0..<150 { game.tick(seconds: 1 / 60) }
    game.render()

    let stage = game.stage
    func nodes(under node: Node) -> [Node] { [node] + node.children.flatMap(nodes) }
    let materials = nodes(under: stage.output.scene.root).filter { $0.name != "Shader warm-up" }
        .compactMap { $0.getComponent(MeshComponent.self)?.material as? ShaderMaterial }
        .filter { $0.shaderID == LampRoom.id }
    #expect(!materials.isEmpty && materials.allSatisfy { $0.baked == nil })

    func picture() async throws -> [Int] {
        let image = try #require(await stage.output.renderImage(size: CGSize(width: 640, height: 400)))
        return image.rgba8Pixels.map(Int.init)
    }
    let lit = try await picture()
    // The looks of a mod get the same light. All of them are off here and leave the color of the disc.
    for material in materials { material.shaderID = LitSurface.lampID }
    let painted = zip(try await picture(), lit).map { abs($0 - $1) }
    #expect(painted.allSatisfy { $0 <= 2 })
    for material in materials { material.shaderID = LampRoom.id }

    for material in materials { material.baked = material.nonRasterFallback.map { Stage.litTexture($0) } }
    let plain = try await picture()
    let gains = zip(lit, plain).map { $0 - $1 }
    // The ashtray, the front of the table and the edges of the papers.
    #expect(gains.count { $0 > 15 } > 2_000)
    #expect(gains.count { $0 < -24 } < gains.count / 1_000)

    for material in materials {
        material.baked = nil
        material.parameters.vector15 = .zero
    }
    let distances = zip(try await picture(), plain).map { abs($0 - $1) }
    #expect(distances.count { $0 > 24 } < distances.count / 1_000)
    #expect(Double(distances.reduce(0, +)) / Double(distances.count) < 1)

    try stage.setLighting(.original)
    #expect(materials.allSatisfy { $0.shaderID != LampRoom.id && $0.baked == nil })
}
