import SH1TestSupport
import Testing
@testable import SH1Assets

/// The evening of the old town with the flashlight off, where preset 1 goes over to 6, and the way out of the last room,
/// where 9 goes over to 17.
@Suite(.needsDisc)
struct LightBlendTests {
    private static func lights() throws -> (day: LightPreset, night: LightPreset) {
        let story = try #require(try TestDisc.map(.town).story)
        let day = try #require(story.lights([1, 1])), night = try #require(story.lights([6, 3]))
        return (day.off, night.off)
    }

    @Test func blendBeginsAndEndsWithTheLights() throws {
        let (day, night) = try Self.lights()
        #expect(day.blended(with: night, share: 0) == day)
        #expect(day.blended(with: night, share: 1) == night)
    }

    @Test func blendTurnsDarkHalfway() throws {
        let (day, night) = try Self.lights()
        let early = day.blended(with: night, share: 0.4), late = day.blended(with: night, share: 0.6)
        #expect(!early.environment.isDark && late.environment.isDark)
        #expect(early.allowsFlashlight == day.allowsFlashlight && late.allowsFlashlight == night.allowsFlashlight)
        let half = day.blended(with: night, share: 0.5)
        #expect(half.snow == (day.snow &+ night.snow) / 2)
    }

    /// func_8003F838 of ae9ba34, compiled for the host with rows 9 and 17 of the PAL WORLD_ENV_PRESETS.
    @Test func blendOfTheEscapeMatchesTheOriginal() throws {
        struct Row {
            let weight: Int, spot: Int, world: Int, tint: SIMD3<Int>, levelLimit: Int, fogDistance: Int
            let fog: SIMD3<Int>, snow: SIMD3<Int>, brightness: Int

            init(
                _ weight: Int, spot: Int, world: Int, tint: SIMD3<Int>, levelLimit: Int, fogDistance: Int,
                fog: SIMD3<Int>, snow: SIMD3<Int>, brightness: Int
            ) {
                self.weight = weight
                self.spot = spot
                self.world = world
                self.tint = tint
                self.levelLimit = levelLimit
                self.fogDistance = fogDistance
                self.fog = fog
                self.snow = snow
                self.brightness = brightness
            }
        }
        let rows = [
            Row(
                0, spot: 7372, world: 614, tint: [4096, 2867, 2457], levelLimit: 255, fogDistance: 163840,
                fog: [0, 0, 0], snow: [64, 32, 16], brightness: 4096),
            Row(
                683, spot: 6142, world: 1194, tint: [4061, 3002, 2661], levelLimit: 254, fogDistance: 118079,
                fog: [0, 0, 0], snow: [61, 34, 21], brightness: 3413),
            Row(
                2047, spot: 3687, world: 2354, tint: [3993, 3276, 3071], levelLimit: 254, fogDistance: 26691,
                fog: [0, 0, 0], snow: [55, 39, 31], brightness: 2049),
            Row(
                2867, spot: 2211, world: 3051, tint: [3952, 3440, 3317], levelLimit: 254, fogDistance: 26624,
                fog: [43, 39, 39], snow: [52, 42, 37], brightness: 1229),
            Row(
                3277, spot: 1474, world: 3399, tint: [3931, 3521, 3439], levelLimit: 254, fogDistance: 26624,
                fog: [64, 60, 60], snow: [50, 44, 41], brightness: 819),
            Row(
                3414, spot: 1227, world: 3516, tint: [3925, 3549, 3481], levelLimit: 254, fogDistance: 26624,
                fog: [72, 66, 66], snow: [50, 45, 42], brightness: 682),
            Row(
                3700, spot: 712, world: 3759, tint: [3910, 3606, 3566], levelLimit: 254, fogDistance: 26624,
                fog: [87, 80, 80], snow: [49, 46, 44], brightness: 396),
            Row(
                4095, spot: 1, world: 4095, tint: [3891, 3685, 3685], levelLimit: 254, fogDistance: 26624,
                fog: [107, 99, 99], snow: [47, 47, 47], brightness: 1),
            Row(
                4096, spot: 0, world: 4096, tint: [3891, 3686, 3686], levelLimit: 255, fogDistance: 26624,
                fog: [108, 100, 100], snow: [48, 48, 48], brightness: 0),
        ]
        let ending = try #require(try TestDisc.map(.nowhere, loadStory: false).incubusEnding)
        for row in rows {
            let light = ending.ruinLight.blended(with: ending.hazeLight, share: Float(row.weight) / 4096)
            let environment = light.environment
            #expect(environment.spot == row.spot && environment.world == row.world, "\(row.weight)")
            #expect(environment.tint == row.tint && environment.levelLimit == row.levelLimit, "\(row.weight)")
            #expect(environment.hasFog && environment.fogDistance == row.fogDistance, "\(row.weight)")
            #expect(light.fog == row.fog && light.snow == row.snow, "\(row.weight)")
            #expect(light.brightness == row.brightness, "\(row.weight)")
        }
    }
}
