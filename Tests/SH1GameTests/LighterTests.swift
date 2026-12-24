import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

/// The scene of row 23 without its trigger, tick by tick.
private struct Scene {
    let collision: TownCollision
    var player: TownPlayer
    var lighter = Lighter()
    var events = EventDispatcher([])
    var scene: LighterScene
    var finished = false

    init() throws {
        let map = try TestDisc.map(.opening)
        collision = TownCollision(map: map)
        player = TownPlayer(collision: collision)
        scene = LighterScene(try #require(map.opening))
    }

    mutating func tick(_ raw: Int = 34, confirm: Bool = false, isFramed: Bool = true) {
        finished = scene.tick(
            raw: raw, confirm: confirm, isFramed: isFramed, player: &player, lighter: &lighter, events: &events,
            collision: collision)
    }

    /// Confirms a page once it is open.
    mutating func read(_ text: String) {
        tick()
        #expect(scene.subtitle == text)
        // The first press completes the page.
        tick(confirm: true)
        #expect(scene.subtitle == text)
        tick(confirm: true)
        #expect(scene.subtitle == nil)
    }
}

// MapEven_CutsceneAlleyGetsDarker: steps 0 to 11, then the default case.
@Test(.needsDisc)
func lighterSceneFollowsItsSteps() throws {
    var run = try Scene()
    // The borders come first, then Harry stops.
    for _ in 0..<10 { run.tick(isFramed: false) }
    #expect(run.scene.subtitle == nil)
    run.tick()
    run.tick()
    run.read("That's strange,\nit's getting darker.")

    // Nothing happens until the darkness is complete.
    for _ in 0..<200 { run.tick() }
    #expect(run.player.sample.frame < OpeningTrack.lighterFrames.lowerBound)
    run.events.setFlag(16)
    run.tick()
    let standing = run.player.sample
    run.tick()
    run.tick()
    #expect(run.player.sample == PoseSample(frame: 973, next: 974, fraction: 0) && run.player.previous == standing)

    // A tenth of a second of blending, then twenty keys at 15 per second.
    var ticks = 1
    while !run.scene.strikes, ticks < 1000 {
        #expect(!run.lighter.isBurning && run.lighter.light == 0)
        run.tick()
        ticks += 1
    }
    #expect(abs(Double(ticks * 34) / 4096 - (0.1 + 20.0 / 15)) < 0.02)
    #expect(run.player.sample == PoseSample(frame: 993) && run.lighter.isBurning && run.lighter.flame == nil)

    // Half a second of light. The flame appears in the middle.
    run.tick(1023)
    #expect(!run.scene.strikes && run.lighter.light == Float(1023) / 2048 && run.lighter.flame == nil)
    run.tick(1)
    #expect(run.lighter.light == 0.5 && run.lighter.flame != nil)
    run.tick(1024)
    #expect(run.lighter.light == 1)
    run.tick(1)
    #expect(!run.events.flags.contains(17))
    run.read("......better than nothing,\nI guess.")
    #expect(run.events.flags.contains(17) && run.player.sample.frame == 993 && !run.player.carriesLighter)
    run.tick()
    #expect(run.finished && run.player.carriesLighter && run.player.blend == 1)
    #expect(HeroStance.frames.contains(run.player.sample.frame))
}

@Test func lighterFlickersAFewPercent() {
    var flicker = LighterFlicker()
    var random = CombatRandom(seed: 1514)
    var shares = [Float]()
    for _ in 0..<(120 * 30) {
        flicker.update(raw: 34, random: &random)
        shares.append(flicker.share)
    }
    let mean = shares.reduce(0, +) / Float(shares.count)
    // 4 percent in the middle. The waves add at most 2.5 + 63 × 4.5 / 64.
    #expect(abs(mean - 0.05) < 0.015)
    #expect(shares.allSatisfy { (0...0.11).contains($0) } && shares.contains { $0 > 0.09 } && shares.contains(0))
}

@Test func lighterFlameJumpsThirtyTimesPerSecond() {
    var flame = LighterFlame()
    var random = CombatRandom(seed: 1514)
    var changes = 0
    var places = Set<Float>()
    for _ in 0..<120 {
        let last = flame
        flame.update(raw: 4096 / 120 + 1, random: &random)
        if flame.offset != last.offset || flame.corners != last.corners { changes += 1 }
        places.insert(flame.offset.x)
        #expect((0.375...0.625).contains(flame.shade))
        #expect(simd_distance(flame.offset, [1, -7, 33]) < 4)
        #expect(flame.corners[0].x < 0 && flame.corners[0].y > 0 && flame.corners[3].x > 0 && flame.corners[3].y < 0)
    }
    #expect((29...31).contains(changes) && places.count > 3)
}

// The end of the bone update in player_control.c turns the right arm and shows HandMelee.
@Test(.needsDisc)
func lighterRaisesTheRightArm() throws {
    let library = try TestDisc.library()
    let hero = try library.model("HERO")
    let track = try #require(try TestDisc.map(.opening).opening)
    let idle = PoseSample(frame: HeroStance.frames.lowerBound)
    let empty = hero.pose(sample: idle, stabilizeIdle: true, story: track.heroKeys)
    let raised = hero.pose(sample: idle, stabilizeIdle: true, story: track.heroKeys, raisesLighter: true)

    #expect(empty.variants == [17, 19] && raised.variants == [17, 20])
    #expect(hero.hands.keys.sorted() == Array(17...22), "Every hand that a pose names has a mesh")
    let running = hero.pose(sample: idle, stabilizeIdle: true, story: track.heroKeys, running: true)
    #expect(running.variants == [18, 20])
    let hand = 10
    for joint in empty.joints.indices where !(8...10).contains(joint) {
        #expect(empty.joints[joint] == raised.joints[joint], "Joint \(joint)")
    }
    let rise = raised.joints[hand].columns.3 - empty.joints[hand].columns.3
    #expect(rise.y > 0.15, "\(rise)")

    // The last key of the scene holds the hand in nearly the same place.
    let scripted = hero.pose(
        sample: PoseSample(frame: OpeningTrack.lighterFrames.upperBound), stabilizeIdle: true, story: track.heroKeys)
    #expect(simd_distance(scripted.joints[hand].columns.3, raised.joints[hand].columns.3) < 0.35)
}
