import AtomicBase
import Foundation
import SH1TestSupport
import SHCore
import SHRendering
import Testing
import simd
@testable import SH1Game
@testable import SH1Rendering

private struct FlakeColor {
    let color: SIMD3<Float>
    let brightness: Float
    let expected: SIMD3<Float>
}

/// Particle_SnowDraw at ae9ba34, particle.c 2592–2598, multiplies its sprite by the color of the snow. The middle of the
/// sprite is 255 on the disc, so a flake adds 255 × color × brightness / 128 to a black picture: 96 for the 48 of preset
/// 1, and 32, 32 and 48 for the 16, 16 and 24 of preset 6.
@Test(
    .needsMetal,
    arguments: [
        FlakeColor(color: [48, 48, 48], brightness: 1, expected: [96, 96, 96]),
        FlakeColor(color: [48, 48, 48], brightness: 0.5, expected: [48, 48, 48]),
        FlakeColor(color: [16, 16, 24], brightness: 1, expected: [32, 32, 48]),
    ])
@MainActor private func snowKeepsTheColorOfThePackets(_ flakeColor: FlakeColor) async throws {
    let output = try RenderStage { _ in }
    output.scene.environment.background = .color(Vector3(0, 0, 0))
    let snow = Snowfall(parent: output.scene.root)
    let camera = CameraPose(position: .zero, yaw: 0, pitch: 0)
    let view = CameraView(camera)
    let flake = SnowFlake(point: view.forward * 1.5, brightness: flakeColor.brightness)
    snow.update([flake], view: view, origin: .zero, fov: 56, color: flakeColor.color)
    output.present(camera: camera, origin: .zero, fov: 56)

    let image = try #require(await output.renderImage(size: CGSize(width: 1020, height: 1020), shaderTime: 0))
    var brightest = SIMD3<Float>.zero
    for index in stride(from: 0, to: image.rgba8Pixels.count, by: 4) {
        let pixel = image.rgba8Pixels[index..<(index + 3)].map(Float.init)
        brightest = simd_max(brightest, SIMD3(pixel[0], pixel[1], pixel[2]))
    }
    #expect(simd_reduce_max(simd_abs(brightest - flakeColor.expected)) < 6, "\(brightest)")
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
