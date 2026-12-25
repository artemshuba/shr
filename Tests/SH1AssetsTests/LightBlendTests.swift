import SH1TestSupport
import Testing
@testable import SH1Assets

/// The evening of the old town with the flashlight off: preset 1 goes over to 6.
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
}
