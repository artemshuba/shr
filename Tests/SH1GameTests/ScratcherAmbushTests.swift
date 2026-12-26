import Testing
@testable import SH1Assets
@testable import SH1Game

private let metre = 4096

/// HangedScratcher_Init: how one begins, by the step of its row.
@Test func scratcherBeginsAsItsRowSays() {
    #expect(ScratcherSpawn(step: 14) == .groundPatrol && ScratcherSpawn(step: 7) == .groundPatrol)
    #expect(ScratcherSpawn(step: 0) == nil)
    #expect(ScratcherSpawn.allCases.filter(\.isOverhead) == [.overheadIdle, .overheadWait])
    #expect(ScratcherSpawn.allCases.filter { $0.control == .triggeredEntry } == [.fromWall, .fromWater, .fromCeiling])
    #expect(ScratcherSpawn.allCases.filter { $0.timer > 0 } == [.groundPause])
}

/// HangedScratcher_Control_14: each entrance lands once, and only the one out of the water breaks its surface.
@Test func scratcherEntranceSoundsOnce() {
    func sounds(_ keys: ClosedRange<Int>, material: Int) -> [ScratcherEntrance.Sound] {
        var entrance = ScratcherEntrance()
        return keys.flatMap { entrance.advance(key: $0, at: [metre, 0, metre], material: { _ in material }) }
    }

    #expect(sounds(30...50, material: 0) == [.init(cue: .clawLanding, place: [metre, 0, metre])])
    #expect(
        sounds(51...90, material: 11) == [
            .init(cue: .clawSurface, place: [metre, 2048, metre + 6144]),
            .init(cue: .clawSplash, place: [metre, 0, metre + 2457]),
        ])
    #expect(sounds(91...97, material: 0) == [.init(cue: .clawLanding, place: [metre, 0, 0])])

    var entrance = ScratcherEntrance()
    let hidden = (50...53).filter {
        _ = entrance.advance(key: $0, at: .zero, material: { _ in 0 })
        return entrance.isHidden
    }
    #expect(hidden == [51])
}

/// sharedFunc_800D3214_5_s00 and its version in MAP6_S03.
@Test func eachSewerHasItsCeiling() {
    func ends(_ ceiling: ScratcherCeiling, _ x: Int, _ z: Int, material: Int = 1) -> Bool {
        ceiling.ends(at: [x * metre, 0, z * metre], material: material)
    }

    #expect(ends(.sewer, 0, 0) && !ends(.sewer, 0, -10) && !ends(.sewer, 0, 0, material: 7))
    #expect(ends(.sewer, -60, -5) && !ends(.sewer, -60, -12) && !ends(.sewer, -50, -5))
    #expect(ends(.sewer, -85, -90) && !ends(.sewer, -90, -90) && !ends(.sewer, -85, -88))

    #expect(ends(.lowerSewer, -20, 37) && !ends(.lowerSewer, -20, 38))
    #expect(ends(.lowerSewer, -23, 60) && !ends(.lowerSewer, -20, 60) && ends(.lowerSewer, -17, 60))
    #expect(ends(.lowerSewer, 17, 60) && !ends(.lowerSewer, 20, 60) && ends(.lowerSewer, 23, 20))
    #expect(!ends(.lowerSewer, 23, 40) && !ends(.lowerSewer, 23, 60, material: 7))
}

/// What it sees of Harry depends on the light, and by day it sees nothing.
@Test func scratcherSeesTheLampFarther() {
    func base(_ light: EnemyLight, isOverhead: Bool) -> Int? {
        ScratcherSenses(light: light, camera: nil).sight(isOverhead: isOverhead)?.base
    }

    #expect(base(.day, isOverhead: true) == nil && base(.day, isOverhead: false) == nil)
    #expect(base(.lamp, isOverhead: true) == 2 * metre && base(.lamp, isOverhead: false) == 6144)
    #expect(base(.dark, isOverhead: true) == 6144 && base(.dark, isOverhead: false) == 4915)
}
