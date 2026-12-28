import SH1TestSupport
import SHCore
import Foundation
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

@Test(.needsDisc)
func openingPlayback() throws {
    let disc = try TestDisc.library()
    let map = try TestDisc.map(.opening)
    let track = try #require(map.opening)
    try checkOpeningTrack(track, disc: disc)
    var world = World(map: map)
    #expect(world.blackOpacity == 1 && world.cheryl == nil)
    let early = try checkEarlySkip(world)
    let first = try #require(world.visiblePlayer)
    let camera = world.camera
    try checkOpeningInput(&world, track: track)
    checkOpeningContacts(map, reference: world)

    // Continue the input test from its three-second checkpoint without
    // resetting the event clock. Only the skip paths play on copies.
    for _ in 0..<2160 {
        if world.opening == nil { break }
        #expect(world.cheryl == nil && world.footsteps.isEmpty)
        world.advance(seconds: 1 / 120, controls: [], running: false)
    }
    #expect(world.borderOpacity == 1 && world.cheryl?.sample.frame == 0)
    #expect(world.openingAmbience && world.events.flags == [1])
    #expect(world.opening == nil)
    let last = try #require(world.visiblePlayer)
    #expect(last.position == SIMD3<Float>(-1554, 0, -39157) / 256)
    #expect(last.position != early.walking)
    #expect(world.cheryl?.position == early.child)
    #expect(world.cheryl?.yaw == -1280 * Float.pi / 2048)
    #expect(last.action == .idle)
    #expect(world.fieldOfView(gameplay: 68) == 68)
    for _ in 0..<60 { world.advance(seconds: 1 / 60, controls: [.forward], running: false) }
    #expect(try #require(world.visiblePlayer).position.z > last.position.z + 1)
    world.reset()
    #expect(world.visiblePlayer?.position == first.position)
    #expect(world.cheryl == nil && !world.openingAmbience && world.blackOpacity == 1)
    #expect(world.camera.position == camera.position)
    world.controlHarry(false)
    #expect(world.visiblePlayer == nil && world.opening == nil)
    world.controlHarry(true)
    #expect(world.visiblePlayer?.position == last.position)

    // The broken jeep lies behind Harry, across the FF04/FF05 seam.
    for _ in 0..<460 { world.advance(seconds: 0.1, controls: [.backward], running: false) }
    #expect(try #require(world.visiblePlayer).position.z < -204)
}

private func checkOpeningTrack(_ track: OpeningTrack, disc: Library) throws {
    #expect(track.messages.map(\.duration) == [2.5, 1.5, 2, 3, 3, 1.5, 2.8, 1.2, 1.8])
    #expect(track.messages.map(\.endsGroup) == [true, false, false, true, true, true, true, true, true])
    #expect(track.messages.allSatisfy { !$0.text.contains("{") && !$0.text.contains("\t") })
    #expect(track.messages[3].text.split(separator: "\n").count == 2)
    // Independent SLES-01514 OPEN.DMS read. Q8 base (-206, 0, 35950),
    // negate Y/Z after adding the signed offsets. Holds affect HERO only.
    let samples: [(Int, Int, SIMD3<Float>, SIMD3<Float>, Float)] = [
        (22, 39174, [-1626, 434, -39632], [-1562, 381, -39156], 207),
        (26, 39152, [-1708, 493, -39499], [-1562, 397, -39127], 206),
        (72, 39157, [-1343, 276, -38401], [-1645, 210, -39075], 153),
    ]
    var seen = Set<Int>()
    var scene = OpeningScene(track)
    var ticks = EventClock(hz: 120)
    var pages: [String] = []
    for _ in 0..<2520 {
        let delta = ticks.tick()
        let previous = scene.subtitle
        let effect = scene.tick(raw: delta, effective: delta, skip: false)
        for (frame, z, eye, target, projection) in samples
        where scene.sequence.cursor == frame * 4096 && seen.insert(frame).inserted {
            #expect(scene.key.position == SIMD3<Float>(-1554, 0, -Float(z)) / 256)
            #expect(scene.camera.position == eye / 256)
            #expect(scene.key.target == target / 256)
            #expect(scene.key.projection == projection)
        }
        if let page = scene.subtitle, previous != page {
            pages.append(page)
            if pages.count == 5 { #expect(scene.holding) }
        }
        if effect == .exit(skipped: false) { break }
    }
    #expect(seen == [22, 26, 72])
    #expect(scene.sequence.finished && scene.subtitle == nil)
    #expect(pages == track.messages.prefix(5).map { $0.text })
    #expect(track.keys.count == 73)
    #expect(track.keys[36].position == track.keys[39].position)
    #expect(track.keys[63].position == track.keys[66].position)
    #expect(track.keys[36].eye != track.keys[39].eye)
    let hero = try disc.model("HERO")
    let search = hero.positions(sample: PoseSample(frame: 944), story: track.heroKeys)
    #expect(search != hero.positions(frame: 567))
    #expect(search != hero.positions(sample: PoseSample(frame: 952), story: track.heroKeys))
    #expect(search.allSatisfy { simd_length($0) < 400 })
}

private func checkEarlySkip(_ world: World) throws -> (walking: SIMD3<Float>, child: SIMD3<Float>?) {
    var early = world
    early.skipCutscene()
    early.advance(seconds: 1 / 120, controls: [], running: false)
    #expect(early.openingAmbience && early.blackOpacity == 1)
    early.advance(seconds: 1 / 120, controls: [], running: false)
    #expect(early.blackOpacity == Double(4095 - 3 * 34) / 4095)
    early.advance(seconds: 1 / 120, controls: [], running: false)
    #expect(early.opening?.sequence.steps.main == 4)
    let walking = try #require(early.visiblePlayer)
    early.skipCutscene()
    early.advance(seconds: 1 / 120, controls: [], running: false)
    #expect(early.visiblePlayer?.position == walking.position)
    #expect(early.visiblePlayer?.yaw == walking.yaw)
    #expect(early.visiblePlayer?.sample.frame == 503 && early.opening == nil)
    let npc = try #require(early.cheryl)
    #expect(npc.position.x == -29.5 && npc.position.z == -527155.0 / 4096)
    #expect(npc.sample.frame == 0 && early.blackOpacity > 0)
    #expect(early.borderOpacity == 1 && early.fieldOfView(gameplay: 68) == 68)
    for _ in 0..<60 { early.advance(seconds: 1 / 120, controls: [], running: false) }
    #expect(early.blackOpacity == 0 && early.borderOpacity == Double(4095 - 2048) / 4095)
    #expect(early.fieldOfView(gameplay: 68) == 68)
    for _ in 0..<60 { early.advance(seconds: 1 / 120, controls: [], running: false) }
    #expect(early.borderOpacity == 0)
    #expect(early.cheryl?.sample.frame == 5)
    return (walking.position, early.cheryl?.position)
}

private func checkOpeningInput(_ world: inout World, track: OpeningTrack) throws {
    let first = try #require(world.visiblePlayer)
    #expect(first.position == SIMD3<Float>(-1558, 0, -39546) / 256)
    #expect(world.camera.position == SIMD3<Float>(-1539, 207, -40297) / 256)
    let camera = world.camera
    world.lookStyle = .free
    world.look(horizontal: 1.1, vertical: 0.3)
    #expect(world.camera.yaw == camera.yaw)
    for _ in 0..<180 { world.advance(seconds: 1 / 60, controls: [.forward, .left], running: true) }
    let actor = try #require(world.visiblePlayer)
    #expect(actor.yaw == Float.pi)
    #expect(actor.sample.frame == 927)
    #expect(world.opening?.subtitle == track.messages[0].text)
    #expect(world.camera.position != camera.position)
    var skipped = world
    skipped.skipCutscene()
    skipped.advance(seconds: 1 / 120, controls: [], running: false)
    #expect(skipped.opening == nil && skipped.subtitle == nil)
    #expect(skipped.visiblePlayer?.position == actor.position && skipped.visiblePlayer?.yaw == actor.yaw)
}

private func checkOpeningContacts(_ map: MapScene, reference: World) {
    for hz in [30, 60, 120] {
        var replay = World(map: map)
        var contacts = [Int]()
        for display in 1...(hz * 3) {
            replay.advance(seconds: 1 / Double(hz), controls: [], running: false)
            for step in replay.footsteps {
                #expect(step.walker == .harry(.concrete) && step.mix.isAudible)
                contacts.append(display)
            }
        }
        // Opening ticks 1–2 load. Ticks 3–5 blend. Read the pose before
        // ticking it, so contact n fires when 22 * elapsed >= n frames
        // at the start of the tick, for offsets 5, 17, 28 and 40.
        let stride = 120 / hz
        #expect(contacts == [34, 99, 159, 225].map { ($0 + stride - 1) / stride })
        #expect(replay.opening?.sequence.cursor == reference.opening?.sequence.cursor)
        #expect(replay.subtitle == reference.subtitle && replay.camera.position == reference.camera.position)
    }
    var interrupted = World(map: map)
    for _ in 0..<33 { interrupted.advance(seconds: 1 / 120, controls: [], running: false) }
    #expect(interrupted.visiblePlayer?.sample.frame == 6 && interrupted.footsteps.isEmpty)
    interrupted.skipCutscene()
    interrupted.advance(seconds: 1 / 120, controls: [], running: false)
    #expect(interrupted.footsteps.isEmpty && !interrupted.inCutscene)
    interrupted.reset()
    for _ in 0..<34 { interrupted.advance(seconds: 1 / 120, controls: [], running: false) }
    #expect(!interrupted.footsteps.isEmpty)
    interrupted.advance(seconds: 1 / 240, controls: [], running: false)
    #expect(interrupted.footsteps.isEmpty)
}

@Test(.needsDisc)
func openingChaseCamera() throws {
    var world = World(map: try TestDisc.map(.opening))
    world.finishForExploration()
    let eye = world.camera
    #expect(abs(world.defaultFOV - 53.130) < 0.001)
    #expect(simd_distance(eye.position, [-5.551, 2.5, -155.402]) < 0.002)
    #expect(abs(eye.yaw + 2.982) < 0.002)
    #expect(abs(eye.pitch - 0.378) < 0.002)
    for _ in 0..<120 { world.advance(seconds: 1 / 60, controls: [], running: false) }
    #expect(world.camera.position == eye.position)
    #expect(world.camera.pitch == eye.pitch)
    world.lookStyle = .free
    world.look(horizontal: 0.3, vertical: 0.12)
    #expect(abs(world.camera.yaw - eye.yaw + 0.3) < 0.001)
    world.reset()
    world.finishForExploration()
    #expect(world.camera.position == eye.position)
    #expect(world.camera.yaw == eye.yaw)
    var nearest: Float = .infinity
    var fastest: Float = 0
    for i in 0..<240 {
        let start = world.camera.position
        world.advance(seconds: 1 / 60, controls: i == 0 ? [.stepLeft, .stepRight] : [], running: false)
        let player = try #require(world.visiblePlayer)
        let delta = world.camera.position - player.position
        nearest = min(nearest, hypot(delta.x, delta.z))
        fastest = max(fastest, simd_distance(start, world.camera.position) * 60)
    }
    #expect(nearest > 1)
    #expect(fastest < 6.4)
    #expect(world.camera.position.z > eye.position.z)
}

@Test(.needsDisc)
func openingEventsAndRoutes() throws {
    let map = try TestDisc.map(.opening)
    let track = try #require(map.opening)
    let collision = TownCollision(map: map)
    let events = checkOpeningTriggers(track)
    try checkFootstepsRoutes(events, track: track, collision: collision)
    var world = World(map: map)
    world.finishForExploration()
    try checkCenterRoute(&world, track: track)
    let exit = try #require(world.visiblePlayer).position
    for _ in 0..<30 { world.advance(seconds: 1 / 60, controls: [.forward], running: false) }
    #expect(try #require(world.visiblePlayer).position.x < exit.x)
    #expect(!world.inCutscene && world.events.flags.isSuperset(of: [1, 2, 3, 4, 5]))
    world.reset()
    #expect(world.activeEvent?.callback == .wake && world.events.flags.isEmpty)
}

private func checkOpeningTriggers(_ track: OpeningTrack) -> EventDispatcher {
    // Independent SLES-01514 MAP0_S00 records at overlay + 0x1615c.
    let rows = track.events.prefix(7)
    #expect(rows.map(\.row) == Array(0...6))
    #expect(
        rows.map(\.target) == [
            .callback(.wake), .callback(.west), .callback(.center),
            .callback(.east), .callback(.east), .movie(16), .callback(.spotted),
        ])
    #expect(rows.map(\.transitionFlags) == [1, 1, 1, 1, 1, 0, 0])
    #expect(rows.map(\.requiredFlag) == [0, 0, 0, 0, 0, 2, 3])
    #expect(rows.map(\.completeFlag) == [1, 2, 2, 2, 2, 3, 4])
    var events = EventDispatcher(track.events)
    let selection = events.beginTick(at: .zero, yaw: 0)
    #expect(selection == nil && events.flags.isEmpty)
    let start = events.beginTick(at: .zero, yaw: 0)
    #expect(start?.callback == .wake && events.flags == [1])
    events.returnToGameplay(at: .zero, yaw: 0)
    #expect(events.next(at: [-6, -145.1], yaw: .pi, action: false) == nil)
    #expect(events.next(at: [-8, -144], yaw: .pi, action: false)?.callback == .west)
    #expect(events.next(at: [16, -144], yaw: .pi, action: false)?.callback == .center)
    #expect(events.next(at: [29.8, -154], yaw: .pi / 2, action: false) == nil)
    #expect(events.next(at: [29.8, -154], yaw: -.pi / 2, action: true) == nil)
    #expect(events.next(at: [29.8, -154], yaw: .pi / 2, action: true)?.callback == .east)
    return events
}

private func checkFootstepsRoutes(_ events: EventDispatcher, track: OpeningTrack, collision: TownCollision) throws {
    for x: Float in [-10, -6, 21] {
        let point = SIMD2(x, -145)
        let event = try #require(events.next(at: point, yaw: .pi, action: false))
        let expected: MapEvent.Callback = x == -10 ? .west : x == -6 ? .center : .east
        #expect(event.callback == expected)
        var actor = TownPlayer(collision: collision, opening: track)
        actor.place(at: point, facing: .pi, collision: collision)
        var shot = try #require(FootstepsScene(callback: expected, track: track, player: actor))
        var skipped = actor
        shot.skip(player: &skipped, collision: collision)
        var soundCount = 0, speechTicks = 0
        var timer = EventClock(hz: 120)
        var finished = false
        for _ in 0..<2400 {
            finished = shot.advance(1.0 / 120, raw: timer.tick(), player: &actor, collision: collision)
            if shot.playStep { soundCount += 1 }
            if shot.subtitle == track.messages[5].text { speechTicks += 1 }
            if finished { break }
        }
        #expect(finished && soundCount >= 5)
        #expect(speechTicks == 180)
        #expect(actor.position == skipped.position)
        #expect(abs((actor.yaw - skipped.yaw).wrapped) < 0.001)
        #expect(actor.action == .idle)
        var completed = events
        _ = completed.beginTick(at: point, yaw: .pi)
        #expect(completed.current?.row == event.row && completed.flags == [1])
        let first = completed.beginTick(at: point, yaw: .pi)
        #expect(first?.callback == expected && completed.flags == [1, 2])
        completed.returnToGameplay(at: actor.groundPosition, yaw: actor.yaw)
        #expect(completed.current?.target == .movie(16))
        #expect(completed.next(at: [-10, -144], yaw: .pi, action: false)?.row == 5)
        #expect(completed.next(at: [20, -144], yaw: .pi, action: false)?.row == 5)
    }
}

private func checkCenterRoute(_ world: inout World, track: OpeningTrack) throws {
    for _ in 0..<240 {
        world.advance(seconds: 1 / 60, controls: [.forward], running: true)
        if world.inCutscene { break }
    }
    try #require(world.activeEvent?.callback == .center)
    let pos = try #require(world.visiblePlayer).position
    var skip = world
    skip.skipCutscene()
    var heard = false, spoke = false, ran = false
    var frames = Set<Int>(), cues = [Int](), pages = [String]()
    var sawWarp = false
    // Every tick counts: Cheryl runs off on the one after the last of the scene.
    for i in 0..<6000 {
        world.advance(seconds: 1 / 120, controls: [.backward, .left], running: false)
        if i == 240 {
            let resting = try #require(world.visiblePlayer)
            #expect(resting.speed == 0)
            #expect(resting.position.z > pos.z && resting.position.z < pos.z + 0.6)
        }
        if world.footsteps.contains(where: { $0.walker == .cheryl && $0.mix.isAudible }) { heard = true }
        if let page = world.subtitle, pages.last != page {
            pages.append(page)
            spoke = true
        }
        if let index = world.voiceCue { cues.append(index) }
        if let frame = world.movieFrame {
            if frames.isEmpty {
                var movieSkip = world
                movieSkip.skipCutscene()
                #expect(movieSkip.activeEvent?.callback == .spotted)
                #expect(movieSkip.events.flags == [1, 2, 3])
                movieSkip.reset()
                #expect(movieSkip.movieFrame == nil && movieSkip.events.flags.isEmpty)
            }
            frames.insert(frame)
            #expect(world.events.flags == [1, 2])
        }
        if world.activeEvent?.callback == .spotted && !sawWarp && world.subtitle != nil {
            #expect(world.events.flags == [1, 2, 3])
            #expect(simd_distance(world.camera.position, [-22, 2.4, -130.1]) < 0.001)
            sawWarp = true
        }
        if world.visiblePlayer?.action == .run { ran = true }
        if !world.inCutscene { break }
    }
    #expect(heard && spoke && ran && sawWarp)
    #expect(frames == Set(0..<119))
    #expect(cues == [0, 1, 2])
    #expect(pages == track.messages.suffix(4).map(\.text))
    try checkRouteExit(world)
    try checkRouteExit(skip)
    #expect(world.visiblePlayer?.position == skip.visiblePlayer?.position)
}

private func checkRouteExit(_ finished: World) throws {
    #expect(finished.events.flags.isSuperset(of: [1, 2, 3, 4]))
    #expect(!finished.inCutscene && finished.movieFrame == nil && finished.subtitle == nil)
    let child = try #require(finished.cheryl)
    let actor = try #require(finished.visiblePlayer)
    #expect(simd_distance(SIMD2(child.position.x, child.position.z), [-36, -119.5]) < 0.2)
    #expect(abs((child.yaw + 5 * .pi / 8).wrapped) < 0.001)
    #expect(simd_distance(actor.groundPosition, [-29, -125]) < 0.6)
    #expect(abs((actor.yaw + 3 * .pi / 4).wrapped) < 0.001)
}

// EUR ae9ba34, MapEvent_CutsceneCherylSpotted. Use a constant 1/128 s
// delta so both the 1.5 s gate and 2.5 s tween midpoint land on exact ticks.
@Test(.needsDisc)
func cherylCameraAndWait() throws {
    let map = try TestDisc.map(.opening)
    let track = try #require(map.opening)
    let collision = TownCollision(map: map)
    var actor = TownPlayer(collision: collision, opening: track)
    actor.place(at: [-17.5, -129.5], facing: -.pi / 2, collision: collision)
    var scene = CherylScene(track: track, cheryl: OpeningCheryl(collision: collision))
    var wait = 0, tween = 0
    var seen = Set<Int>()
    for _ in 0..<3840 {
        let step = scene.steps.main
        seen.insert(step)
        let done = scene.tick(raw: 32, seconds: 1 / 128, voices: nil, player: &actor, collision: collision)
        if step == 3 {
            wait += 32
            if wait == 6144 { #expect(scene.steps.main == 3) }
            if wait == 6176 { #expect(scene.steps.main == 4) }
        }
        if (4...6).contains(step) {
            tween += 32
            if tween == 10240 {
                // Half of (-4, -1.5, +4) in renderer space, within Q12 rounding.
                guard case .shot(let eye, _, false) = scene.command else {
                    Issue.record("The camera must keep moving")
                    break
                }
                #expect(simd_distance(eye, [-24, 1.65, -128.1]) < 0.001)
            }
        }
        // The road takes over with a cut, D_800DFAC2, and only once.
        if step >= 7 { #expect(scene.command == .release(cuts: step == 7)) }
        if done { break }
    }
    #expect(wait == 6176 && tween >= 10240)
    #expect(seen == Set(0...12))
}

/// Sampled from the decompiled Player_PathWaypointExecute with a 164/4096 tick
/// and the flat-ground RunForward / Turn / Reset displacement.
/// Tick 1 starts the run. Coordinates are in metres with PS1 Z negated.
/// With the exact trig and roots that the sample had, SHR agreed with it. These points come from the tables.
@Test(.needsDisc)
func footstepsSteering() throws {
    let map = try TestDisc.map(.opening)
    let track = try #require(map.opening)
    let collision = TownCollision(map: map)
    typealias Check = (tick: Int, point: SIMD2<Float>, body: Float, head: Float)
    let cases: [(MapEvent.Callback, Float, [Check])] = [
        (
            .west, -10,
            [
                (30, [-10.83179, -140.54956], 187.2070, -20.3906),
                (100, [-12.19995, -130.31787], 249.5215, 12.1289),
                (138, [-18.11548, -129.50903], 270, 0),
            ]
        ),
        (
            .center, -6,
            [
                (66, [-6.73706, -134.72437], 184.0430, 0),
                (70, [-6.83838, -134.09253], 194.0625, 19.8633),
                (100, [-9.90161, -130.55884], 252.3340, 9.4922),
                (148, [-17.48755, -129.51490], 268.6816, -28.1250),
                (149, [-17.57031, -129.51490], 270, 0),
            ]
        ),
        (
            .east, 21,
            [
                (50, [14.48852, -140.83472], 237.9199, 0),
                (145, [1.58032, -132.75635], 241.3477, 18.8086),
                (267, [-17.57398, -129.51465], 270, 0),
            ]
        ),
    ]
    for (callback, x, checks) in cases {
        var actor = TownPlayer(collision: collision)
        actor.place(at: [x, -145], facing: .pi, collision: collision)
        var scene = try #require(FootstepsScene(callback: callback, track: track, player: actor))
        var tick = 0, checked = 0
        var skipped: TownPlayer?
        for _ in 0..<500 {
            let from = actor.groundPosition
            let done = scene.advance(1.0 / 25, raw: 164, player: &actor, collision: collision)
            if actor.action == .run {
                #expect(actor.speed <= 4 && actor.travelHeading == actor.yaw)
                let displacement = actor.groundPosition - from
                #expect(abs((displacement.yaw - actor.yaw).wrapped) < 0.01)
            } else if tick == 0 {
                continue
            }
            tick += 1
            if let sample = checks.first(where: { $0.tick == tick }) {
                #expect(simd_distance(actor.groundPosition, sample.point) < 0.0002)
                #expect(abs((actor.yaw - sample.body * .pi / 180).wrapped) < 0.0001)
                #expect(abs(actor.headYaw - sample.head * .pi / 180) < 0.0001)
                checked += 1
                if skipped == nil {
                    var copy = actor
                    scene.skip(player: &copy, collision: collision)
                    skipped = copy
                }
            }
            if done { break }
        }
        #expect(checked == checks.count)
        #expect(actor.action == .idle && actor.headYaw == 0 && actor.speed == 0)
        #expect(actor.position == skipped?.position)
    }
}

/// EUR ae9ba34, game_sys_states.c lines 104–130, 541–598 and 805–814.
/// Each call to beginTick is one system dispatch, independent of display time.
@Suite struct EventDispatcherTests {
    private func row(
        _ index: Int, _ target: MapEvent.Target, requires: Int = 0,
        flag: Int, transition: Int = 0, button: Bool = false
    ) -> MapEvent {
        MapEvent(
            row: index, requiredFlag: requires, completeFlag: flag,
            transitionFlags: transition, target: target,
            trigger: button ? .box(center: .zero, radii: [1, 1]) : .tick,
            activation: button ? .button : .automatic)
    }

    @Test func entryFlagsAndReturnScan() {
        var events = EventDispatcher([
            row(0, .callback(.wake), flag: 1, transition: 2),
            row(1, .callback(.east), requires: 1, flag: 2, button: true),
            row(2, .movie(16), requires: 1, flag: 3, transition: 2),
            row(3, .callback(.spotted), requires: 3, flag: 4),
        ])
        let first = events.beginTick(at: .zero, yaw: 0)
        #expect(first == nil && events.current?.row == 0 && events.flags.isEmpty)
        let callback = events.beginTick(at: .zero, yaw: 0)
        #expect(callback?.row == 0 && events.flags == [1])
        events.requestAction()
        let repeatTick = events.beginTick(at: .zero, yaw: 0)
        #expect(repeatTick?.row == 0)
        events.returnToGameplay(at: .zero, yaw: 0)
        guard case let .selected(movie) = events.state else {
            Issue.record("A return scan must only select the next row")
            return
        }
        #expect(movie.row == 2 && events.flags == [1])
        let playback = events.beginTick(at: .zero, yaw: 0)
        #expect(playback?.target == .movie(16) && events.flags == [1])
        events.returnToGameplay(at: .zero, yaw: 0)
        #expect(events.current?.row == 3 && events.flags == [1, 3])
        let spotted = events.beginTick(at: .zero, yaw: 0)
        #expect(spotted?.row == 3 && !events.flags.contains(4))
        events.setFlag(4)
        events.returnToGameplay(at: .zero, yaw: 0)
        #expect(events.current == nil && events.flags == [1, 3, 4])
    }

    @Test func zeroTransitionNeverAutoCompletes() {
        var events = EventDispatcher([row(0, .callback(.spotted), flag: 4)])
        _ = events.beginTick(at: .zero, yaw: 0)
        _ = events.beginTick(at: .zero, yaw: 0)
        events.returnToGameplay(at: .zero, yaw: 0)
        #expect(events.current?.row == 0 && events.flags.isEmpty)
    }

    @Test func buttonEdgesAreConsumedOnce() {
        var events = EventDispatcher([row(0, .callback(.east), flag: 2, transition: 1, button: true)])
        events.requestAction()
        _ = events.beginTick(at: .zero, yaw: 0, playerBusy: true)
        #expect(events.current == nil)
        events.requestAction()
        _ = events.beginTick(at: .zero, yaw: 0, worldLit: false)
        _ = events.beginTick(at: .zero, yaw: 0)
        #expect(events.current == nil)
        events.requestAction()
        _ = events.beginTick(at: [1, 1], yaw: 0)
        #expect(events.current?.row == 0 && events.flags.isEmpty)
        let committed = events.beginTick(at: [2, 2], yaw: 0)
        #expect(committed?.row == 0 && events.flags == [2])
    }

    // The first locked door is callback 0, which Event_Update lets through.
    @Test(arguments: [
        (MapEvent.Target.message(35), false), (.message(1), true), (.callback(.lockedDoor), true),
        (.callback(.east), false),
    ])
    func darknessHidesRemarks(target: MapEvent.Target, works: Bool) {
        var events = EventDispatcher([row(0, target, flag: 0, button: true)])
        events.requestAction()
        _ = events.beginTick(at: .zero, yaw: 0, worldLit: false)
        #expect((events.current != nil) == works)
    }
}

@Test(.needsDisc)
func openingDispatchBoundaries() throws {
    let map = try TestDisc.map(.opening)
    var world = World(map: map)
    let step = 1.0 / 120
    #expect(world.activeEvent?.row == 0 && world.events.flags.isEmpty)
    world.advance(seconds: step / 2, controls: [], running: false)
    #expect(world.events.flags.isEmpty)
    world.advance(seconds: step / 2, controls: [], running: false)
    #expect(world.events.flags == [1])
    world.finishForExploration()

    // Row 2 starts at renderer Z = −145 m. Entering the box during
    // Player_Update cannot retroactively select it in the same tick.
    for _ in 0..<480 {
        world.advance(seconds: step, controls: [.forward], running: true)
        if let position = world.visiblePlayer?.position, position.z >= -145 { break }
    }
    #expect(try #require(world.visiblePlayer).position.z >= -145)
    #expect(world.activeEvent == nil)
    world.advance(seconds: step, controls: [.forward], running: true)
    #expect(world.activeEvent?.row == 2 && world.events.flags == [1])
    var skipped = world
    skipped.skipCutscene()
    #expect(skipped.events.flags == [1, 2, 3, 4] && !skipped.inCutscene)
    world.advance(seconds: step, controls: [], running: false)
    #expect(world.activeEvent?.row == 2 && world.events.flags == [1, 2])
    world.reset()
    #expect(world.events.flags.isEmpty && world.activeEvent?.row == 0)
}

// EUR ae9ba34f, game.h and Event_WaitTimer. Integer Q12 deltas per callback.
@Test func eventStepCascade() {
    var steps = EventSteps()
    steps.mainData = 100
    steps.substepData = 10
    steps.increment(.command)
    #expect(steps.command == 1 && steps.substepData == 10)
    steps.wait(20, raw: 10, incrementSubstep: true)
    #expect(steps.substep == 0 && steps.substepData == 20)
    steps.wait(20, raw: 1, incrementSubstep: true)
    #expect(steps.substep == 1 && steps.mainData == 100 && steps.command == 0)
    steps.increment()
    #expect(steps.main == 1 && steps.substep == 0 && steps.mainData == 0)
    steps.reset()
    #expect(steps.main == -1)
    var clock = EventClock(hz: 120)
    #expect((0..<120).reduce(0) { n, _ in n + clock.tick() } == 4096)
}

// EUR ae9ba34f, MapEvent_CutsceneOpening, one invocation per row below.
// Synthetic queue and message completion, deliberately unequal Q12 clocks.
@Test func openingCallbackOrder() {
    var scene = OpeningSequence()
    func check(_ step: Int) {
        #expect(scene.steps.main == step)
        var copy = scene
        let effect = copy.tick(raw: 0, effective: 0, chunksReady: false, skip: true)
        #expect((effect == .exit(skipped: true)) == (3...12).contains(step))
        if (3...12).contains(step) {
            #expect(copy.finished && copy.cursor == nil && copy.steps.main == -1)
        }
    }
    func tick(_ raw: Int = 0, _ motion: Int = 0, done: Bool = false) {
        _ = scene.tick(raw: raw, effective: motion, chunksReady: true, messageFinished: done)
    }
    check(0)
    let start = scene.tick(raw: 34, effective: 34, chunksReady: false)
    #expect(start == .start)
    check(1)
    tick()
    check(2)
    let load = scene.tick(raw: 34, effective: 34, chunksReady: true)
    #expect(load == .loadCheryl && scene.cursor == 0)
    check(3)
    tick(0, 100)
    check(4)
    #expect(scene.animation == .walk && scene.cursor == 1000)
    tick(0, 10000)
    check(5)
    #expect(scene.cursor == 22 * 4096)
    tick(0, 100)
    check(6)
    #expect(scene.animation == .search && scene.cursor == 22 * 4096 + 800)
    tick(0, 1948)
    check(7)
    #expect(scene.messageID == 16 && scene.cursor == 26 * 4096)
    tick(4096, 4096)
    check(7)
    #expect(scene.cursor == 30 * 4096)
    tick(done: true)
    tick(3276)
    check(8)
    #expect(scene.cursor == 30 * 4096)
    tick(1)
    check(9)
    #expect(scene.messageID == 17)
    tick(0, 50000, done: true)
    check(10)
    #expect(scene.cursor == 72 * 4096)
    tick()
    tick(6144)
    check(11)
    tick(1)
    check(12)
    #expect(scene.messageID == 20)
    tick(done: true)
    tick(4096)
    check(13)
    tick(1)
    check(14)
    let end = scene.tick(raw: 34, effective: 34, chunksReady: true)
    #expect(end == .exit(skipped: false) && scene.finished && scene.cursor == nil)
}

// EUR ae9ba34f, sharedFunc_800CDAA8_0_s02, Player_FootstepSfxPlay,
// HARRY_BASE_ANIM_INFOS[4...5]. Neutral stick, one Q12 input per call.
@Test func harryWalkContacts() {
    var walk = HarryWalk()
    // 82 * 50 crosses the entry blend threshold, with no overshoot carried.
    let entry = walk.tick(effective: 82)
    #expect(!entry && walk.sample.frame == 1)
    var contacts = [Int]()
    // 1024 units advance 5.5 frames. Check both edges and wrap twice.
    for _ in 0..<9 {
        let before = walk.sample.frame
        if walk.tick(effective: 1024) { contacts.append(before) }
    }
    // The third contact is 1 + (6 × 5.5 mod 23) = 11.
    #expect(contacts == [6, 23, 11, 22])
}

@Test(.needsDisc)
func pursuitToGate() throws {
    let map = try TestDisc.map(.opening)
    var world = World(map: map)
    world.finishForExploration()
    for _ in 0..<480 {
        world.advance(seconds: 1 / 120, controls: [.forward], running: true)
        if world.inCutscene { break }
    }
    world.skipCutscene()
    try #require(world.spottedCheryl)
    // Turn back across the eastern boundary. The advice has no PAL timer.
    var back = world
    for _ in 0..<103 { back.advance(seconds: 1 / 120, controls: [.left], running: false) }
    for _ in 0..<480 {
        back.advance(seconds: 1 / 120, controls: [.forward], running: true)
        if back.subtitle != nil { break }
    }
    #expect(back.activeEvent?.row == 10)
    #expect(back.subtitle == map.opening?.redirectText && back.borderOpacity == 0)
    // The first press completes the text.
    back.interact()
    back.advance(seconds: 1 / 120, controls: [], running: false)
    #expect(back.subtitle != nil)
    back.interact()
    for _ in 0..<480 { back.advance(seconds: 1 / 120, controls: [], running: false) }
    #expect(!back.inCutscene && back.subtitle == nil && !back.events.flags.contains(12))
    var sound = 0
    var alleyRun = false
    var wentAroundCorner = false
    var rows = Set<Int>()
    // Input regression from the central approach, through the regular entry.
    // Keep advancing in the same direction down the alley after the cut.
    for i in 0..<4600 {
        world.advance(seconds: 1 / 120, controls: i < 28 ? [.right] : [.forward], running: i >= 28)
        if let row = world.activeEvent?.row, rows.insert(row).inserted {
            var skipped = world
            skipped.skipCutscene()
            #expect(!skipped.inCutscene && skipped.events.flags.isSuperset(of: [7, 8]))
            #expect(!skipped.events.flags.contains(9) && skipped.cheryl != nil)
        }
        if let cue = world.alleyCue {
            sound += 1
            // Half volume at a trim of -20, and half of that again for every 4 m past 6 m. A far camera takes a little
            // more.
            let distance = simd_distance(try #require(world.visiblePlayer).position, [-57, 1, -47])
            let level = 107 * 128 / 255 * pow(2, (6 - distance) / 4)
            let heard = Float(max(cue.left, cue.right))
            #expect(heard < level + 2 && heard > level * 0.7, "\(heard) of \(level) at \(distance) m")
        }
        if let child = world.cheryl {
            if world.events.flags.contains(7) && !world.events.flags.contains(9) && child.position.z > -100 {
                alleyRun = true
            }
            if world.events.flags.contains(10) && child.position.x > -60 { wentAroundCorner = true }
        }
        if let player = world.visiblePlayer, player.position.z > -47.2 { break }
    }
    #expect(rows == [12])
    #expect(alleyRun && wentAroundCorner)
    #expect(world.events.flags.isSuperset(of: [5, 6, 7, 8, 9, 10, 11, 12]))
    #expect(world.cheryl == nil && sound == 1 && !world.inCutscene)
    #expect(try #require(world.visiblePlayer).position.z > -47.2)
    for _ in 0..<69 { world.advance(seconds: 1 / 120, controls: [.left], running: false) }
    for _ in 0..<150 { world.advance(seconds: 1 / 120, controls: [.forward], running: true) }
    #expect(try #require(world.visiblePlayer).position.x > -59)
    #expect(world.camera.position == [-60.55, 0.51, -47.63])
    world.reset()
    #expect(world.events.flags.isEmpty && world.cheryl == nil && world.alleyCue == nil)
}

// PAL MAP0_S00, rows 7–14, points 10–17. Event_CollideObbCheck uses a
// four-metre unsigned depth, even for the 180 degree strip at Z=90.
@Test(.needsDisc)
func pursuitTriggersAndPaths() throws {
    let map = try TestDisc.map(.opening)
    let track = try #require(map.opening)
    let collision = TownCollision(map: map)
    let rows = track.events[7..<15]
    #expect(
        rows.map(\.target) == [
            .setFlag, .callback(.redirectSouth), .callback(.redirectEast),
            .callback(.redirectWest), .callback(.redirectDiagonal), .callback(.alley), .callback(.alley),
            .callback(.sideAlley),
        ])
    #expect(rows.map(\.requiredFlag) == [4, 12, 4, 4, 4, 0, 0, 0])
    #expect(rows.map(\.completeFlag) == [12, 13, 12, 12, 12, 7, 7, 7])
    #expect(rows.allSatisfy { $0.transitionFlags == 0 })
    var events = EventDispatcher(track.events)
    events.setFlag(1)
    events.setFlag(4)
    events.setFlag(2)
    events.setFlag(3)
    func row(_ point: SIMD2<Float>) -> Int? { events.next(at: point, yaw: 0, action: false)?.row }
    #expect(row([-62, -90.001]) == nil)
    #expect(row([-68, -90]) == 7 && row([-56, -86]) == 7)
    #expect(row([-62, -85.999]) == nil && row([-68.001, -87]) == nil)
    #expect(row([-55, -120]) == 12 && row([-56, -119]) == 13 && row([-56, -108]) == 14)
    #expect(row([-68, -115]) == 9 && row([-20, -120]) == 10 && row([-63, -127]) == 11)
    _ = events.beginTick(at: [-62, -90], yaw: 0)
    #expect(events.current == nil && events.flags.contains(12))
    #expect(row([-68, -115]) == nil)
    _ = events.beginTick(at: [-62, -101], yaw: 0)
    #expect(events.current?.row == 8)
    _ = events.beginTick(at: [-62, -101], yaw: 0)
    events.returnToGameplay(at: [-62, -101], yaw: 0)
    #expect(events.current == nil && !events.flags.contains(13))
    _ = events.beginTick(at: [-62, -102], yaw: 0)
    #expect(events.current == nil)
    _ = events.beginTick(at: [-62, -99], yaw: 0)
    _ = events.beginTick(at: [-62, -102], yaw: 0)
    #expect(events.current?.row == 8)

    let cases: [(MapEvent.Callback, SIMD2<Float>, SIMD2<Float>, Float)] = [
        (.redirectSouth, [-62, -101], [-62, -100], 180), (.redirectEast, [-68, -115], [-67, -115], 90),
        (.redirectWest, [-20, -120], [-21, -120], -90), (.redirectDiagonal, [-63, -127], [-62.3, -126.3], 135),
        (.alley, [-56, -126], [-62, -116], 180), (.alley, [-57, -116], [-62, -106], 180),
        (.sideAlley, [-57, -108], [-60.5, -108], -135),
    ]
    for (route, start, end, degrees) in cases {
        var scene = PursuitScene(route, prompt: track.redirectText)
        var player = TownPlayer(collision: collision)
        player.place(at: start, facing: -.pi / 2, collision: collision)
        var child: OpeningCheryl?
        var state = EventDispatcher([])
        var clock = EventClock(hz: 120)
        var done = false, prompts = 0
        for _ in 0..<1800 {
            if scene.subtitle == track.redirectText { prompts += 1 }
            done = scene.tick(
                raw: clock.tick(), confirm: prompts == 240, player: &player,
                child: &child, events: &state, collision: collision)
            if done { break }
        }
        #expect(done, "Route \(route)")
        #expect(simd_distance(player.groundPosition, end) < 0.6)
        #expect(abs((player.yaw - degrees * .pi / 180).wrapped) < 0.001)
        if scene.cinematic {
            #expect(state.flags == [7, 8] && prompts == 0)
            let z = route == .alley ? start.y + 19 : start.y + 9
            #expect(try #require(child).position.z == z)
        } else {
            #expect(state.flags.isEmpty && prompts == 240)
        }
    }
}

@Test func pursuitMath() throws {
    // func_800DC33C and func_800DC694. At exactly 1.8 m/s the ramp still applies.
    #expect(CherylPursuit.speed(0, projected: 7372, bonus: 3686, raw: 164) == 82)
    #expect(CherylPursuit.speed(0, projected: 7373, bonus: 3686, raw: 164) == 11059)
    #expect(CherylPursuit.speed(8000, projected: 0, bonus: 2457, raw: 164) == 7918)
    #expect(CherylPursuit.speed(0, projected: 16384, bonus: 2457, raw: 164) == 18841)
    let camera = CameraPose(position: [0, 1.5, 0], yaw: 0, pitch: 0)
    #expect(CherylPursuit.visible([0, 0, -12], from: camera, projection: 240))
    #expect(!CherylPursuit.visible([0, 0, 10], from: camera, projection: 240))
    #expect(!CherylPursuit.visible([11, 0, -12], from: camera, projection: 240))
}

/// func_800DCA30. The first shot moves on from the one of the entrance, and every return from another place cuts.
@Test func alleyChaseShots() {
    var chase = AlleyChaseCamera()
    let ahead = CameraCommand.shot(eye: [-62, 2, -112], target: [-62, 0.7, -105], cuts: false)
    #expect(chase.command(at: [-62, -110], yaw: .pi) == ahead)
    #expect(chase.command(at: [-62, -121], yaw: .pi) == .release(cuts: true))
    #expect(chase.command(at: [-62, -121], yaw: .pi) == .release(cuts: false))
    if case .shot(let eye, let target, true) = chase.command(at: [-56, -48], yaw: 0) {
        #expect(simd_distance(eye, [-61.5, 1.6, -54]) < 1 / 4096 && target == [-56, 0.7, -43])
    } else {
        Issue.record("The camera must cut in front of Harry")
    }
    let corner = SIMD3<Float>(-60.55, 0.51, -47.63), exit = SIMD3<Float>(-56.91, 1.26, -46.14)
    #expect(chase.command(at: [-56, -47], yaw: 0) == .shot(eye: corner, target: exit, cuts: true))
    #expect(chase.command(at: [-56, -47], yaw: 0) == .shot(eye: corner, target: exit, cuts: false))
}
