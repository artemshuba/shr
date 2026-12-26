import Foundation
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Independent wire examples. Keep these offsets and codes separate from the
/// production decoder so an incorrect layout cannot round-trip unnoticed.
private enum DemoFixture {
    enum Screen: UInt8 { case game = 11, map = 15 }

    static func state(frameCount: UInt32, inventorySlots: UInt8 = 0) -> Data {
        var bytes = Data(repeating: 0, count: 2048)
        func write<T: FixedWidthInteger>(_ value: T, at offset: Int) {
            withUnsafeBytes(of: value.littleEndian) { field in
                bytes.replaceSubrange(offset..<(offset + field.count), with: field)
            }
        }
        let cross: UInt16 = 1 << 14
        let square: UInt16 = 1 << 15
        write(cross, at: 0x06)  // Action binding
        write(square, at: 0x0c)  // Run binding
        write(UInt8(1), at: 0x23)  // Hold to aim
        write(UInt8(1), at: 0x2b)  // Reverse walk/run
        write(inventorySlots, at: 0x1ab)
        write(frameCount, at: 0x7f8)
        return bytes
    }

    static func frame(screen: Screen, interval: UInt8) -> Data {
        Data([
            0, 0x73,  // Connected analog controller
            0xef, 0xbf,  // Up + Cross, active low
            128, 128, 128, 128,  // Centered sticks
            screen.rawValue, interval, 0, 0,  // Screen, clock, reserved bytes
            0, 0, 0, 0xab,  // Little-endian seed
        ])
    }
}

@Test func demoReplayFormatAndClock() throws {
    let state = DemoFixture.state(frameCount: 2)
    let game = DemoFixture.frame(screen: .game, interval: 1)
    let map = DemoFixture.frame(screen: .map, interval: 4)
    let padding = Data(repeating: 0, count: 16)
    let recording = try DemoRecording(id: 1, state: state, playback: game + map + padding)
    #expect(recording.frames.count == 2)
    #expect(throws: DemoReplay.Invalid.self) { try DemoReplay(recording, records: 0...1) }
    var cursor = try DemoReplay(recording)
    var inputs = [DemoReplay.Input]()
    try cursor.advance(ticks120: 1, screen: { .game }) { inputs.append($0) }
    #expect(inputs.isEmpty)
    let mismatch = DemoReplay.Mismatch(demo: 1, record: 2, expected: .paperMap, actual: .game)
    #expect(throws: mismatch) {
        try cursor.advance(ticks120: 9, screen: { .game }) { inputs.append($0) }
    }
    try #require(inputs.count == 1)
    #expect(inputs[0].step.delta == 68 && inputs[0].step.gravityQ12 == 668)
    #expect(inputs[0].controls == [.forward] && inputs[0].action && inputs[0].running)
    #expect(inputs[0].seed == 0xab000000)
    try cursor.advance(ticks120: 0, screen: { .paperMap }) { inputs.append($0) }
    #expect(cursor.finished)
    try #require(inputs.count == 2)
    #expect(inputs[1].step.delta == 273 && inputs[1].step.gravityQ12 == 2675)
    try cursor.advance(ticks120: 10, screen: { .game }) { _ in Issue.record("Read past PLAY end") }
}

/// Demo_Update: a record waits while the picture is black or goes there, which it learns one update late. What passes
/// meanwhile has the shortest length and random numbers of its own.
@Test func demoWaitsForThePicture() throws {
    let state = DemoFixture.state(frameCount: 4), frame = DemoFixture.frame(screen: .game, interval: 4)
    let map = DemoFixture.frame(screen: .map, interval: 3)
    var demo = DemoPlayback(try DemoRecording(id: 1, state: state, playback: frame + frame + map + frame))
    let start = demo.seed

    // An update stays for its four blanks of 1/50 s.
    var goesOn = demo.advance(on: .game, holds: false)
    #expect(goesOn && demo.record == 1 && demo.seed == 0xab000000 && !demo.admitsEnemies)
    demo.wait(0.07)
    goesOn = demo.advance(on: .game, holds: true)
    #expect(!goesOn && demo.record == 1)

    demo.wait(0.02)
    goesOn = demo.advance(on: .game, holds: true)
    #expect(goesOn && demo.record == 2 && demo.input != nil)
    let last = demo.seed
    for count in 1...3 {
        demo.wait(0.1)
        goesOn = demo.advance(on: .game, holds: true)
        #expect(goesOn && demo.record == 2 && demo.input == nil && demo.admitsEnemies)
        #expect(demo.seed == last &+ UInt32(count) &* 0x3c6ef35f)
        #expect(demo.step.delta == CombatStep(demoInterval: 1).delta)
    }

    // The next map has its picture back at once. A record for another screen leaves the buttons out.
    demo.arrive()
    goesOn = demo.advance(on: .game, holds: false)
    #expect(goesOn && demo.record == 3 && demo.input == nil && !demo.isOver)
    demo.wait(1)
    goesOn = demo.advance(on: .game, holds: false)
    let isLate = demo.advance(on: .game, holds: false)
    #expect(goesOn && demo.isOver && !isLate && start != last)
}

@Test func demoReplayRejectsInvalidRecords() {
    let state = DemoFixture.state(frameCount: 1)
    let frame = DemoFixture.frame(screen: .game, interval: 1)
    let missingInterval = DemoFixture.frame(screen: .game, interval: 0)
    let overflow = DemoFixture.state(frameCount: 1, inventorySlots: 41)
    #expect(throws: FormatError.self) { try DemoRecording(id: 1, state: state, playback: missingInterval) }
    #expect(throws: FormatError.self) { try DemoRecording(id: 1, state: overflow, playback: frame) }
    #expect(throws: FormatError.self) { try DemoRecording(id: 1, state: state, playback: frame.dropLast()) }
    #expect(throws: FormatError.self) { try DemoRecording(id: 1, state: state.dropLast(), playback: frame) }
}

// Independently read from the PAL files. The last PLAY slot can be unused.
@Test(.needsDisc)
func demoReplayDiscCatalogue() throws {
    let disc = try TestDisc.library()
    let counts = [2048, 1535, 1535, 1535, 2048, 2048, 1407, 1407, 1407, 2047, 2047, 2047, 1535, 1535, 2048, 2048]
    let intervals = [5701, 4544, 5387, 5170, 5752, 5731, 4173, 5001, 4687, 6097, 7667, 6462, 4559, 5635, 5701, 5905]
    for id in counts.indices {
        let demo = try disc.demoRecording(id)
        #expect(demo.frames.count == counts[id], "Demo \(id)")
        #expect(demo.frames.reduce(0) { $0 + $1.interval } == intervals[id], "Demo \(id)")
        #expect(demo.map == [4: 4, 5: 5, 11: 4, 15: 3][id, default: 10])
        #expect(demo.healthQ12 == 100 * 4096)
        #expect(demo.inventory[demo.equippedItem] != nil)
        #expect(demo.equippedItem.id == [2: 128, 4: 129, 7: 128, 10: 128, 11: 129, 13: 128][id, default: 160])
        #expect(demo.frames.allSatisfy { $0.expected == .game || id == 5 })
        for (index, frame) in demo.frames.enumerated() {
            _ = try DemoReplay.Input(index + 1, frame, demo.bindings)
        }
        if id == 15 {
            #expect(demo.bindings.run.rawValue == 0x8000 && demo.bindings.action.rawValue == 0x4000)
        }
    }
}

@Test(.needsDisc)
func demoReplayMapBoundaries() throws {
    let demo = try TestDisc.library().demoRecording(5)
    let frames = demo.frames
    let changes = frames.indices.dropFirst().filter { frames[$0].expected != frames[$0 - 1].expected }
    #expect(changes.map { $0 + 1 } == [779, 1037, 1974])
    #expect(changes.map { frames[$0].expected } == [.paperMap, .game, .paperMap])
    for n in [777, 778, 1972, 1973] {
        let input = try DemoReplay.Input(n, frames[n - 1], demo.bindings)
        #expect(input.map)
    }
    #expect(frames[1035].buttons.rawValue == 0x4000)
    // A gameplay-only host must stop before feeding the first map record.
    var cursor = try DemoReplay(demo)
    var last = 0
    #expect(throws: DemoReplay.Mismatch(demo: 5, record: 779, expected: .paperMap, actual: .game)) {
        try cursor.advance(ticks120: 12000, screen: { .game }) { last = $0.record }
    }
    #expect(last == 778)
}

private struct DemoSample: Equatable {
    let record: Int
    let position: SIMD3<Float>
    let yaw, speed: Float
    let action: TownPlayer.Action
    let legs, torso, legTime: Int?
    let phase: WeaponPhase
    let status: CombatStatus
    let sounds: [CombatSound]
    let target, enemyHealth, flashRoll: Int?
    let enemyPosition: SIMD3<Float>?
    let seed: UInt32
}

/// Extract input only. These tests deliberately use a fresh street
/// instead of pretending to have simulated the preceding rooms and NPCs.
private func demoSamples(
    _ demo: DemoRecording, rig: CombatRig, records: ClosedRange<Int>,
    ticks: Int, spawns: [SIMD2<Float>]
) throws -> [DemoSample] {
    let street = try combatStreet()
    var player = TownPlayer(collision: street)
    player.place(at: .zero, facing: 0, collision: street)
    var scene = CombatScene(
        collision: street, rig: rig, spawns: spawns,
        random: CombatRandom(seed: demo.initialSeed), player: player)
    let weapons: [DemoRecording.Item: Weapon] = [.knife: .knife, .pipe: .pipe, .handgun: .handgun]
    let weapon = try #require(weapons[demo.equippedItem])
    let loaded = try #require(demo.inventory[.handgun])
    try #require(loaded <= Weapon.handgun.capacity)
    scene.ammunition = CombatAmmunition(
        unlimited: false,
        inventory: [
            .handgun: .init(loaded: loaded, reserve: demo.inventory[.handgunAmmo, default: 0])
        ])
    scene.key(.select(weapon), down: true)
    var result = [DemoSample]()
    var cursor = try DemoReplay(demo, records: records)
    let duration = demo.frames[(records.lowerBound - 1)..<records.upperBound].reduce(0) { $0 + 2 * $1.interval }
    for elapsed in stride(from: 0, to: duration, by: ticks) {
        try #require(!cursor.finished, "Early PLAY end at \(elapsed) of \(duration) ticks")
        try cursor.advance(ticks120: ticks, screen: { .game }) { input in
            scene.clearSounds()
            scene.key(.aim, down: input.aiming)
            scene.key(.attack, down: input.action)
            scene.tick(
                input.step, player: &player, controls: input.controls, running: input.running,
                collision: street, demoSeed: input.seed)
            result.append(
                DemoSample(
                    record: input.record, position: player.position, yaw: player.yaw,
                    speed: player.speed, action: player.action, legs: player.motor?.legs.status,
                    torso: player.motor?.torso.status, legTime: player.motor?.legs.time,
                    phase: scene.phase, status: scene.status, sounds: scene.sounds,
                    target: scene.target, enemyHealth: scene.enemies.first?.healthQ12,
                    flashRoll: scene.effects.flash?.roll, enemyPosition: scene.enemies.first?.position,
                    seed: scene.random.seed))
        }
    }
    try #require(cursor.finished)
    return result
}

private func checkedExcerpt(
    _ demo: DemoRecording, _ rig: CombatRig,
    _ records: ClosedRange<Int>, spawns: [SIMD2<Float>] = []
) throws -> [DemoSample] {
    let slow = try demoSamples(demo, rig: rig, records: records, ticks: 4, spawns: spawns)
    let fast = try demoSamples(demo, rig: rig, records: records, ticks: 1, spawns: spawns)
    try #require(slow.map(\.record) == Array(records))
    try #require(fast.map(\.record) == Array(records))
    if let i = slow.indices.first(where: { slow[$0] != fast[$0] }) {
        #expect(slow[i] == fast[i], "Demo \(demo.id), first divergence at record \(slow[i].record)")
    }
    return slow
}

@Test(.needsDisc)
func demoReplayRunRelease() throws {
    let disc = try TestDisc.library()
    let demo = try disc.demoRecording(0)
    #expect(demo.room == 3 && demo.inventory[.handgun] == 9)
    #expect(demo.xQ12 == 0x1532c && demo.zQ12 == 0x387af && demo.heading == 0xbec)
    #expect(demo.bindings.run.rawValue == 0x6008)
    #expect(demo.frames[390].interval == 3 && demo.frames[390].seed == 0x4f6d)
    #expect(demo.frames[393...396].map(\.buttons.rawValue) == [0x4010, 0x4000, 0x4000, 0])
    let samples = try checkedExcerpt(demo, CombatRig(try TestDisc.combatAssets()), 367...418)
    let run = try #require(samples.first { $0.record == 394 })
    #expect(run.action == .run && run.speed > 0 && run.position.z < 0)
    let stop = try #require(samples.first { $0.record == 417 })
    #expect(stop.action == .idle && stop.speed == 0)
    #expect(stop.legs == 53 && stop.torso == 53)
    #expect(stop.seed == 0x1504)
    #expect(samples.suffix(4).allSatisfy { $0.position == stop.position && $0.speed == 0 })
}

@Test(.needsDisc)
func demoReplayWeapons() throws {
    let disc = try TestDisc.library()
    let rig = CombatRig(try TestDisc.combatAssets())
    let handgun = try disc.demoRecording(12)
    #expect(handgun.initialSeed == 9 && handgun.frames[163].seed == 0x7aa4f586)
    let shots = try checkedExcerpt(handgun, rig, 150...195)
    // Player_CombatAnimUpdate 4269–4281 and Items_AmmoReloadCompute.
    // The raise transfers five rounds before the single trigger press.
    #expect(shots.first?.status.rounds == 10 && shots.first?.status.reserve == 30)
    #expect(shots.contains { $0.status.rounds == 15 && $0.status.reserve == 25 })
    #expect(shots.last?.status.rounds == 14 && shots.last?.status.reserve == 25)
    #expect(shots.flatMap(\.sounds).filter { $0.sample == .attack(.handgun) }.count == 1)
    let fired = try #require(shots.first { $0.sounds.contains { $0.sample == .attack(.handgun) } })
    // Rng_Rand16. The first draw mirrors the flash and the second sets roll.
    let first = handgun.frames[fired.record - 1].seed &* 1664525 &+ 1013904223
    let second = first &* 1664525 &+ 1013904223
    #expect(fired.flashRoll == (Int(second >> 17) & 1023))

    let melee = try checkedExcerpt(disc.demoRecording(13), rig, 732...861)
    #expect(melee.last?.status.weapon == .knife)
    // Player_Controller 8642–8648. The fourth consecutive hold sets the
    // heavy bit. A two-poll tap with the pipe takes the other branch.
    #expect(melee.first { $0.phase.isSwing }?.phase == .heavy)
    #expect(melee.contains { $0.sounds.contains { $0.sample == .attack(.knife) } })
    #expect(!melee.contains { $0.flashRoll != nil })

    let pipe = try checkedExcerpt(disc.demoRecording(4), rig, 240...289)
    #expect(pipe.last?.status.weapon == .pipe)
    #expect(pipe.first { $0.phase.isSwing }?.phase == .swing)
    #expect(pipe.contains { $0.sounds.contains { $0.sample == .attack(.pipe) } })
}

@Test(.needsDisc)
func demoReplayTarget() throws {
    let disc = try TestDisc.library()
    let rig = CombatRig(try TestDisc.combatAssets())
    // Same controlled spawn for a single trigger press and a longer burst.
    // These are SHR combat regressions, not the enemy placements in the saves.
    for (id, range) in [(3, 275...325), (5, 103...199)] {
        let samples = try checkedExcerpt(disc.demoRecording(id), rig, range, spawns: [[0, -8]])
        let health = try #require(samples.first?.enemyHealth)
        let lock = try #require(samples.first { $0.target == 0 })
        let hit = try #require(samples.first { ($0.enemyHealth ?? health) < health })
        #expect(lock.record <= hit.record)
        #expect(samples.contains { $0.status.hit })
        let fired = samples.flatMap(\.sounds).filter { $0.sample == .attack(.handgun) }.count
        #expect(fired == (id == 3 ? 1 : 4))
        #expect(samples.last?.status.rounds == 15 - fired)
    }

    let close = try checkedExcerpt(disc.demoRecording(5), rig, 103...199, spawns: [[0, -4]])
    let injured = try #require(close.first { $0.status.hurt && $0.status.hp < 100 })
    #expect(close.contains { $0.record < injured.record && $0.phase == .aiming })
    #expect(injured.phase == .lowered)
    #expect(injured.status.rounds == 15)
    #expect(close.contains { $0.record > injured.record && $0.phase == .firing })
}
