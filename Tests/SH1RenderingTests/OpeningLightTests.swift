import CoreGraphics
import Foundation
import SHCore
import SHRendering
@testable import SH1Game
import SH1TestSupport
import simd
import Testing
@testable import SH1Assets
@testable import SH1Rendering

// WORLD_ENV_PRESETS lies in PAL BODYPROG behind the key stream of the disc loader.
@Test(.needsDisc)
func environmentPresetsMatchTheDisc() throws {
    let recordSize = 44
    let presets = 538_948
    let program = try TestDisc.library().file("1ST/BODYPROG.BIN")
    var key: UInt32 = 0
    var words = [UInt32]()
    for p in stride(from: 0, to: presets + 10 * recordSize, by: 4) {
        key = (key &+ 0x0130_9125) &* 0x03a4_52f7
        words.append(UInt32(program.u32(p)) ^ key)
    }
    let table = words.withUnsafeBytes { Data($0) }

    for (index, preset) in [(1, EnvironmentPreset.street), (6, .dark), (10, .lighter)] {
        let p = presets + (index - 1) * recordSize
        #expect(table.i16(p + 6) == preset.light)
        #expect(SIMD3(table.i16(p + 8), table.i16(p + 10), table.i16(p + 12)) == preset.tint)
        #expect(table.u32(p + 16) == preset.distance)
        #expect(SIMD3(table.u8(p + 20), table.u8(p + 21), table.u8(p + 22)) == preset.fog)
        #expect(table.u8(p + 33) == preset.snow && table.u8(p + 37) == preset.rain)
        #expect(table.u8(p) & 4 == preset.brightness >> 10)
        #expect(table.u8(p + 1) == preset.levelMax && table.u16(p + 4) == preset.spot)
        #expect((table.u8(p + 14) != 0) == preset.hasFog)
    }
}

@Test func openingLightEndpoints() {
    let street = OpeningLight(darkness: 0), dark = OpeningLight(darkness: 1)
    #expect(street == .street && street.tint * 128 == [133, 140, 151] && street.fog == [108, 100, 116])
    #expect(street.lift == 0 && street.rampOffset == 0 && street.gain == .one)
    // (1638 >> 5) × 1802 >> 12, and so on. The brightness of 28 loses four levels to the dither.
    #expect(dark.tint * 128 == [22, 39, 56] && dark.fog == .zero && dark.lift == 24)
    #expect(dark.background == SIMD3(repeating: 24 / 248) && dark.snow == 16 && dark.rain == 8)
    #expect(dark.gain.max() < 0.4 && dark.gain.x < dark.gain.z)

    let half = OpeningLight(darkness: 0.5)
    #expect(half.fog == [54, 50, 58] && half.lift == 10 && half.snow == 32)
    #expect(OpeningLight(darkness: 2) == dark && OpeningLight(darkness: -1) == street)
}

@Test func darkFogRampReachesFurther() {
    #expect(OpeningFog.rampStep(distance: 55_296) == 37 && OpeningFog.rampStep(distance: 57_344) == 36)
    #expect(abs(OpeningLight(darkness: 1).rampOffset - (36.0 / 37 - 1)) < 0.0001)
}

@Test(.needsDisc, .needsMetal)
@MainActor func darknessDimsEveryLook() async throws {
    let disc = try TestDisc.library()
    let hero = try disc.model("HERO")
    let map = try TestDisc.map(.opening)
    let world = World(map: map)
    let stage = try Stage { _ in }
    stage.install(world)
    let camera = CameraPose(position: [-263, 2.2, -237], yaw: 0, pitch: -0.3)

    func picture(_ darkness: Float, drops: [RainDrop] = []) async throws -> [UInt8] {
        stage.render(
            camera: camera, fov: world.defaultFOV, player: nil, hero: hero, darkness: darkness, drops: drops)
        let image = await stage.output.renderImage(size: CGSize(width: 320, height: 180))
        return try #require(image).rgba8Pixels
    }
    func mean(_ pixels: [UInt8]) -> Double {
        Double(pixels.enumerated().reduce(0) { $1.offset % 4 == 3 ? $0 : $0 + Int($1.element) })
            / Double(pixels.count / 4 * 3)
    }

    let street = try await picture(0)
    let half = try await picture(0.5)
    let dark = try await picture(1)
    #expect(mean(street) > mean(half) + 10 && mean(half) > mean(dark) + 10)
    // The brightness setting keeps the darkest pixel above black: 24 of 248 levels.
    #expect(dark.enumerated().allSatisfy { $0.offset % 4 == 3 || $0.element >= 23 })

    // Rain only ever adds light.
    var weather = StreetWeather(), field = RainField()
    weather.startRain()
    weather.advance(raw: 70_000)
    for _ in 0..<60 { field.step(weather, camera: camera) { _ in (0, 0) } }
    let drops = field.drops(at: 0.5)
    let wet = try await picture(1, drops: drops)
    #expect(zip(wet, dark).allSatisfy { Int($0) >= Int($1) - 1 } && mean(wet) > mean(dark))
    #expect(try await picture(0) == street)

    // Enhanced follows, also when it is chosen in the dark, and comes back unchanged.
    try stage.setLighting(.enhanced)
    let bright = try await picture(0)
    let night = try await picture(1)
    #expect(mean(night) < mean(bright) * 0.6)
    try stage.setLighting(.original)
    #expect(try await picture(1) == dark)
    try stage.setLighting(.enhanced)
    #expect(try await picture(1) == night)
    #expect(try await picture(0) == bright)

    // A new visit starts in daylight.
    _ = try await picture(1)
    stage.install(world)
    #expect(try await picture(0) == street)
}

/// A surface that faces the light from one side gets as much in Enhanced as in the original, and one that turns away
/// keeps the light from everywhere.
@Test(.needsDisc)
func enhancedKeepsTheLightFromOneSide() throws {
    let story = try #require(try TestDisc.map(Location(MapName(1, 6))).story)
    let preset = try #require(story.lights(nil)).off
    let way = SIMD3<Float>(0, 0, -1)
    let base = Float(preset.environment.world) / 4096, extra = Float(preset.environment.spot) / 4096
    #expect(preset.isDirectional && base > 0 && extra > 0)

    let light = OpeningLight(day: preset, sunlight: way), dim = OpeningLight(day: preset, sunlight: .zero)
    let side = try #require(light.sideLight)
    #expect(simd_distance(side.way, way) < 1e-5 && light.gain == dim.gain && dim.sideLight == nil)

    func shade(_ level: Float) -> SIMD3<Float> { OpeningLight.linear(0.5 * light.tint * level + light.lift / 248) }
    let street = OpeningLight.linear(0.5 * OpeningLight.street.tint + OpeningLight.street.lift / 248)
    #expect(simd_distance(light.gain, shade(base) / street) < 1e-4)
    #expect(simd_distance(light.gain + side.gain, shade(base + extra) / street) < 1e-4)
}

@Test func theStreetHasNoLightFromOneSide() {
    #expect(OpeningLight.street.sideLight == nil && OpeningLight.street.gain == .one)
}
