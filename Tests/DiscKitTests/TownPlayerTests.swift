import Foundation
import Testing
import simd
@testable import DiscKit

@Test func rejectsTruncatedStreetCollision() {
    var collision = TownCollision()
    #expect(throws: FormatError.self) { try collision.load(Data(count: 0x54)) }
    var bytes = Data(count: 0x80)
    bytes[0x54+10] = 1
    #expect(throws: FormatError.self) { try collision.load(bytes) }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func moveThroughOldTown() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let grid = try #require(disc.map(.town).collision)
    let hero = try disc.model("HERO")
    let start = TownPlayer(collision: grid)
    #expect(abs(start.position.y - 38/256) < 0.001)
    #expect(start.sample.frame == 503)

    func move(_ from: TownPlayer, _ keys: Set<Character>, _ count: Int,
              run: Bool = false, hz: Int = 60) -> TownPlayer {
        var result = from
        for _ in 0..<count {
            result.advance(seconds: 1/Double(hz), keys: keys, running: run, collision: grid)
        }
        return result
    }

    let walk = move(start, ["w"], 60)
    #expect(walk.action == .walk && walk.speed == 1.4)
    #expect((1...23).contains(walk.sample.frame))
    #expect(walk.position.z < start.position.z - 1.2)
    let stop = move(walk, [], 1)
    #expect(stop.position == walk.position && stop.action == .idle)
    #expect(stop.previous != nil && stop.blend < 1)
    let vertices = hero.positions(sample: stop.sample, from: stop.previous, blend: stop.blend)
    #expect(vertices.count == hero.triangles * 3 && vertices.allSatisfy { $0.y.isFinite })
    let run = move(start, ["w"], 180, run: true)
    #expect(run.action == .run && run.speed > 4)
    #expect((26...45).contains(run.sample.frame))
    for hz in [30, 75, 120] {
        let other = move(start, ["w"], 3 * hz, run: true, hz: hz)
        #expect(simd_distance(other.position,run.position) < 0.001)
        #expect(other.sample == run.sample)
    }
    #expect(move(start, ["w"], 480, run: true).speed == 5)
    let right = move(start, ["d"], 20)
    #expect(right.yaw > 0 && right.action == .turnRight && right.position == start.position)
    #expect(move(start, ["a"], 20).yaw < 0)
    #expect(move(start, ["s","d"], 30).yaw < 0)
    #expect(move(start, ["s"], 30).position.z > start.position.z)
    #expect(move(start, ["q"], 30).position.x < start.position.x)
    #expect(move(start, ["e"], 20, run: true).action == .runRight)
    let flip = move(start, ["q","e"], 60)
    #expect(abs(flip.yaw - Float.pi) < 0.001 && flip.position == start.position)
    #expect(move(flip, ["w"], 25).position.z > start.position.z)

    // Walk into the café wall, then along a ramp to the road.
    var p = SIMD2<Float>(19.4,-54.4)
    for _ in 0..<180 { p = grid.move(p,[0.05,0]) }
    #expect((21.85...22.0).contains(p.x))
    let boom = grid.boomLength(from: [p.x,1.1,p.y], yaw: -.pi/2, pitch: 0.2, length: 3.65)
    #expect(boom < 0.5)
    p = [19.4,-61.5]
    let ramp = try #require(grid.ground([16.42,-61.5]))
    #expect(ramp > 0 && ramp < 0.148)
    for _ in 0..<120 { p = grid.move(p,[-0.05,0]) }
    #expect(p.x < 14 && grid.ground(p) == 0)
    #expect(grid.ground([5,-120.5]) == nil)
    var tree = SIMD2<Float>(19.4,-53.52)
    for _ in 0..<38 { tree = grid.move(tree,[-0.05,0]) }
    #expect(simd_distance(tree, [17.51,-53.52]) > 0.3)
}
