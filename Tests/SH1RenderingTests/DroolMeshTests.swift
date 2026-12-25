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

/// A drop, a splat and a thread of drool.c in front of a plain background, against the packet math of the GPU:
/// `(texel * 8 * color) >> 7`, the 16 phases of its dither, five bits and then B + F/4.
///
/// The texture coordinates of the packets lie in the corners of the sprites.
@Test(.needsDisc, .needsMetal)
@MainActor func droolMatchesPackets() async throws {
    let wall = try DroolWall()
    let spots: [SIMD2<Float>] = [[0.41, 0.52], [0.55, 0.36], [0.63, 0.71], [0.3, 0.6]]
    var random = CombatRandom()
    let spawn = SplitHeadDrool.Drop(point: [5043, -800, -4850], speed: 0, heading: 0)
    let step = CombatStep(demoInterval: 2)
    var visible = [0, 0, 0]

    // In the air it is the first stain, upright on the screen.
    var effects = CombatEffects()
    effects.drip(spawn, random: &random)
    wall.advance(&effects, step: step, random: &random)
    let drop = try #require(effects.drool.first)
    #expect(!drop.isFlat)
    for spot in spots {
        let texel = wall.texel(SIMD2<Int>(spot * 31 + 0.5))
        visible[0] += try await wall.check(
            effects, middle: drop.point, extent: drop.extent(pitch: 0), spot: spot, texel)
    }

    // On the floor it lies along the axes of the map, whatever way the camera looks.
    while effects.drool.first?.isFlat != true { wall.advance(&effects, step: step, random: &random) }
    for _ in 0..<8 { wall.advance(&effects, step: step, random: &random) }
    let splat = try #require(effects.drool.first)
    let corners = (0..<4).map { SIMD2<Float>(splat.tile.texel($0)) }
    for spot in spots {
        let across = corners[1] - corners[0], down = corners[2] - corners[0]
        let texel = wall.texel(SIMD2<Int>(corners[0] + across * spot.x + down * spot.y + 0.5))
        visible[1] += try await wall.check(
            effects, middle: splat.point + [0, 0.003, 0], extent: splat.extent(pitch: -1024), spot: spot, texel,
            isBelow: true)
    }

    // A level thread is as wide as its picture is long.
    for picture in 0..<3 {
        let from = SIMD3(80691, -6000, -69632)
        let strand = DroolStrand(from: from, to: from &+ [1024, 0, 0], picture: picture, glow: 96)
        var threads = CombatEffects()
        threads.strands = [strand]
        let middle = (strand.ends[0] + strand.ends[1]) / 2
        for spot in spots {
            let place = SIMD2<Int>(spot * [127, 11] + 0.5) &+ [0, DroolSprites.strands + picture * 12]
            visible[2] += try await wall.check(
                threads, middle: middle, extent: [0.125, strand.halfWidth], spot: spot, wall.texel(place))
        }
    }
    #expect(visible.allSatisfy { $0 > 0 }, "\(visible)")
}

@MainActor private struct DroolWall {
    private static let fov: Float = 40, distance: Float = 0.2, side = 32

    private let output: RenderStage
    private let mesh: DroolMesh
    private let sprites: DroolSprites
    private let light: LampLevel

    init() throws {
        output = try RenderStage { _ in }
        try PitFireMesh.register(on: try #require(output.runtime.renderer as? MetalRenderer))
        sprites = try TestDisc.combatAssets().drool
        mesh = DroolMesh(parent: output.scene.root, sprites: sprites)
        let lamp = try #require(try TestDisc.map(.boilerRoom, loadStory: false).lamp)
        light = LampLevel(lamp, environment: lamp.environment)
    }

    /// Five bits a channel, and whether it shows at all.
    func texel(_ place: SIMD2<Int>) -> SIMD4<Int> {
        let start = (place.y * DroolSprites.width + place.x) * 4
        let bytes = sprites.rgba[start..<start + 4].map(Int.init)
        func level(_ byte: Int) -> Int { (byte * 31 + 127) / 255 }
        return [level(bytes[0]), level(bytes[1]), level(bytes[2]), bytes[3]]
    }

    func advance(_ effects: inout CombatEffects, step: CombatStep, random: inout CombatRandom) {
        effects.advance(
            step, camera: CameraPose(position: .zero, yaw: 0, pitch: 0), player: [19.7, 0, 19],
            surface: { _ in BloodSurface(height: 0, material: 1) }, random: &random, center: { _ in .zero })
    }

    /// Compares one pixel with the packet.
    /// - Parameter spot: The part of the way from the first corner of the sprite to the last.
    /// - Returns: One if the sprite shows there.
    func check(
        _ effects: CombatEffects, middle: SIMD3<Float>, extent: SIMD2<Float>, spot: SIMD2<Float>, _ texel: SIMD4<Int>,
        isBelow: Bool = false
    ) async throws -> Int {
        // The middle pixel lies half a pixel to the lower right of the axis.
        let half = Self.distance * tan(Self.fov * .pi / 360) / Float(Self.side)
        let offset = (spot * 2 - 1) * extent - half
        let eye = middle + (isBelow ? [offset.x, Self.distance, offset.y] : [offset.x, -offset.y, Self.distance])
        let camera = CameraPose(position: .zero, yaw: 0, pitch: isBelow ? .pi / 2 : 0)
        let behind = try await color(nil, camera: camera, origin: eye)
        let shown = try await color(effects, camera: camera, origin: eye)

        let brightness =
            effects.drool.first.map { $0.brightness(light: light.level(at: $0.position)) }
            ?? effects.strands[0].brightness(
                light: light.level(at: (effects.strands[0].from &+ effects.strands[0].to) &>> 1))
        let packet = Self.packet(texel, brightness: brightness)
        let expected = simd_min(behind + packet, [31, 31, 31])
        #expect(simd_reduce_max(simd_abs(shown - expected)) < 0.4, "\(spot): \(shown) \(expected)")
        return simd_reduce_max(packet) > 0.5 ? 1 : 0
    }

    /// The mean over the dither pattern, in five-bit levels.
    private static func packet(_ texel: SIMD4<Int>, brightness: Int) -> SIMD3<Float> {
        guard texel.w > 0 else { return .zero }

        // The PS1 adds -4 to 3 to each channel, every value twice in the 16 phases.
        func mean(_ channel: Int) -> Float {
            let color = min(255, (texel[channel] * 8 * brightness) >> 7)
            return (-4..<4).reduce(0) { $0 + Float(min(255, max(0, color + $1)) >> 5) } / 8
        }
        return [mean(0), mean(1), mean(2)]
    }

    private func color(_ effects: CombatEffects?, camera: CameraPose, origin: SIMD3<Float>) async throws
        -> SIMD3<Float>
    {
        mesh.update(
            effects, light: light, shot: DroolMesh.Shot(view: CameraView(camera), origin: origin, fov: Self.fov))
        output.scene.environment.background = .color(Vector3(0.2, 0.2, 0.2))
        output.present(camera: camera, origin: .zero, fov: Self.fov)
        let size = CGSize(width: Self.side, height: Self.side)
        let shot = try #require(await output.renderImage(size: size, shaderTime: 0))
        let start = (Self.side * Self.side / 2 + Self.side / 2) * 4
        let bytes = shot.rgba8Pixels[start..<start + 3].map { Float($0) * 31 / 255 }
        return [bytes[0], bytes[1], bytes[2]]
    }
}
