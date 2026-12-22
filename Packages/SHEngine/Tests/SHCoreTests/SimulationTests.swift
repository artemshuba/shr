import Foundation
import SHCore
import Testing

@Test func worldClockHandlesJitterAndPausedSimulation() {
    var clock = SimulationClock(hz: 120)
    #expect(clock.steps(for: clock.advance(0.75 / 120)) == 0)
    #expect(clock.fraction == 0.75)
    // Let a scripted shot run without accumulating physics work.
    for _ in 0..<90 { _ = clock.advance(1 / 60) }
    #expect(clock.steps(for: clock.advance(1.25 / 120)) == 2)
    #expect(clock.fraction < 0.00001)
    #expect(abs(clock.elapsed - (1.5 + 2.0 / 120)) < 0.000001)
    #expect(clock.advance(.nan) == 0)
    #expect(clock.advance(-1) == 0)
    #expect(clock.steps(for: clock.advance(3)) == 12)
}

@Test func cameraInterpolatesAcrossAngleWrap() {
    let a = CameraPose(position: .zero, yaw: .pi - 0.1, pitch: 0.5)
    let b = CameraPose(position: [2, 0, 4], yaw: -.pi + 0.1, pitch: -0.5)
    let mid = a.interpolated(to: b, fraction: 0.5)
    #expect(mid.position == [1, 0, 2])
    #expect(mid.pitch == 0)
    #expect(abs(mid.yaw - .pi) < 0.00001)
}

@Test func gridHandlesSlopesPostsAndMissingFloor() {
    var grid = CollisionGrid()
    grid.addFloor([0, 0, 0], [4, 1, 0], [0, 0, 4])
    grid.addFloor(.zero, .zero, .zero)
    grid.add(StreetBarrier(start: [1, 1], end: [1, 1], radius: 0.25, height: 2))
    #expect(grid.ground([1, 1]) == 0.25)
    #expect(grid.ground([3, 3]) == nil)
    #expect(grid.move([0.5, 1], [0.1, 0]) == [0.5, 1])
    #expect(grid.move([0.01, 1], [-0.1, 0]) == [0.01, 1])
    #expect(grid.resolveWalls([0.5, 1], [0.4, 0], radius: 0) == [0.75, 1])
    #expect(grid.resolveWalls([0, 1], [-0.1, 0], radius: 0) == [-0.1, 1])
}
