import Foundation
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

@Test(.enabled(if: ProcessInfo.processInfo.environment["SH_DISC"] != nil))
func combatCrashSite() throws {
    let path = try #require(ProcessInfo.processInfo.environment["SH_DISC"])
    let disc = try Library(url: URL(fileURLWithPath: path))
    let map = try disc.map(.opening, loadStory: false)
    #expect(map.media == nil && map.cheryl == nil)
    // PAL BG/THRFF03.IPD. Column 15, rows 11–14. Cylinder 2
    // (shape 88) is centred at (-2427,37514) with radius 38.
    // Edge 15 runs from (-2560,37120) to (-2303,37121) at Y -38.
    let street = CombatTrace(bodies: [], collision: TownCollision(map: map))
    for height in [38, 39, 256] {
        let from = SIMD3<Float>(-2427, Float(height), -36500) / 256
        let hit = try #require(street.contact(from: from, along: [0, 0, -8]))
        let distance = height == 38 ? 620 : 976
        #expect(hit.object == .street(chunk: 4, shape: height == 38 ? 15 : 88))
        #expect(hit.distance == distance)
        #expect(hit.point * 256 == SIMD3<Float>(-2427, Float(height), -36500 - Float(distance)))
    }
    let reverse = try #require(street.contact(from: SIMD3<Float>(-2427, 256, -38500) / 256, along: [0, 0, 8]))
    #expect(reverse.object == .street(chunk: 4, shape: 88))
    #expect(reverse.distance == 948)
    #expect(reverse.point * 256 == [-2427, 256, -37552])
    let world = try World(map: map, combatAssets: CombatAssets(disc))
    try checkStreetCamera(world, map: map)
    checkStreetReserve(world)
    checkStreetBarrier(map)
    checkStreetSteps(world)
    checkStreetGait(world)
    checkStreetRunRelease(world)
    checkCombatRestart(world)
    try checkStreetExchange(world)
    checkStreetRetreat(world)
}

private func checkCombatRestart(_ original: World) {
    var world = original
    world.setUnlimitedAmmunition(false)
    for (mode, seed) in [(CombatDifficulty.easy, UInt32(3052196542)), (.hard, 2817757344), (.normal, 2817757344)] {
        var settings = CombatRules(difficulty: mode, laterTown: mode != .normal)
        settings.extraAutoAiming = mode == .normal
        world.reset(combatRules: settings)
        #expect(world.combat?.status.rules == settings)
        #expect(world.combat?.injury.difficulty == mode)
        #expect(world.combat?.random.seed == seed)
        world.combatKey(.aim, down: true)
        world.advance(seconds: 0.3, controls: [], running: false)
        world.reset()
        #expect(world.combat?.status.rules == settings)
        #expect(world.combat?.status.reserve == 15)
        #expect(world.combat?.aimRules.extraAutoAiming == settings.extraAutoAiming)
        #expect(world.combat?.random.seed == seed)
        #expect(world.combat?.phase == .lowered)
        #expect(world.combat?.dogs.map { $0.healthQ12 } == (mode == .easy ? [887122, 875490] : [887122, 883446]))
    }
}

private func checkStreetReserve(_ world: World) {
    var limited = world
    limited.setUnlimitedAmmunition(false)
    #expect(limited.combat?.status.reserve == 15)
    limited.combatKey(.select(.shotgun), down: true)
    limited.advance(seconds: 1.0 / 60, controls: [], running: false)
    #expect(limited.combat?.status.reserve == 6)
    limited.reset()
    #expect(limited.combat?.status.reserve == 15)
    limited.setUnlimitedAmmunition(true)
    #expect(limited.combat?.status.reserve == nil && limited.combat?.status.unlimited == true)
}

private func checkStreetBarrier(_ map: MapScene) {
    // Keep the PAL street floor, insert a short transverse barrier
    // and check the whole route, including the first legal windup.
    let fence = StreetBarrier(start: [-6.25, -148], end: [-4.75, -148], radius: 0.1, height: 2)
    let arena = TownCollision(
        map: MapScene(
            opening: nil, media: nil, cheryl: nil, cameraZones: [],
            barriers: [fence], foliage: nil, location: .opening,
            batches: map.batches, instances: 0))
    let goal: SIMD3<Float> = [-5.5, 0, -151]
    var decisions = CombatRandom()
    var dog = Groaner([-5.5, -146], collision: arena, stats: GroanerStats(healthQ12: 210 * 4096, speedQ12: 3276))
    var time = NativeSteps()
    var passedEnd = false
    for _ in 0..<1200 {
        dog.advance(time.next(), towards: goal, awake: true, canAttack: true, collision: arena, random: &decisions)
        if abs(dog.position.z + 148) < 0.1 {
            #expect(abs(dog.position.x + 5.5) > 0.85)
            passedEnd = true
        }
        if dog.attacking {
            #expect(!arena.obstructed(from: dog.position, to: goal))
            break
        }
    }
    #expect(passedEnd && dog.attacking)
}

private func checkStreetSteps(_ world: World) {
    var steps = world
    var contacts = [Int]()
    for _ in 0..<125 {
        steps.advance(seconds: 1.0 / 120, controls: [.forward], running: false)
        if let step = steps.combat?.spatial.first(where: { $0.cue == .concrete }) {
            contacts.append(steps.visiblePlayer?.locomotion?.contact.key ?? -1)
            #expect(step.volume == 0.25)
            #expect((0...31).contains(Int(steps.combat?.noise ?? 255)))
        }
    }
    #expect(contacts == [6, 18])
    var run = world
    var runContacts = [Int]()
    for _ in 0..<80 {
        run.advance(seconds: 1.0 / 120, controls: [.forward], running: true)
        if let step = run.combat?.spatial.first(where: { $0.cue == .concrete }) {
            runContacts.append(run.visiblePlayer?.locomotion?.contact.key ?? -1)
            #expect(step.volume == 0.5 && step.fine >= 161)
            #expect((96...159).contains(Int(run.combat?.noise ?? 0)))
        }
    }
    #expect(runContacts == [31, 41])
}

private func checkStreetRunRelease(_ initial: World) {
    var world = initial
    world.combatKey(.select(.blaster), down: true)
    for _ in 0..<20 { world.advance(seconds: 1.0 / 60, controls: [.forward], running: true) }
    #expect(world.visiblePlayer?.action == .run)
    for _ in 0..<60 { world.advance(seconds: 1.0 / 60, controls: [], running: true) }
    #expect(world.visiblePlayer?.speed == 0 && world.visiblePlayer?.action == .idle)
    #expect(world.visiblePlayer?.locomotion?.motion == .idle)
}

private func checkStreetGait(_ world: World) {
    var walking = world
    for _ in 0..<12 { walking.advance(seconds: 1.0 / 60, controls: [.forward], running: false) }
    #expect(walking.visiblePlayer?.action == .walk && walking.combat?.overlay == nil)
    // With Shift from update 25, walk first reaches key 10 on 54.
    // The following update links to run at 36. Controller input for
    // aiming is masked through update 67 (alpha 4090 on 66).
    for _ in 25...54 { walking.advance(seconds: 1.0 / 120, controls: [.forward], running: true) }
    #expect(walking.visiblePlayer?.action == .walk && walking.visiblePlayer?.locomotion?.key == 10)
    walking.advance(seconds: 1.0 / 120, controls: [.forward], running: true)
    #expect(walking.visiblePlayer?.action == .run && walking.combat?.overlay == nil)
    walking.combatKey(.aim, down: true)
    #expect(walking.visiblePlayer?.changingGait == true)
    for tick in 56...67 {
        walking.advance(seconds: 1.0 / 120, controls: [.forward], running: true)
        #expect(walking.combat?.overlay == nil)
        if tick == 66 { #expect(walking.visiblePlayer?.locomotion?.alpha == 4090) }
    }
    #expect(walking.visiblePlayer?.changingGait == false && walking.visiblePlayer?.locomotion?.key == 36)
    for tick in 68...99 {
        walking.advance(seconds: 1.0 / 120, controls: [.forward], running: false)
        #expect(walking.combat?.overlay == nil)
        if tick == 88 { #expect(walking.visiblePlayer?.locomotion?.gaitKey == 20) }
    }
    #expect(walking.visiblePlayer?.locomotion?.key == 20)
    walking.advance(seconds: 1.0 / 120, controls: [.forward], running: false)
    #expect(walking.combat?.phase == .raising && walking.combat?.overlay == nil)
    walking.advance(seconds: 1.0 / 120, controls: [.forward], running: false)
    #expect(walking.combat?.overlay?.next == 570)
}

private func checkStreetExchange(_ initial: World) throws {
    var world = initial
    let spawn = world.visiblePlayer?.position
    #expect(world.blackOpacity == 0 && !world.inCutscene && world.cheryl == nil)
    let initialHealth = try #require(world.combat?.dogs.map { $0.healthQ12 })
    var slowDisplay = world
    var fastDisplay = world
    func play(_ world: inout World, hz: Int) -> [CombatSound] {
        world.combatKey(.attack, down: true)
        var cues: [CombatSound] = []
        for _ in 0..<(hz * 15) {
            world.advance(seconds: 1.0 / Double(hz), controls: [], running: false)
            cues += world.combat?.sounds ?? []
        }
        return cues
    }
    let at30 = play(&slowDisplay, hz: 30)
    let at120 = play(&fastDisplay, hz: 120)
    world.combatKey(.attack, down: true)
    var at60: [CombatSound] = []
    var interrupted = false
    for _ in 0..<900 {
        world.advance(seconds: 1.0 / 60, controls: [], running: false)
        at60 += world.combat?.sounds ?? []
        if let combat = world.combat, combat.reacting {
            interrupted = true
            #expect(combat.overlay == nil && combat.target == nil)
        }
    }
    #expect(interrupted)
    #expect(at30 == at60 && at60 == at120)
    #expect(fastDisplay.combat?.status == world.combat?.status)
    #expect(fastDisplay.combat?.dogs.map { $0.position } == world.combat?.dogs.map { $0.position })
    #expect(world.combat?.effects.stains.isEmpty == false)
    #expect(world.combat?.effects.stains == slowDisplay.combat?.effects.stains)
    // A long exchange is an integration check. Which side of Harry a
    // dog ends up on depends on the evolving motion and the AI draws.
    let stationary = try #require(world.combat)
    #expect((1..<100).contains(stationary.hp))
    #expect(stationary.dogs.indices.contains { stationary.dogs[$0].healthQ12 < initialHealth[$0] })
    #expect(stationary.dogs.map { $0.healthQ12 } == fastDisplay.combat?.dogs.map { $0.healthQ12 })
    #expect(stationary.dogs.map { $0.healthQ12 } == slowDisplay.combat?.dogs.map { $0.healthQ12 })

    #expect(world.combat?.status == slowDisplay.combat?.status)
    #expect(world.combat?.upper == slowDisplay.combat?.upper)
    #expect(world.combat?.dogs.map { $0.position } == slowDisplay.combat?.dogs.map { $0.position })
    world.reset()
    #expect(world.combat?.status.enemies == 2 && world.combat?.status.rounds == 15)
    #expect(world.visiblePlayer?.position == spawn)
    #expect(world.combat?.effects.stains.isEmpty == true)
    for _ in 0..<300 {
        world.advance(seconds: 1.0 / 60, controls: [.forward], running: true)
        #expect(!world.inCutscene && world.cheryl == nil)
    }
    let player = try #require(world.visiblePlayer)
    #expect(player.position.z > -144)
    #expect(world.combat?.status.rounds == 15)
}

private func checkStreetRetreat(_ world: World) {
    // Retreat under fire for two seconds, then close on the second
    // slot. The shotgun has a 12 m reach even if the lock lasts longer.
    var retreat = world
    retreat.reset()
    retreat.combatKey(.select(.shotgun), down: true)
    retreat.combatKey(.aim, down: true)
    for _ in 0..<60 { retreat.advance(seconds: 1.0 / 60, controls: [], running: false) }
    retreat.combatKey(.attack, down: true)
    var reloaded = false, reacquired = false
    for tick in 0..<840 {
        // Advance on the last enemy after reloading. Back away
        // once within four metres, as on the first approach.
        var movement: Set<Control> = []
        if tick < 120 {
            movement = [.backward]
        } else if let c = retreat.combat, !c.status.reloading,
            let h = retreat.visiblePlayer, let dog = c.dogs.first(where: { $0.hp > 0 })
        {
            movement = simd_distance(h.groundPosition, dog.point) < 4 ? [.backward] : [.forward]
        }
        retreat.advance(seconds: 1.0 / 60, controls: movement, running: false)
        if retreat.combat?.status.reloading == true { reloaded = true }
        if reloaded && retreat.combat?.target == 1 { reacquired = true }
    }
    #expect(reloaded && reacquired)
    #expect(retreat.combat?.status.enemies == 0)
    #expect((retreat.combat?.hp ?? 0) > 0)
}

// World integration. Match the camera before each player/NPC step, then
// repeat the same input at three display rates. Include release and reset.
private func checkStreetCamera(_ initial: World, map: MapScene) throws {
    // The solver and the mounted combat camera must receive the same
    // actor snapshot. Compare a second solver with no NPCs to prove
    // the encounter actually affects framing while F is held.
    var world = initial
    var expected = RoadCamera(zones: map.cameraZones)
    var empty = expected
    var previous = try #require(world.visiblePlayer)
    var subject = CameraSubject(previous)
    expected.update(subject, seconds: 0)
    empty.update(subject, seconds: 0)
    world.combatKey(.aim, down: true)
    var clock = EventClock(hz: 120)
    var tracker = CameraEnemy.Tracker()
    var diverged = false
    for _ in 0..<240 {
        let player = try #require(world.visiblePlayer)
        let dogs = try #require(world.combat?.dogs)
        subject = CameraSubject(player, turnRate: (player.yaw - previous.yaw).wrapped / (1.0 / 120))
        empty.update(subject, seconds: 1.0 / 120, farView: true)
        subject.enemy = tracker.update(
            center: subject.center, elapsed: clock.tick(), aimedAt: nil,
            count: dogs.count
        ) { i in
            .init(position: dogs[i].position, health: dogs[i].healthQ12, knockedDown: false)
        }
        expected.update(subject, seconds: 1.0 / 120, farView: true)
        world.advance(seconds: 1.0 / 120, controls: [.farView], running: false)
        #expect(world.camera.position == expected.pose.position)
        #expect(world.camera.yaw == expected.pose.yaw && world.camera.pitch == expected.pose.pitch)
        if abs(expected.pose.pitch - empty.pose.pitch) > 0.005 { diverged = true }
        previous = player
    }
    #expect(diverged)

    func replay(_ hz: Int) throws -> [SIMD3<Float>] {
        var world = initial
        world.combatKey(.aim, down: true)
        var samples = [SIMD3<Float>]()
        var nearest = Float.infinity
        let spawn = try #require(world.visiblePlayer?.groundPosition)
        for t in 0..<(hz * 3) {
            let input: Set<Control> = t < 2 * hz ? [.farView] : []
            world.advance(seconds: 1.0 / Double(hz), controls: input, running: false)
            if let dog = world.combat?.dogs.first {
                nearest = min(nearest, simd_distance(dog.point, spawn))
            }
            if (t + 1) % (hz / 10) == 0 {
                #expect(world.fieldOfView(gameplay: world.defaultFOV) == PALCamera.fov())
                samples.append(world.camera.position)
                samples.append([world.camera.yaw, world.camera.pitch, 0])
            }
        }
        #expect(nearest < 2)
        world.reset()
        #expect(world.camera.position == initial.camera.position)
        #expect(world.camera.yaw == initial.camera.yaw && world.camera.pitch == initial.camera.pitch)
        return samples
    }
    let at120 = try replay(120)
    let at60 = try replay(60)
    let at30 = try replay(30)
    #expect(at30 == at60 && at60 == at120)
}
