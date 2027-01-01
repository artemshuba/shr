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

/// One sprite of fire.c in front of a plain background, against the packet math of the GPU: `(texel * 8 * color) >> 7`,
/// the 16 phases of its dither, five bits, and then B + F/4 for a flame and B/2 + F/2 for a spark.
///
/// The packet puts u0 and v0 at the lower right corner of a flame, and at the upper left one of a spark.
@Test(.needsDisc, .needsMetal)
@MainActor func pitFireSpritesMatchPackets() async throws {
    let sprites = try #require(try TestDisc.map(.boilerRoom, loadStory: false).fire)
    let wall = try SpriteWall(sprites)
    // Where the middle of the picture lies on the sprite, from its upper left corner.
    let spots: [SIMD2<Float>] = [[0.41, 0.52], [0.55, 0.36], [0.63, 0.71]]
    let tints: [SIMD3<Int>] = [[180, 196, 196], [150, 84, 0]]
    var visible = 0

    for (index, origin) in [SIMD2(0, 128), SIMD2(64, 128), SIMD2(64, 192)].enumerated() {
        for spot in spots {
            // One texel is 7 mm, and the picture is 146 mm high.
            let texel = sprites.texel(origin &+ SIMD2(63 &- Int(spot.x * 64), 63 &- Int(spot.y * 64)))
            for tint in tints {
                for background: Float in [0, 0.5] {
                    let behind = try await wall.empty(background)
                    let shown = try await wall.color(.flame(index), tint: tint, spot: spot, background: background)
                    let packet = SpriteWall.packet(texel, tint: tint) { Float($0 >> 2) }
                    let expected = simd_min(behind + packet, [31, 31, 31])
                    #expect(simd_reduce_max(simd_abs(shown - expected)) < 0.4, "\(index) \(spot): \(shown) \(expected)")
                    if simd_reduce_max(packet) > 1 { visible += 1 }
                }
            }
        }
    }
    #expect(visible > 20, "\(visible)")

    for background: Float in [0, 0.5] {
        let behind = try await wall.empty(background)
        let texel = sprites.texel([3, 123])
        try #require(texel.w > 0)
        let tint = SIMD3(255, 150, 128)
        let shown = try await wall.color(.spark, tint: tint, spot: [3.5 / 8, 3.5 / 8], background: background)
        let expected = (behind + SpriteWall.packet(texel, tint: tint) { Float($0) }) / 2
        #expect(simd_reduce_max(simd_abs(shown - expected)) < 0.4, "\(shown) \(expected)")

        // The brightness screen of six levels comes after the mean.
        let lifted = try await wall.color(
            .spark, tint: tint, spot: [3.5 / 8, 3.5 / 8], background: background, lift: 16)
        #expect(simd_reduce_max(simd_abs(lifted - shown - [1, 1, 1])) < 0.3, "\(lifted) \(shown)")
    }
}

extension FireSprites {
    /// - Parameter place: On the texture page of the game.
    fileprivate func texel(_ place: SIMD2<Int>) -> SIMD4<Int> {
        let start = ((place.y - Self.firstLine) * atlas.atlasWidth + place.x) * 4
        let bytes = atlas.unpacked()[start..<start + 4].map(Int.init)
        // The atlas widens five bits to eight.
        func level(_ byte: Int) -> Int { (byte * 31 + 127) / 255 }
        return [level(bytes[0]), level(bytes[1]), level(bytes[2]), bytes[3]]
    }
}

@MainActor private struct SpriteWall {
    private static let fov: Float = 40, distance: Float = 0.2, side = 32

    private let output: RenderStage
    private let fire: PitFireMesh

    init(_ sprites: FireSprites) throws {
        output = try RenderStage { _ in }
        try PitFireMesh.register(on: try #require(output.runtime.renderer as? MetalRenderer))
        fire = PitFireMesh(parent: output.scene.root, sprites: sprites)
    }

    /// The mean over the dither pattern, in five-bit levels.
    static func packet(_ texel: SIMD4<Int>, tint: SIMD3<Int>, blend: (Int) -> Float) -> SIMD3<Float> {
        guard texel.w > 0 else { return .zero }

        // The PS1 adds -4 to 3 to each channel, every value twice in the 16 phases.
        func mean(_ channel: Int) -> Float {
            let color = min(255, (texel[channel] * 8 * tint[channel]) >> 7)
            return (-4..<4).reduce(0) { $0 + blend(min(255, max(0, color + $1)) >> 3) } / 8
        }
        return [mean(0), mean(1), mean(2)]
    }

    func empty(_ background: Float) async throws -> SIMD3<Float> {
        fire.update(
            [], view: CameraView(CameraPose(position: .zero, yaw: 0, pitch: 0)), origin: .zero, fov: 40, lift: 0)
        return try await middle(background)
    }

    func color(
        _ shape: FireParticle.Shape, tint: SIMD3<Int>, spot: SIMD2<Float>, background: Float, lift: Float = 0
    ) async throws -> SIMD3<Float> {
        let size: Float = shape == .spark ? 4.0 / 256 : 120.0 / 256
        // The middle pixel lies half a pixel to the lower right of the axis. In the world the sprite is as much lower as
        // the console stretches everything.
        let half = Self.distance * tan(Self.fov * .pi / 360) / Float(Self.side)
        let center = SIMD3(
            half + (0.5 - spot.x) * size, -half - (0.5 - spot.y) * size / PALCamera.stretch, -Self.distance)
        let camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
        fire.update(
            [FireParticle(shape: shape, position: center, tint: tint)], view: CameraView(camera), origin: .zero,
            fov: Self.fov, lift: lift)
        return try await middle(background)
    }

    private func middle(_ background: Float) async throws -> SIMD3<Float> {
        output.scene.environment.background = .color(Vector3(background, background, background))
        output.present(camera: CameraPose(position: .zero, yaw: 0, pitch: 0), origin: .zero, fov: Self.fov)
        let size = CGSize(width: Self.side, height: Self.side)
        let shot = try #require(await output.renderImage(size: size, shaderTime: 0))
        let start = (Self.side * Self.side / 2 + Self.side / 2) * 4
        let bytes = shot.rgba8Pixels[start..<start + 3].map { Float($0) * 31 / 255 }
        return [bytes[0], bytes[1], bytes[2]]
    }
}
