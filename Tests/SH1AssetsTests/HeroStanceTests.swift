import SHCore
import Foundation
import simd
import Testing
@testable import SH1Assets

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func idleBootContacts() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let hero = try Library(url: URL(fileURLWithPath: path)).model("HERO")
    let frames = HeroStance.frames
    let start = hero.positions(sample: PoseSample(frame: frames.lowerBound), stabilizeIdle: true)
    // The bottom 5 cm are below both trouser cuffs. Track the same vertices
    // through every frame, rather than picking a new lowest vertex each time.
    let boots = start.indices.filter { start[$0].y / 256 + HeroStance.originHeight < 0.05 }
    for side: Float in [-1, 1] {
        let sole = try #require(boots.filter { start[$0].x * side > 0 }.map { start[$0].y }.min())
        #expect(abs(sole / 256 + HeroStance.originHeight) < 0.00001)
    }

    var maxSlip: Float = 0, upperMotion: Float = 0
    let head = try #require(start.indices.max { start[$0].y < start[$1].y })
    let chest = try #require(
        start.indices.min {
            simd_distance(start[$0], [0, 85, -35]) < simd_distance(start[$1], [0, 85, -35])
        })
    var headPath = [SIMD3<Float>]()
    var chestHeight = [Float]()
    for frame in frames {
        let next = frame == frames.upperBound ? frames.lowerBound : frame + 1
        for step in 0..<12 {
            let sample = PoseSample(frame: frame, next: next, fraction: Float(step) / 12)
            let vertices = hero.positions(sample: sample, stabilizeIdle: true)
            headPath.append(vertices[head] / 256)
            chestHeight.append(vertices[chest].y / 256)
            for i in boots { maxSlip = max(maxSlip, simd_distance(start[i], vertices[i]) / 256) }
            upperMotion = max(upperMotion, simd_distance(start[head], vertices[head]) / 256)
        }
    }
    print("Idle boot drift \(maxSlip) m, head motion \(upperMotion) m")
    #expect(maxSlip < 0.00001)
    #expect(upperMotion > 0.005)
    let rise = try #require(chestHeight.max()) - #require(chestHeight.min())
    #expect(rise > 0.015)

    // At 120 Hz the change in displacement must stay small even when
    // crossing a 10 Hz ANM key or wrapping back to the first frame.
    let deltas = headPath.indices.map { headPath[($0 + 1) % headPath.count] - headPath[$0] }
    let changes = deltas.indices.map { simd_distance(deltas[$0], deltas[($0 + 1) % deltas.count]) }
    let worst = try #require(changes.max())
    #expect(worst < 0.00002)

    let idle = PoseSample(frame: 526), walk = PoseSample(frame: 8)
    let resting = hero.positions(sample: idle, stabilizeIdle: true)
    let stepping = hero.positions(frame: walk.frame)
    #expect(stepping == hero.positions(sample: walk, stabilizeIdle: true))
    for (from, to, reference) in [(idle, walk, resting), (walk, idle, stepping)] {
        let first = hero.positions(sample: to, from: from, blend: 0, stabilizeIdle: true)
        #expect(first == reference)
        let half = hero.positions(sample: to, from: from, blend: 0.5, stabilizeIdle: true)
        #expect(half != resting && half != stepping)
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func runningHeadTurn() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let hero = try Library(url: URL(fileURLWithPath: path)).model("HERO")
    let sample = PoseSample(frame: 32)
    let straight = hero.positions(sample: sample)
    let turned = hero.positions(sample: sample, headYaw: .pi / 4)
    let moved = straight.indices.filter { straight[$0] != turned[$0] }
    #expect(!moved.isEmpty)
    let top = try #require(straight.map(\.y).max())
    #expect(moved.allSatisfy { top - straight[$0].y < 0.4 * 256 })
}
