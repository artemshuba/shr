import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

// Cheryl_FootstepSfxPlay evaluated in Python, by the distance in metres.
@Test func cherylFadesInTheDistance() {
    let expected: [(Float, Int)] = [
        (3, 122), (7, 122), (8, 119), (9, 102), (10, 83), (11, 62), (12, 39), (13, 14), (13.6, 0), (40, 0),
    ]
    for (distance, volume) in expected {
        let harry = SIMD3<Float>(5, 0, -20)
        #expect(StoryFootstep.chaseVolume(from: harry + [distance, 3, 0], to: harry) == volume, "\(distance) m")
        #expect(StoryFootstep.chaseVolume(from: harry - [0, 0, distance], to: harry) == volume, "\(distance) m")
    }
}

@Test func storyStepsFollowTheirSource() {
    let harry = SIMD3<Float>.zero
    let eye = CameraPose(position: [0, 0, 4], yaw: 0, pitch: 0)
    func step(_ point: SIMD3<Float>, _ volume: Int = StoryFootstep.sceneVolume) -> CombatMix {
        StoryFootstep(.cheryl, at: point, volume: volume, pitch: 0, player: harry, camera: eye).mix
    }

    // Entry 1353 leaves Cheryl 67 of the 127 levels, before the distance.
    let levels = [3, 6, 10, 14].map { step([0, 0, -$0]).left }
    #expect(levels == levels.sorted(by: >) && levels.allSatisfy { (1...67).contains($0) })
    #expect(abs(Float(levels[1]) / Float(levels[2]) - 2) < 0.15, "Half as loud every four metres.")

    let right = step([8, 0, 0]), left = step([-8, 0, 0])
    #expect(right.right > right.left && left.left > left.right && right.right == left.left)

    // The distant steps are 16 metres away, at three to five levels.
    for volume in [75, 106] { #expect((3...5).contains(step([0, 0, -16], volume).left)) }
}

// Sources of sharedFunc_800CDAA8_0_s02: PlayerState_Reset, WalkForward and TurnRight.
@Test func sceneClosesTheWalkDuringTheLink() {
    typealias Motion = PlayerLocomotion.Motion
    var random = CombatRandom()
    func gains(after turn: Motion?, scripted: Bool) -> [Int] {
        var feet = PlayerFootsteps()
        func play(_ motion: Motion, _ status: Int, _ key: Int) -> [Int] {
            let frame = PlayerFootsteps.Frame(motion: motion, status: status, key: key, scripted: scripted)
            return feet.advance(frame, material: 1, random: &random).map(\.gain)
        }
        _ = play(.walk, Motion.walk.activeStatus, 3)
        if let turn { _ = play(turn, turn.linkStatus, 193) }
        let link = play(.idle, Motion.idle.linkStatus, 503)
        return link + [0] + play(.idle, Motion.idle.activeStatus, 503)
    }

    #expect(gains(after: nil, scripted: true) == [64, 0])
    #expect(gains(after: nil, scripted: false) == [0, 24])
    #expect(gains(after: .turnRight, scripted: true) == [0])
    #expect(gains(after: .turnRight, scripted: false) == [0, 24])
}

@Test(.needsDisc)
func harryStepsInGameplay() throws {
    let map = try TestDisc.library().map(.opening)
    let sounds = try #require(map.opening).sounds
    #expect(Set(sounds.steps.keys) == Set(CombatCue.footsteps))
    // BASE.VAB stores program 0 at 55 of 127 and program 1 at 127. MAP000.VAB has 127.
    #expect(sounds.steps[.concrete]?.left == 6875 && sounds.steps[.concrete]?.right == 6875)
    #expect(sounds.steps[.metal]?.left == 15876 && sounds[.footstep]?.left == 15876)

    var start = World(map: map)
    start.finishForExploration()
    func contacts(_ controls: Set<Control>, running: Bool, hz: Int) -> [Double] {
        var world = start, times = [Double]()
        for i in 1...(hz * 2) {
            world.advance(seconds: 1 / Double(hz), controls: controls, running: running)
            for step in world.footsteps {
                #expect(step.walker == .harry(.concrete) && step.mix.isAudible)
                times.append(Double(i) / Double(hz))
            }
        }
        return times
    }

    #expect(contacts([], running: false, hz: 120).isEmpty)
    // 22 keys per second over 23 keys with two contacts, and 30 over 20 for the run.
    let walk = contacts([.forward], running: false, hz: 120)
    #expect(walk.count == 4)
    for (time, key) in zip(walk, [6.0, 18, 29, 41]) { #expect(abs(time - (key - 1) / 22) < 0.03) }
    #expect(contacts([.forward], running: true, hz: 120).count > walk.count)
    #expect(contacts([.forward], running: false, hz: 30).count == walk.count)
    #expect(!contacts([.backward], running: false, hz: 120).isEmpty)
    #expect(!contacts([.right], running: false, hz: 120).isEmpty)

    // A tap ends with a single quiet step.
    var tap = start
    for _ in 0..<20 { tap.advance(seconds: 1 / 120, controls: [.forward], running: false) }
    #expect(tap.footsteps.isEmpty)
    var closing = [StoryFootstep]()
    for _ in 0..<120 {
        tap.advance(seconds: 1 / 120, controls: [], running: false)
        closing += tap.footsteps
    }
    #expect(closing.count == 1 && closing.allSatisfy { $0.mix.volume < 64 })
}

@Test(.needsDisc)
func cherylRunsOutOfEarshot() throws {
    var world = World(map: try TestDisc.library().map(.opening))
    world.finishForExploration()
    for _ in 0..<480 where !world.inCutscene {
        world.advance(seconds: 1 / 120, controls: [.forward], running: true)
    }
    world.skipCutscene()
    try #require(world.spottedCheryl && world.footsteps.isEmpty)

    // Harry stays behind, so every step of hers is farther than the last one.
    var heard = [(distance: Float, level: Int)]()
    for _ in 0..<600 {
        world.advance(seconds: 1 / 120, controls: [], running: false)
        guard let child = world.cheryl, let harry = world.visiblePlayer else { break }
        for step in world.footsteps where step.walker == .cheryl {
            heard.append((simd_distance(child.position, harry.position), max(step.mix.left, step.mix.right)))
        }
    }
    try #require(heard.count > 4)
    let first = try #require(heard.first), last = try #require(heard.last)
    #expect(first.level > 0 && last.distance > first.distance && last.level < first.level)
    #expect(heard.filter { $0.distance > 13.7 }.allSatisfy { $0.level == 0 })
}
