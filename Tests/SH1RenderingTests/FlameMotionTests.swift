import simd
import Testing
@testable import SH1Rendering

private let step = 1.0 / 60

private func placement(_ position: SIMD3<Float>) -> simd_float4x4 {
    var matrix = matrix_identity_float4x4
    matrix.columns.3 = SIMD4(position, 1)
    return matrix
}

// The hand swings by 6 cm at the pace of Harry's steps while he walks at 1.4 m/s.
@Test func lightIgnoresTheSwingOfTheHand() throws {
    var motion = FlameMotion()
    var light = [Float](), flame = [Float]()
    for tick in 0..<600 {
        let time = Double(tick) * step
        let body = SIMD3<Float>(0, 0, -1.4 * Float(time))
        let hand = SIMD3<Float>(0.06 * Float(sin(time * 2 * .pi)), 1.1, -0.3)
        motion.follow(hand, placement: placement(body), time: time)
        guard tick >= 300 else { continue }

        light.append(try #require(motion.light).x)
        flame.append(try #require(motion.flame).x)
        // It keeps up with Harry himself.
        #expect(abs(try #require(motion.light).z - body.z + 0.4) < 0.001)
    }
    func swing(_ values: [Float]) -> Float { (values.max() ?? 0) - (values.min() ?? 0) }
    #expect(swing(flame) > 0.119)
    #expect(swing(light) < swing(flame) * 0.3)
    // The tip stays behind.
    #expect(motion.lean.z > 0.02 && simd_length(motion.lean) <= 0.0351)
}

@Test func lightFlickersSoftly() throws {
    var motion = FlameMotion()
    var previous: Float?
    var range: ClosedRange<Float> = 1...1
    for tick in 0..<1200 {
        motion.follow([0, 1, 0], placement: matrix_identity_float4x4, time: Double(tick) * step)
        if let previous { #expect(abs(motion.brightness - previous) < 0.01) }
        previous = motion.brightness
        range = min(range.lowerBound, motion.brightness)...max(range.upperBound, motion.brightness)
        #expect(motion.light == [0, 1.06, -0.1] && motion.lean == .zero)
    }
    #expect(range.lowerBound > 0.94 && range.lowerBound < 0.97)
    #expect(range.upperBound > 1.03 && range.upperBound < 1.06)
}

@Test func flameStartsOverAfterAJump() {
    var motion = FlameMotion()
    motion.follow([0, 1, 0], placement: matrix_identity_float4x4, time: 1)
    // A door moves Harry to another room.
    motion.follow([0.1, 1, 0], placement: placement([20, 0, 0]), time: 1 + step)
    #expect(motion.lean == .zero && motion.light == [20.1, 1.06, -0.1])
    // A pause draws the same moment again.
    let held = motion
    motion.follow([0.1, 1, 0], placement: placement([20, 0, 0]), time: 1 + step)
    #expect(motion.light == held.light && motion.flame == held.flame && motion.brightness == held.brightness)

    motion.follow(nil, placement: matrix_identity_float4x4, time: 2)
    #expect(motion.light == nil && motion.flame == nil)
}
