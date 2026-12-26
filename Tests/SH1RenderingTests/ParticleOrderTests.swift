import AtomicBase
import CoreGraphics
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

/// Blood before a body that covers nothing, such as the women of the last room, darkens it, and blood behind it does
/// not. The engine draws every such mesh as a whole.
@Test(.needsDisc, .needsMetal)
@MainActor func bloodLiesBeforeASeeThroughBody() async throws {
    let fov: Float = 50, side = 120, near: Float = 1.5, middle: Float = 3, far: Float = 8
    let output = try RenderStage { _ in }
    output.scene.environment.background = .color(Vector3(0, 0, 0))
    let renderer = try #require(output.runtime.renderer as? MetalRenderer), root = output.scene.root
    #expect(try CombatPalette.register(on: renderer))
    let resources = try TestDisc.combatAssets()
    let particles = CombatParticles(parent: root, atlas: resources.effects, programmable: true)
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0), view = CameraView(camera)

    // A wall of light over the whole picture.
    let center = view.forward * middle, bare = BloodSurface(height: 0, material: 0)
    let corners = [SIMD2<Float>(-9, -9), [9, -9], [9, 9], [9, 9], [-9, 9], [-9, -9]]
    let body = MeshComponent(
        mesh: Mesh(
            vertices: corners.map { corner in
                let point = center + view.right * corner.x + view.up * corner.y
                return Vertex(
                    position: Vector3(point.x, point.y, point.z), color: Vector3(0.6, 0.6, 0.6), uv: Vector2(0, 0))
            }))
    let white = TextureAsset(width: 1, height: 1, bytes: [255, 255, 255, 255])
    let material = TextureMaterial(
        diffuse: .generated(white), lightingEnabled: false, blendMode: .additive, cullMode: .none)
    material.usesVertexColor = true
    body.material = material
    let node = Node(name: "Body")
    node.addComponent(body)
    root.addChild(node)

    /// How many pixels are darker than the light.
    func dimmed(by distances: [Float]) async throws -> Int {
        var effects = CombatEffects(), random = CombatRandom()
        for distance in distances {
            let place = view.forward * distance
            effects.hit(
                at: place, size: 3, owner: 0, anchor: place, camera: camera, surface: { _ in bare }, random: &random)
        }
        effects.advance(
            CombatStep(vCount: 625), camera: camera, surface: { _ in bare }, random: &random, center: { _ in .zero })
        particles.update(effects, view: view, origin: .zero, fog: false, bodies: [center])
        output.present(camera: camera, origin: .zero, fov: fov)
        let picture = try #require(
            await output.renderImage(size: CGSize(width: side, height: side), shaderTime: 0)
        ).rgba8Pixels
        let light = Int(picture[0])
        #expect(light > 100)
        return stride(from: 0, to: picture.count, by: 4).count { Int(picture[$0]) < light - 8 }
    }

    let before = try await dimmed(by: [near]), behind = try await dimmed(by: [far])
    let both = try await dimmed(by: [near, far])
    #expect(before > 50 && behind == 0 && both > 50, "\(before) \(behind) \(both)")
}
