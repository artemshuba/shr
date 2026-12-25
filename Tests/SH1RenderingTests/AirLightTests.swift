import SH1Assets
import Testing
import simd
@testable import SH1Rendering

/// Smoke is as bright as its place: under the lamp, in the flashlight or away from both.
@Test
func airLightFollowsTheLamps() {
    let night = SIMD3<Float>(repeating: 0.02)
    var light = AirLight(base: .even(night))
    #expect(light.color(at: [0, 1.3, -3]) == night)

    light.beam = SnowBeam(lamp: NightStreet.Lamp(position: [0, 1.3, 0], direction: [0, 0, -1]), share: 1)
    #expect(all(light.color(at: [0, 1.3, -3]) .> night) && light.color(at: [0, 1.3, 3]) == night)

    light = AirLight(base: .even(night), lamp: AirLight.Lamp(position: [0, 3, 0], color: [0.2, 0.1, 0.1], range: 5))
    #expect(all(light.color(at: [0, 2, 0]) .> light.color(at: [3, 2, 0])))
    #expect(light.color(at: [6, 3, 0]) == night)
}
