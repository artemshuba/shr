import Testing
@testable import SH1Rendering

@Test func openingFogRamp() {
    let ramp = OpeningFog.ramp
    #expect(ramp.count == 128)
    #expect(ramp == ramp.sorted())
    #expect([0,8,16,24,32,48,64,80,96,108,110,111,127].map { ramp[$0] }
            == [0,5,49,84,105,151,194,225,244,253,254,255,255])
    let sky = (OpeningFog.background * Float(255)).rounded(.toNearestOrAwayFromZero)
    #expect(sky == SIMD3<Float>(107,99,115))
}
