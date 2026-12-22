import Foundation
import Testing
@testable import DiscKit

@Test func fractionalPlaybackAndLoop() {
    var cursor = PlaybackCursor(frame: 23)
    let walk = 1...23
    cursor.advance(seconds: 1.0/48, rate: 24, range: walk)
    #expect(cursor.sample(range: walk, smooth: true, loopBlend: true)
            == PoseSample(frame: 23, next: 1, fraction: 0.5))
    #expect(cursor.sample(range: walk, smooth: false, loopBlend: true) == PoseSample(frame: 23))
    #expect(cursor.sample(range: walk, smooth: true, loopBlend: false) == PoseSample(frame: 23))
    cursor.advance(seconds: 1.0/48, rate: 24, range: walk)
    #expect(cursor.sample(range: walk, smooth: true, loopBlend: true) == PoseSample(frame: 1))
}

@Test func sameProgressAtDifferentRefreshRates() {
    for hz in [60, 120, 144] {
        let clip = 248...320
        var cursor = PlaybackCursor(frame: 248)
        for _ in 0..<(hz / 2) {
            cursor.advance(seconds: 1.0 / Double(hz), rate: 7, range: clip)
        }
        let sample = cursor.sample(range: clip, smooth: true, loopBlend: true)
        #expect(sample.frame == 251)
        #expect(sample.next == 252)
        #expect(abs(sample.fraction - 0.5) < 0.00001)
    }
}

@Test func blendBeforeParentComposition() throws {
    // Translation plus two bones rotating from identity to a quarter turn.
    var bytes = Data(repeating: 0, count: 80)
    bytes[0] = 38
    bytes[2] = 2
    bytes[3] = 1
    bytes[4] = 21
    bytes[6] = 3
    bytes[12] = 80
    bytes[16] = 2
    bytes[20] = 255
    bytes[21] = 255
    bytes[28] = 255
    bytes[32] = 1
    bytes[33] = 1
    bytes[34] = 255
    bytes[35] = 2
    bytes[59] = 8
    for p in [41, 50] {
        bytes[p] = 127
        bytes[p+4] = 127
        bytes[p+8] = 127
        bytes[p+22] = 129
        bytes[p+24] = 127
        bytes[p+29] = 127
    }
    let motion = try Motion(bytes)
    let mid = motion.pose(PoseSample(frame: 0, next: 1, fraction: 0.5))
    let scale: Float = 127.0/128
    #expect(mid[0].offset == SIMD3<Float>(4,0,0))
    #expect(mid[2].offset == SIMD3<Float>(4 + scale,scale,0))
    #expect(mid[2].basis.columns.0 == SIMD3<Float>(0,scale*scale/2,0))
    #expect(motion.pose(PoseSample(frame: 0, next: 1, fraction: 1))[2].offset
            == motion.pose(PoseSample(frame: 1))[2].offset)
}
