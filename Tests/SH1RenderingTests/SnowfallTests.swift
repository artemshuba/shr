import AtomicBase
import Foundation
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

private struct FlakeColor {
    let color: SIMD3<Float>
    let brightness: Float
    let expected: SIMD3<Float>
}

/// Particle_SnowDraw at ae9ba34, particle.c 2592–2598, multiplies its sprite by the color of the snow. A near
/// flake has the 5-bit color 27 on the disc, so it adds 27 / 31 × 255 × color × brightness / 128 to a black picture: 83
/// for the 48 of preset 1, and 28, 28 and 42 for the 16, 16 and 24 of preset 6.
@Test(
    .needsMetal,
    arguments: [
        FlakeColor(color: [48, 48, 48], brightness: 1, expected: [83, 83, 83]),
        FlakeColor(color: [48, 48, 48], brightness: 0.5, expected: [42, 42, 42]),
        FlakeColor(color: [16, 16, 24], brightness: 1, expected: [28, 28, 42]),
    ], [false, true])
@MainActor private func snowKeepsTheColorOfThePackets(_ flakeColor: FlakeColor, isRound: Bool) async throws {
    let brightest = try await brightestPixel(of: flakeColor, isRound: isRound, over: .zero)
    #expect(simd_reduce_max(simd_abs(brightest - flakeColor.expected)) < 6, "\(brightest)")
}

/// The packet adds to the colors of the display, so it lightens bright fog as much as a black picture. The fog of preset
/// 17 is RGB (108, 100, 100), or 13, 12 and 12 in five bits, and the flake adds 10 to each.
@Test(.needsMetal) @MainActor func snowShowsInFrontOfFog() async throws {
    let flake = FlakeColor(color: [48, 48, 48], brightness: 1, expected: SIMD3(23, 22, 22) * 255 / 31)
    let fog = SIMD3<Float>(108, 100, 100) / 255
    let brightest = try await brightestPixel(of: flake, isRound: false, over: fog)
    #expect(simd_reduce_max(simd_abs(brightest - flake.expected)) < 4, "\(brightest)")
}

@MainActor private func brightestPixel(
    of flakeColor: FlakeColor, isRound: Bool, over background: SIMD3<Float>
) async throws -> SIMD3<Float> {
    let output = try RenderStage { _ in }
    output.scene.environment.background = .color(Vector3(background.x, background.y, background.z))
    let renderer = try #require(output.runtime.renderer as? MetalRenderer)
    let snow = Snowfall(parent: output.scene.root, programmable: try CombatPalette.register(on: renderer))
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    let view = CameraView(camera)
    let flake = SnowFlake(point: view.forward * 1.5, brightness: flakeColor.brightness)
    snow.update([flake], view: view, origin: .zero, fov: 56, color: flakeColor.color, isRound: isRound)
    output.present(camera: camera, origin: .zero, fov: 56)

    let image = try #require(await output.renderImage(size: CGSize(width: 1020, height: 1020), shaderTime: 0))
    var brightest = SIMD3<Float>.zero
    for index in stride(from: 0, to: image.rgba8Pixels.count, by: 4) {
        let pixel = image.rgba8Pixels[index..<(index + 3)].map(Float.init)
        brightest = simd_max(brightest, SIMD3(pixel[0], pixel[1], pixel[2]))
    }
    return brightest
}

/// The pixels of each sprite are those that Particle_SnowDraw, particle.c 2577–2673, takes from BG_ETC.TIM. The triangle
/// covers the texels above its diagonal, and the palette follows the depth.
@Test(.needsDisc) func flakesHaveTheTexelsOfTheDisc() throws {
    let sheet = try TestDisc.library().file("TIM/BG_ETC.TIM"), stride = 128
    let pixels = 8 + sheet.u32(8) + 12
    func level(_ column: Int, _ row: Int, palette: Int) -> Int {
        let entry = sheet.u8(pixels + row * stride + column / 2) >> (column % 2 * 4) & 15
        return sheet.u16(pixels + palette * stride + entry * 2) & 31
    }

    for depth in 1..<10 {
        let isNear = depth < 2, isFar = depth >= 8
        let size = isNear ? 4 : isFar ? 1 : 3, left = isNear ? 3 : 0
        var expected = [FlakeSprite.Texel]()
        for row in 0..<size {
            for column in 0..<(size - row) {
                let level = level(left + column, 112 + row, palette: isNear ? 96 : isFar ? 103 : 96 + depth)
                if level > 0 { expected.append(.init(column: column, row: row, level: Float(level))) }
            }
        }
        #expect(FlakeSprite(depth: Float(depth) + 0.5).texels == expected, "\(depth) m")
    }
}

/// Dynamic and Enhanced only light the flakes in front of Harry.
@Test func flashlightLightsTheSnowAhead() {
    let lamp = NightStreet.Lamp(position: [0, 1.3, 0], direction: [0, 0, -1])
    let beam = SnowBeam(lamp: lamp, share: 1)
    let ahead = beam.light(at: [0, 1.3, -3])
    #expect(ahead.min() > 48)
    #expect(all(beam.light(at: [1.5, 1.3, -3]) .< ahead) && beam.light(at: [1.5, 1.3, -3]).min() > 0)
    #expect(all(beam.light(at: [0, 1.3, -12]) .< ahead))
    #expect(beam.light(at: [0, 1.3, 3]) == .zero && beam.light(at: [3, 1.3, 0]) == .zero)
    #expect(beam.light(at: [0, 1.3, -30]) == .zero && beam.light(at: lamp.position) == .zero)
    #expect(SnowBeam(lamp: lamp, share: 0).light(at: [0, 1.3, -3]) == .zero)
}
