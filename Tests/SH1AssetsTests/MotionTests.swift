import SHCore
import Foundation
import Testing
@testable import SH1Assets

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
