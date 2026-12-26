import SH1TestSupport
import Testing
import simd
@testable import SH1Assets
@testable import SH1Game

/// WorldEnv_Update and func_8003F838 at ae9ba34, compiled from C with the EUR rows 6 and 3 as the environments. The
/// flashlight goes on from full darkness and off again. A shot falls into one step of each half and into the last.
///
/// Every row holds: dark, spot, world, tint, level limit, fog, fog distance and lens flare.
@Test func combatNightLightFade() {
    let expected = [
        [1, 847, 1515, 1996, 3062, 4148, 255, 1, 57344, 0],
        [1, 1694, 1228, 2354, 3258, 4200, 255, 1, 57344, 0],
        [0, 1433, 1638, 2867, 3276, 4096, 80, 1, 163840, 0],
        [0, 3389, 654, 3072, 3649, 4304, 254, 1, 86464, 1120],
        [0, 4237, 367, 3430, 3845, 4356, 254, 1, 120368, 2424],
        [0, 5084, 80, 3789, 4040, 4408, 254, 1, 154272, 3728],
        [0, 5324, 0, 3891, 4096, 4423, 255, 0, 163840, 4096],
        [0, 5324, 0, 3891, 4096, 4423, 255, 0, 163840, 4096],
        [0, 6552, 0, 3891, 4096, 4423, 255, 0, 163840, 4096],
        [0, 4476, 286, 3531, 3900, 4370, 254, 1, 129936, 2792],
        [0, 3629, 573, 3173, 3704, 4318, 254, 1, 96032, 1488],
        [0, 2781, 860, 2814, 3509, 4266, 254, 1, 62128, 184],
        [1, 1934, 1147, 2455, 3313, 4214, 255, 1, 57344, 0],
        [1, 1086, 1434, 2097, 3117, 4162, 255, 1, 57344, 0],
        [1, 239, 1721, 1738, 2922, 4110, 255, 1, 57344, 0],
        [1, 0, 1802, 1638, 2867, 4096, 255, 1, 57344, 0],
        [1, 0, 1802, 1638, 2867, 4096, 255, 1, 57344, 0],
        [0, 1433, 1638, 2867, 3276, 4096, 80, 1, 163840, 0],
    ]
    #expect(lightTrace(updates: 9, delta: 163) == expected)

    // The same at 120 Hz, 34 updates each way.
    var check = Checksum()
    for value in lightTrace(updates: 34, delta: 34).joined() { check.mix(value) }
    #expect(check.value == 0x14617d1d)
}

/// A muzzle flash lasts one PAL frame. Between two polls of the enemies it goes on for several updates.
@Test func combatNightShotLastsOnePoll() {
    for shot in 0..<24 {
        var light = NightLight(), clock = NativeSteps()
        light.isOn = false
        for _ in 0..<60 { light.advance(clock.next(), flash: false) }
        #expect(light.enemyLight == .dark)

        var polls = 0, updates = 0
        for i in 0..<48 {
            let step = clock.next()
            light.advance(step, flash: i == shot)
            guard light.enemyLight == .lamp else { continue }

            updates += 1
            if step.control > 0 { polls += 1 }
        }

        #expect(polls == 1 && (1...5).contains(updates), "\(shot): \(polls) of \(updates)")
    }
}

/// The way out of the last room, where preset 9 goes over to 17: the fog has its color all the way and not only at its
/// end. The usual dark has none.
@Test(.needsDisc) func fogTakesItsColorOnTheWay() throws {
    let story = try #require(try TestDisc.map(.nowhere).story)
    let snowy = try #require(story.lights([9, 17])), dark = try #require(story.lights([6, 3]))
    #expect(snowy.off.fog == .zero && snowy.on.fog.min() > 0)

    var light = NightLight(isOn: false), clock = NativeSteps(), fogs = [SIMD3<Int>]()
    light.isOn = true
    while light.environment != .on, fogs.count < 600 {
        light.advance(clock.next(), flash: false)
        let preset = try #require(light.changed(to: snowy, lamp: nil).preset)
        fogs.append(preset.fog)
        #expect(light.changed(to: dark, lamp: nil).preset == nil)
    }
    #expect(zip(fogs, fogs.dropFirst()).allSatisfy { ($1 &- $0).min() >= 0 })
    #expect(fogs.contains { $0.min() > 0 && $0.max() < snowy.on.fog.min() } && fogs.last == snowy.on.fog)
}

/// The snow follows the switch, not the fade.
@Test func combatNightSnow() {
    var light = NightLight()
    #expect(light.snow == [48, 48, 48])
    light.isOn = false
    #expect(light.snow == [16, 16, 24] && light.environment == .on)
}

/// A look with a lamp of its own skips the fade. The enemies do not.
@Test func combatNightWithoutFade() {
    var light = NightLight()
    light.isOn = false
    light.advance(CombatStep(delta: 68, control: 0), flash: false)
    #expect(light.environment != .off && light.withoutFade.environment == .off && light.enemyLight == .lamp)
    light.isOn = true
    #expect(light.environment != .on && light.withoutFade.environment == .on)
}

/// func_8006FD90 with the arguments of Creeper_ControlIdle, Creeper_ControlWalkForward and Romper controls 1...4 at
/// ae9ba34, compiled from C: 32 directions and 201 distances up to 25 m in each light.
@Test func combatNightSight() {
    typealias Sight = RomperControl.Sight
    let cases: [(EnemyLight, [UInt32])] = [
        (.day, [0x038b0082, 0x87fa5024, 0xc36edf39, 0x45871b00]),
        (.lamp, [0x075bca01, 0x54b2ad00, 0x41598523, 0x53fead00]),
        (.dark, [0xe6cafee1, 0xe6cafee1, 0x468ea59f, 0x8d9152f0]),
    ]
    for (light, expected) in cases {
        let sights = [
            CreeperControl.sight(light, idle: true), CreeperControl.sight(light, idle: false), Sight.calm(light),
            Sight.alert(light),
        ]
        for (index, sight) in sights.enumerated() {
            var check = Checksum()
            for direction in 0..<32 {
                for step in 0...200 {
                    let turn = GroanerMovement.signed(-(direction * 128 + 5))
                    check.mix(sight.covers(distance: step * 512, turn: turn) ? 1 : 0)
                }
            }

            #expect(check.value == expected[index], "\(light) \(index)")
        }
    }
}

/// The button works by night while Harry lives. The aim, the enemies and the status follow the light.
@Test func combatFlashlightSwitch() {
    var range = RangeFixture(distance: 3)
    range.scene.toggleFlashlight()
    range.advance(1)
    #expect(range.scene.night == nil && range.scene.status.flashlight == nil && !range.scene.arms.rules.aim.dark)

    var rules = CombatRules()
    rules.time = .night
    range.scene = CombatScene(
        collision: range.collision, rig: RangeFixture.rig(), rules: rules, player: range.player)
    range.advance(1)
    #expect(range.scene.status.flashlight == true && !range.scene.arms.rules.aim.dark)

    range.scene.toggleFlashlight()
    range.advance(10)
    #expect(range.scene.status.flashlight == false && !range.scene.arms.rules.aim.dark)
    // Half of the fade takes an eighth of a second.
    range.advance(6)
    #expect(range.scene.night?.enemyLight == .dark && range.scene.arms.rules.aim.dark)

    range.scene.injury.contact(1000 * 4096, from: 0)
    _ = range.scene.injury.receive(heading: 0, changingGait: false)
    #expect(range.scene.injury.health < 0)
    range.scene.toggleFlashlight()
    #expect(range.scene.status.flashlight == false)
}

/// A shot in the dark lights the street for one poll, from the update after the flash.
@Test func combatShotLightsTheNight() throws {
    var range = RangeFixture(distance: 3)
    var rules = CombatRules()
    rules.time = .night
    range.scene = CombatScene(
        collision: range.collision, rig: RangeFixture.rig(), rules: rules, player: range.player)
    range.scene.toggleFlashlight()
    range.advance(60)
    range.scene.key(.aim, down: true)
    range.advance(60)
    range.scene.key(.attack, down: true)

    var lit = [Int](), fired: Int?
    for tick in 0..<120 {
        range.advance(1)
        if fired == nil, range.scene.effects.flash != nil { fired = tick }
        if range.scene.night?.environment == .shot { lit.append(tick) }
        if fired != nil { range.scene.key(.attack, down: false) }
    }
    let first = try #require(fired)
    #expect(lit.first == first + 1 && (1...5).contains(lit.count), "\(first): \(lit)")
}

/// Player_UpperBodyMainUpdate, AimStartTargetLock, player_control.c 3860–3932 at ae9ba34. The first update of the raise
/// looks for the target again, from the raised hand, and can lose it at the edge of its reach. The gun still comes up,
/// because the original starts the row of the lock before it looks. The edge is at 10 m by day and at 3 m in the dark.
@Test(arguments: [(TimeOfDay.day, Float(10.1)), (.night, 3.05)])
func combatRaiseLosesTheTarget(time: TimeOfDay, distance: Float) {
    var range = RangeFixture(distance: distance, second: [-60, -200])
    var rules = CombatRules()
    rules.time = time
    range.scene = CombatScene(
        collision: range.collision, rig: RangeFixture.rig(), rules: rules, player: range.player)
    range.scene.toggleFlashlight()
    range.advance(60)

    range.scene.key(.aim, down: true)
    range.advance(1)
    #expect(range.scene.arms.phase == .raising && range.scene.arms.aim.target != nil)
    range.advance(1)
    #expect(range.scene.arms.phase == .aiming && range.scene.arms.aim.target == nil)
    #expect(range.scene.arms.track?.row == .recover)

    range.advance(90)
    range.scene.key(.attack, down: true)
    range.advance(60)
    #expect(range.scene.arms.rounds == 14)
}

private func lightTrace(updates: Int, delta: Int) -> [[Int]] {
    let step = CombatStep(delta: delta, control: delta)
    var light = NightLight(), rows = [[Int]]()
    light.isOn = false
    for _ in 0..<60 { light.advance(step, flash: false) }

    for on in [true, false] {
        light.isOn = on
        for i in 0..<updates {
            light.advance(step, flash: i == updates - 1 || on && i == updates / 4)
            let now = light.environment
            rows.append([
                now.isDark ? 1 : 0, now.spot, now.world, now.tint.x, now.tint.y, now.tint.z, now.levelLimit,
                now.hasFog ? 1 : 0, now.fogDistance, now.flare,
            ])
        }
    }

    return rows
}

/// A scene takes the lamp from Harry and gives it back. The light around it stays the same.
@Test func combatNightLightMoves() throws {
    var light = NightLight(), clock = NativeSteps()
    for _ in 0..<60 { light.advance(clock.next(), flash: false) }
    let own = light.environment

    let moved = light.moved(to: (position: [1, 2, 3], direction: [0, 0, -1], intensity: 2048))
    let lamp = try #require(moved.lamp)
    #expect(lamp.position == [1, 2, 3] && lamp.direction == [0, 0, -1])
    #expect(moved.environment.world == own.world && moved.environment.tint == own.tint)

    let back = moved.moved(to: nil)
    #expect(back.lamp == nil && back.environment.spot == own.spot && back.environment.world == own.world)
}
