import SHCore
import Foundation
import Testing
@testable import SH1Assets

@Test func blendBeforeParentComposition() throws {
    // Translation plus two bones rotating from identity to a quarter turn.
    let quarterTurn = MotionFixture.Rotation.quarterTurn(negativeSine: -127)
    let fixture = MotionFixture(
        joints: [
            .init(translation: 0),
            .init(parent: 0, rotation: 0),
            .init(parent: 1, rotation: 1, bindX: 2),
        ],
        frames: [
            .init(rotations: [.identity, .identity]),
            .init(x: 8, rotations: [quarterTurn, quarterTurn]),
        ]
    )
    let motion = try Motion(fixture.encode())
    let mid = motion.pose(PoseSample(frame: 0, next: 1, fraction: 0.5))
    let scale: Float = 127.0 / 128
    #expect(mid[0].offset == SIMD3<Float>(4, 0, 0))
    #expect(mid[2].offset == SIMD3<Float>(4 + scale, scale, 0))
    #expect(mid[2].basis.columns.0 == SIMD3<Float>(0, scale * scale / 2, 0))
    #expect(
        motion.pose(PoseSample(frame: 0, next: 1, fraction: 1))[2].offset
            == motion.pose(PoseSample(frame: 1))[2].offset)
}
