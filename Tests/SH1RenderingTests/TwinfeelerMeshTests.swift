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

/// A drop of acid, a hole and a scratch in front of a plain background, against the packet math of the GPU: B - F for
/// the palette that takes light and then B + F for the one that adds it. F is `(texel * 8 * color) >> 7`, dithered and
/// cut to five bits.
@Test(.needsDisc, .needsMetal)
@MainActor func twinfeelerMarksMatchPackets() async throws {
    let wall = try MarksWall()
    let spots: [SIMD2<Float>] = [[0.41, 0.52], [0.55, 0.36], [0.63, 0.71], [0.3, 0.6], [0.47, 0.44]]
    var visible = [0, 0, 0]

    // acid.c halves the light once more for the pass that adds: a quarter of what the first one takes.
    for index in 0..<4 {
        let drop = AcidStream.Drop(position: [491_520, -6000, 579_584], radius: 0.2, brightness: 96, picture: index)
        var effects = CombatEffects()
        effects.acid = [drop]
        for spot in spots {
            let texel = SIMD2<Int>(spot * 63 + 0.5)
            visible[0] += try await wall.check(
                effects, eye: drop.point + wall.eye(at: (spot * 2 - 1) * drop.radius), pitch: 0, .drop(index), texel,
                levels: (96, 24))
        }
    }

    // Marks lie on the floor, with the light of 128 that leaves a texture as it is.
    var hole = GroundMark(.hole), scratch = GroundMark(.scratch)
    hole.start(at: [491_520, 0, 579_584])
    scratch.start(at: [491_520, 0, 579_584])
    // A hole needs two seconds for its whole size.
    for _ in 0..<52 { hole.advance(164) }
    scratch.advance(164)
    #expect(hole.size == 4096 && hole.isVisible && scratch.isVisible)
    for spot in spots {
        var effects = CombatEffects(), ground = TwinfeelerGround()
        ground.holes[0] = hole
        effects.ground = ground
        // Each quarter of a hole goes from its first texel to the first one of the next quarter.
        let cell = (spot * 2).rounded(.down), first = cell * 32, last = simd_min(first + 32, [63, 63])
        let texel = SIMD2<Int>(first + (last - first) * (spot * 2 - cell) + 0.5)
        visible[1] += try await wall.check(
            effects, eye: hole.point + wall.eye(over: spot * 2 - 1), pitch: .pi / 2, .hole, texel, levels: (128, 128))

        ground = TwinfeelerGround()
        ground.scratches[0] = scratch
        effects.ground = ground
        visible[2] += try await wall.check(
            effects, eye: scratch.point + wall.eye(over: (spot * 2 - 1) / 2), pitch: .pi / 2, .scratch,
            SIMD2<Int>(spot * [31, 32] + 0.5), levels: (128, 128))
    }
    #expect(visible.allSatisfy { $0 > 0 }, "\(visible)")
}

/// func_800D1478 divides the size of a cell, 8 by 12, by a quarter of the depth, so that a puff is well over a metre wide.
@Test(.needsDisc, .needsMetal)
@MainActor func dustIsAsWideAsInTheOriginal() async throws {
    let wall = try MarksWall(), assets = try TestDisc.combatAssets().twinfeeler
    var ground = TwinfeelerGround(), random = CombatRandom()
    // All legs come out of the floor in the same place.
    for _ in 0..<12 {
        ground.advance(
            164, joint: { _ in [491_520, -4096, 579_584] }, yaw: 0, isUnderground: true, assets: assets, random: &random
        )
    }
    let point = try #require(ground.columns.first { $0.isVisible }).point
    var effects = CombatEffects()
    effects.ground = ground

    var width: ClosedRange<Float>?
    for step in -20...20 {
        let aside = Float(step) * 0.05
        for height: Float in [0.1, 0.2, 0.3, 0.4] {
            let eye = point + [aside, height, 1]
            guard try await wall.changes(effects, eye: eye) else { continue }

            width = min(width?.lowerBound ?? aside, aside)...max(width?.upperBound ?? aside, aside)
        }
    }
    let shown = try #require(width)
    #expect((1...1.6).contains(shown.upperBound - shown.lowerBound), "\(shown)")
}

@MainActor private struct MarksWall {
    private static let fov: Float = 20, distance: Float = 0.4, side = 32
    /// Half a pixel at that distance. The middle pixel lies that much to the lower right of the axis.
    private static let half = distance * tan(fov * .pi / 360) / Float(side)

    private let output: RenderStage
    private let mesh: TwinfeelerMesh
    private let sprites: TwinfeelerSprites
    /// The same light everywhere, 4096 / 32 of it.
    private let lamp = MapLamp(
        position: [120, 1, -141.5], direction: [0, 0, -1],
        environment: LightEnvironment(
            isDark: false, spot: 0, world: 4096, tint: [4096, 4096, 4096], levelLimit: 255, hasFog: false,
            fogDistance: 163840, flare: 0))

    init() throws {
        output = try RenderStage { _ in }
        try TwinfeelerMesh.register(on: try #require(output.runtime.renderer as? MetalRenderer))
        let assets = try TestDisc.combatAssets().twinfeeler
        sprites = assets.sprites
        mesh = TwinfeelerMesh(parent: output.scene.root, assets: assets)
    }

    /// Where the camera has to be for a point beside the middle of an upright picture. In the world the picture is as
    /// much lower as the console stretches everything.
    func eye(at offset: SIMD2<Float>) -> SIMD3<Float> {
        [offset.x - Self.half, offset.y / PALCamera.stretch + Self.half, Self.distance]
    }

    /// The same for a mark on the floor. Its lines go to the north.
    func eye(over offset: SIMD2<Float>) -> SIMD3<Float> {
        [offset.x - Self.half, Self.distance, -offset.y - Self.half]
    }

    /// Compares one pixel with the two packets.
    /// - Parameter levels: The color of the packet that takes light and of the one that adds it.
    /// - Returns: One if the picture shows there.
    func check(
        _ effects: CombatEffects, eye: SIMD3<Float>, pitch: Float, _ picture: TwinfeelerSprites.Picture,
        _ place: SIMD2<Int>, levels: (taking: Int, adding: Int)
    ) async throws -> Int {
        let camera = CameraPose(position: .zero, yaw: 0, pitch: pitch)
        let behind = try await color(nil, camera: camera, origin: eye)
        let shown = try await color(effects, camera: camera, origin: eye)
        let taking = texel(picture.taking &+ place), adding = texel(try #require(picture.adding) &+ place)

        // Both packets meet the same phase of the dither. It adds -4 to 3, every value twice in 16 pixels.
        var expected = SIMD3<Float>.zero
        for phase in -4..<4 {
            for channel in 0..<3 {
                func part(_ texel: SIMD4<Int>, _ level: Int) -> Float {
                    guard texel.w > 0 else { return 0 }

                    return Float(min(255, max(0, min(255, (texel[channel] * 8 * level) >> 7) + phase)) >> 3)
                }
                let taken = max(behind[channel] - part(taking, levels.taking), 0)
                expected[channel] += min(taken + part(adding, levels.adding), 31) / 8
            }
        }
        #expect(simd_reduce_max(simd_abs(shown - expected)) < 0.6, "\(picture) \(place): \(shown) \(expected)")
        return simd_reduce_max(simd_abs(expected - behind)) > 0.5 ? 1 : 0
    }

    /// Whether the effects show in the middle of the picture.
    func changes(_ effects: CombatEffects, eye: SIMD3<Float>) async throws -> Bool {
        let camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
        let behind = try await color(nil, camera: camera, origin: eye)
        let shown = try await color(effects, camera: camera, origin: eye)
        return simd_reduce_max(simd_abs(shown - behind)) > 0.5
    }

    /// Five bits a channel, and whether it shows at all.
    private func texel(_ place: SIMD2<Int>) -> SIMD4<Int> {
        let start = (place.y * TwinfeelerSprites.side + place.x) * 4
        let bytes = sprites.rgba[start..<start + 4].map(Int.init)
        func level(_ byte: Int) -> Int { (byte * 31 + 127) / 255 }
        return [level(bytes[0]), level(bytes[1]), level(bytes[2]), bytes[3]]
    }

    private func color(_ effects: CombatEffects?, camera: CameraPose, origin: SIMD3<Float>) async throws
        -> SIMD3<Float>
    {
        mesh.update(
            effects,
            shot: TwinfeelerMesh.Shot(
                view: CameraView(camera), origin: origin, fov: Self.fov, lamp: lamp, brightness: 0))
        output.scene.environment.background = .color(Vector3(0.3, 0.3, 0.3))
        output.present(camera: camera, origin: .zero, fov: Self.fov)
        let size = CGSize(width: Self.side, height: Self.side)
        let shot = try #require(await output.renderImage(size: size, shaderTime: 0))
        let start = (Self.side * Self.side / 2 + Self.side / 2) * 4
        let bytes = shot.rgba8Pixels[start..<start + 3].map { Float($0) * 31 / 255 }
        return [bytes[0], bytes[1], bytes[2]]
    }
}
