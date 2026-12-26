import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private typealias Samples = (sides: [SIMD2<Int>], slots: [Int: [Int]])

private func effect(hasReverb: Bool = false) throws -> SoundEffect {
    try MapMusic.tone(tracks: [[]], hasReverb: hasReverb).bank.effect(program: 0, note: 60)
}

private extension SoundChip {
    mutating func sides(_ count: Int) -> [SIMD2<Int>] {
        (0..<count).map { _ in
            let sample = next()
            return SIMD2(sample.left, sample.right)
        }
    }

    mutating func placed(_ count: Int) -> Samples {
        var result: Samples = ([], [:])
        for index in 0..<count {
            let sample = next { slot, value in
                result.slots[slot, default: [Int](repeating: 0, count: count)][index] += value
            }
            result.sides.append(SIMD2(sample.left, sample.right))
        }
        return result
    }
}

// The balance lowers one side. A sound with a place has the volume of the other one, wherever it is.
@Test func placedSoundLeavesTheSides() throws {
    let effect = try effect()
    var plain = SoundChip(try .tone(tracks: [[]])), placed = plain
    plain.play(effect, left: 100, right: 20)
    placed.play(effect, left: 100, right: 20, slot: 7)

    let expected = plain.sides(400), result = placed.placed(400)
    #expect(expected.contains { $0.x > 0 && $0.y > 0 && $0.y < $0.x })
    #expect(result.sides.allSatisfy { $0 == .zero })
    #expect(result.slots.keys.elementsEqual([7]) && result.slots[7] == expected.map(\.x))
    #expect(placed.soundingSlots == 1 << 7)
}

// Original asks for the sides alone, also right after a switch from Enhanced.
@Test func sidesHoldEverySound() throws {
    let effect = try effect(hasReverb: true)
    var plain = SoundChip(try .tone(tracks: [[]], reverbDepth: 127)), placed = plain
    plain.play(effect, left: 30, right: 90)
    placed.play(effect, left: 30, right: 90, slot: 0)
    #expect(plain.sides(4000) == placed.sides(4000))
}

@Test func placedSoundKeepsItsReverb() throws {
    let effect = try effect(hasReverb: true), music = try MapMusic.tone(tracks: [[]], reverbDepth: 127)
    var wet = SoundChip(music), dry = SoundChip(try .tone(tracks: [[]])), placed = wet
    wet.play(effect, id: 1, left: 60, right: 40)
    dry.play(effect, id: 1, left: 60, right: 40)
    placed.play(effect, id: 1, left: 60, right: 40, slot: 2)

    let echo = zip(wet.sides(6000), dry.sides(6000)).map { $0 &- $1 }
    #expect(echo.contains { $0 != .zero } && placed.placed(6000).sides == echo)
}

@Test func songTakesAPlacedVoiceToTheSides() throws {
    let part = [
        MusicEvent(wait: 60, action: .noteOn(note: 60, velocity: 127)),
        MusicEvent(wait: 60, action: .noteOff(note: 60)),
    ]
    var chip = SoundChip(try .tone(tracks: [part]))
    chip.play(try effect(), id: 1, left: 127, right: 127, slot: 4)
    #expect(chip.placed(400).slots[4] != nil)
    chip.release(1)
    _ = chip.placed(4000)
    #expect(chip.soundingSlots == 0)

    chip.apply(MusicMix(layers: [0, 0], sequence: 127))
    let song = chip.placed(20_000)
    #expect(song.slots.values.allSatisfy { $0.allSatisfy { $0 == 0 } } && song.sides.contains { $0 != .zero })
}

@Test func updateMovesASoundToAPlaceAndBack() throws {
    var chip = SoundChip(try .tone(tracks: [[]]))
    let effect = try effect(), there = CombatMix(attenuation: 0, balance: 90, source: [1, 0, 0])
    chip.perform(.play(effect, id: 1, mix: there, slot: nil))
    #expect(chip.placed(400).slots.isEmpty)
    chip.perform(.update(1, mix: there, pitchChange: 0, slot: 9))
    let placed = chip.placed(400)
    #expect(placed.slots[9]?.contains { $0 != 0 } == true && placed.sides.allSatisfy { $0 == .zero })
    chip.perform(.update(1, mix: there, pitchChange: 0, slot: nil))
    #expect(chip.placed(400).slots.isEmpty)
}

@Test func mixesKnowTheirPlace() {
    let player = SIMD3<Float>.zero, camera = CameraPose(position: [0, 0, 2.5], yaw: 0, pitch: 0)
    let door = CombatMix(storySoundAt: [5, 0, 0], player: player, camera: camera)
    #expect(door.source == [5, 0, 0] && door.level == door.right && door.left < door.right)
    let loop = CombatMix(loopAt: [-3, 1, 0], volume: 128, range: 16, player: player, camera: camera)
    #expect(loop.source == [-3, 1, 0] && loop.level == loop.left && loop.right < loop.left)
    #expect(CombatMix(attenuation: 40, balance: 30).source == nil)
}

// MARK: - Slots

/// Commands and slots of a game that updates every 1/60 s.
private struct SlotScript {
    var slots = SoundSlots()
    var batch = 0
    var time = 0.0
    var sounding: UInt32 = 0
    /// The chip answers at once unless a test holds it.
    var completed: Int?

    mutating func send(_ commands: [ChipCommand]) -> (slots: [Int?], places: [Int: SIMD3<Float>]) {
        time += 1 / 60
        slots.refresh(sounding: sounding, completed: completed ?? batch, at: time)
        batch += 1
        let result = slots.place(commands, batch: batch, at: time)
        let used = result.commands.map { command -> Int? in
            switch command {
            case .play(_, _, _, let slot), .update(_, _, _, let slot): slot
            case .mono, .master, .song, .release: nil
            }
        }
        return (used, result.places)
    }
}

private func mix(at source: SIMD3<Float>?) -> CombatMix {
    CombatMix(attenuation: 0, source: source)
}

@Test func onlySoundsWithAPlaceGetASlot() throws {
    let effect = try effect()
    var script = SlotScript()
    let result = script.send([
        .play(effect, id: 1, mix: mix(at: nil), slot: nil), .play(effect, id: 2, mix: mix(at: [1, 2, 3]), slot: nil),
        .update(1, mix: mix(at: nil), pitchChange: 0, slot: nil), .song(nil),
    ])
    let slot = try #require(result.slots[1])
    #expect(result.slots == [nil, slot, nil, nil] && result.places == [slot: [1, 2, 3]])
}

@Test func loopKeepsItsSlotAndMoves() throws {
    let effect = try effect()
    var script = SlotScript()
    // The original starts a loop at full volume and sets its level in the same frame.
    let start = script.send([
        .play(effect, id: 5, mix: mix(at: nil), slot: nil),
        .update(5, mix: mix(at: [1, 0, 0]), pitchChange: 0, slot: nil),
    ])
    let slot = try #require(start.slots[1])
    script.sounding = 1 << UInt32(slot)
    for step in 2..<60 {
        let place = SIMD3<Float>(Float(step), 0, 0)
        let next = script.send([
            .update(5, mix: mix(at: place), pitchChange: 0, slot: nil),
            .play(effect, id: nil, mix: mix(at: [0, 0, 9]), slot: nil),
        ])
        #expect(next.slots[0] == slot && next.slots[1] != slot && next.places[slot] == place)
    }
}

@Test func slotRestsBeforeItsNextSound() throws {
    let play = ChipCommand.play(try effect(), id: nil, mix: mix(at: .zero), slot: nil)
    var script = SlotScript()
    // More sounds than slots at once. The last ones keep to the sides.
    let first = script.send(Array(repeating: play, count: SoundSlots.count + 3)).slots
    #expect(Set(first.prefix(SoundSlots.count)).count == SoundSlots.count && first.suffix(3) == [nil, nil, nil])

    // A device that has not started yet has not played them.
    script.completed = 0
    script.time += 5
    #expect(script.send([play]).slots == [nil])

    // All but slot 3 sound on, and that one rests first.
    script.completed = nil
    script.sounding = ~(1 << 3)
    #expect(script.send([play]).slots == [nil])
    script.time += SoundSlots.rest
    #expect(script.send([play]).slots == [3])
}

// The slots belong to a map. An effect that still fades in the next one goes back to the sides.
@Test func nextMapTakesFadingSoundsToTheSides() throws {
    let song = try MapMusic.tone(tracks: [[]]), mix = MusicMix(layers: [0, 127, 0, 0, 0, 0, 0, 0], sequence: 127)
    var chip = SoundChip(song)
    chip.apply(mix)
    chip.play(try effect(), id: 1, left: 127, right: 127, slot: 4)
    #expect(chip.placed(400).slots[4] != nil && chip.soundingSlots == 1 << 4)

    var next = try #require(chip.continued(with: [song], mix: mix))
    #expect(next.soundingSlots == 0 && next.placed(400).slots.isEmpty)
}
