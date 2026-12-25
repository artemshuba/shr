import SH1TestSupport
import SHCore
import Foundation
import simd
import Testing
@testable import SH1Assets

/// ANIM/HB_BASE.ANM and the animations of Cheryl lift their skeletons by the same height.
@Test(.needsDisc) func rootHeights() throws {
    #expect(try TestDisc.library().model("HERO").rootHeight == 255.0 / 256)
    #expect(try TestDisc.map(.opening).cheryl?.rootHeight == 255.0 / 256)
}

@Test(.needsDisc)
func runningHeadTurn() throws {
    let hero = try TestDisc.library().model("HERO")
    let sample = PoseSample(frame: 32)
    let straight = hero.positions(sample: sample)
    let turned = hero.positions(sample: sample, headYaw: .pi / 4)
    let moved = straight.indices.filter { straight[$0] != turned[$0] }
    #expect(!moved.isEmpty)
    let top = try #require(straight.map(\.y).max())
    #expect(moved.allSatisfy { top - straight[$0].y < 0.4 * 256 })
}
