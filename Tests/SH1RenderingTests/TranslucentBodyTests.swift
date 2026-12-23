import AtomicBase
import CoreGraphics
import SH1TestSupport
import SHCore
import SHRendering
import simd
import Testing
@testable import SH1Assets
@testable import SH1Rendering

/// Squares of one RGB555 texel (16, 10, 4) that fill the view 4 m from the camera.
///
/// The expected darkness comes from the packet math of EUR func_8005A42C and func_8005AC50 at ae9ba34:
/// preset 1's tint (121, 128, 138), field_20 of 1.1 and fogRamp[32] = 105 at 4 m give the packet's color, the
/// GPU multiplies `(texel * 8 * color) >> 7`, and the 16 phases of its dither are averaged after the cut to
/// five bits. A fade takes the same share off the tint, as WorldGfx_CharaDraw does. Mode 2 subtracts.
@Test(.needsMetal)
@MainActor func translucentBodySubtractsItsTexture() async throws {
    let wall = try TexelWall()
    let background = try await wall.color(layers: 0)
    #expect(background.min() > 25)

    // Two steps of the 8-bit picture. The rest of this is in five-bit display units.
    let rounding: Float = 0.25
    // Nothing covers the background, so every face takes its share.
    let near = SIMD3<Float>(16.125, 10.375, 4.125)
    let rows: [(layers: Int, fog: Bool, fade: Float, dark: SIMD3<Float>)] = [
        (1, false, 0, near), (2, false, 0, 2 * near), (1, false, 0.5, [7.625, 4.875, 1.75]),
        (1, false, 1, .zero), (1, true, 0, [9.25, 5.875, 2.25]),
    ]
    for row in rows {
        let shown = try await wall.color(layers: row.layers, fog: row.fog, fade: row.fade)
        let expected = simd_max(background - row.dark, .zero)
        #expect(simd_reduce_max(simd_abs(shown - expected)) < rounding, "\(row): \(shown) instead of \(expected)")
    }

    // A face that looks away is not drawn.
    let away = try await wall.color(layers: 1, reversed: true)
    #expect(simd_reduce_max(simd_abs(away - background)) < rounding)
}

/// The same packet drawn opaque, 4 m away. Gfx_FogOverlayQuadDraw sets the mask test before it adds the fog
/// color, so a texture with STP bits only darkens and keeps the values the packet math gives above.
@Test(.needsMetal)
@MainActor func maskedBodyTakesNoFogColor() async throws {
    let wall = try TexelWall()
    let rounding: Float = 0.25
    let near = SIMD3<Float>(16.125, 10.375, 4.125), far = SIMD3<Float>(9.25, 5.875, 2.25)
    for masked in [false, true] {
        let clear = try await wall.opaque(fog: false, masked: masked)
        #expect(simd_reduce_max(simd_abs(clear - near)) < rounding, "\(clear)")
    }

    let dark = try await wall.opaque(fog: true, masked: true)
    #expect(simd_reduce_max(simd_abs(dark - far)) < rounding, "\(dark)")
    let pale = try await wall.opaque(fog: true, masked: false)
    // 105/255 of (108, 100, 116), over eight for five bits.
    #expect(simd_reduce_max(simd_abs(pale - far - [5.56, 5.15, 5.97])) < 0.6, "\(pale)")
}

/// Every triangle of CLD2 has to turn counterclockwise towards the side its normals point to.
/// Otherwise the culling would show the inside of the body.
@Test(.needsDisc)
func stalkerFacesLookOutward() throws {
    let model = try TestDisc.library().model("CLD2")
    let corners = model.skin.parts.flatMap(\.corners)
    var outward = 0, faces = 0
    for first in stride(from: 0, to: corners.count, by: 3) {
        let face = Array(corners[first..<(first + 3)])
        // Faces across a joint need a pose.
        guard Set(face.map(\.joint)).count == 1 else { continue }

        let side = simd_cross(face[1].point - face[0].point, face[2].point - face[0].point)
        faces += 1
        if simd_dot(side, face.reduce(.zero) { $0 + $1.normal }) > 0 { outward += 1 }
    }
    #expect(faces > 100)
    #expect(Float(outward) > 0.95 * Float(faces), "\(outward) of \(faces)")
}

@MainActor private struct TexelWall {
    private static let distance: Float = 4
    private static let square: [SIMD3<Float>] = [
        [-9, -9, 0], [9, -9, 0], [9, 9, 0], [9, 9, 0], [-9, 9, 0], [-9, -9, 0],
    ]

    private let output: RenderStage
    private let mesh: CharacterMesh
    private let image: TextureAsset

    init() throws {
        output = try RenderStage { _ in }
        output.scene.environment.background = .color(Vector3(0.9, 0.9, 0.9))
        let renderer = try #require(output.runtime.renderer as? MetalRenderer)
        try TranslucentBody.register(on: renderer)
        try OpeningFog.register(on: renderer, shaders: SurfaceShaders())
        mesh = CharacterMesh(parent: output.scene.root)
        output.present(camera: CameraPose(position: [0, 0, Self.distance], yaw: 0, pitch: 0), origin: .zero, fov: 40)

        // The atlas widens five bits to eight like this.
        let texel = [16, 10, 4].map { UInt8($0 * 255 / 31) } + [255]
        image = TextureAsset(width: 4, height: 4, bytes: Array(repeating: texel, count: 16).flatMap { $0 })
    }

    /// The middle pixel in five-bit display units, with the subtracting faces in front of the background.
    func color(layers: Int, fog: Bool = false, fade: Float = 0, reversed: Bool = false) async throws -> SIMD3<Float> {
        mesh.clear()
        if layers > 0 {
            var square = Self.square
            if reversed { square.reverse() }
            let corners = (0..<layers).flatMap { _ in
                square.map { CharacterSkin.Corner(joint: 0, point: $0, uv: [0.5, 0.5]) }
            }
            let material = TranslucentBody.material(image: image, fog: fog, opacityThreshold: 0.4)
            mesh.install(CharacterSkin(jointCount: 1, parts: [.init(corners: corners)]), material: material)
            mesh.pose([matrix_identity_float4x4])
            TranslucentBody.setFade(fade, on: mesh.material)
        }

        return try await middle()
    }

    /// The same for one face under the street's fog.
    func opaque(fog: Bool, masked: Bool) async throws -> SIMD3<Float> {
        mesh.clear()
        let original = TextureMaterial(diffuse: .generated(image), lightingEnabled: false, opacityThreshold: 0.4)
        let material = OpeningFog.material(original, image: image, enabled: fog, actor: true, masked: masked)
        let corners = Self.square.map { CharacterSkin.Corner(joint: 0, point: $0, uv: [0.5, 0.5]) }
        mesh.install(CharacterSkin(jointCount: 1, parts: [.init(corners: corners)]), material: material)
        mesh.pose([matrix_identity_float4x4])
        return try await middle()
    }

    private func middle() async throws -> SIMD3<Float> {
        let side = 32
        let shot = try #require(await output.renderImage(size: CGSize(width: side, height: side), shaderTime: 0))
        let middle = (side * side / 2 + side / 2) * 4
        let bytes = shot.rgba8Pixels[middle..<(middle + 3)].map { Float($0) * 31 / 255 }
        return [bytes[0], bytes[1], bytes[2]]
    }
}
