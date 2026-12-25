import AtomicSound
import SH1Assets
import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Game
@testable import SHR

private let camera = CameraPose(position: [0, 1, 3], yaw: 0, pitch: 0)
private let source = SIMD3<Float>(4, 0, -2)
private let blockLength = 512
/// A running group has this many frames ready, and a command is heard after them.
private let groupReserve = 2

private func scaled(_ samples: [Int]) -> [Float] { samples.map { Float($0) / 32768 } }

/// The sides as the audio engine asks for them, block by block.
private func render(_ player: ChipPlayer, frames: Int) -> [[Float]] {
    var left = [Float](repeating: 1, count: frames), right = left
    left.withUnsafeMutableBufferPointer { left in
        right.withUnsafeMutableBufferPointer { right in
            for start in stride(from: 0, to: frames, by: blockLength) {
                let range = start..<min(frames, start + blockLength)
                player.render(left: .init(rebasing: left[range]), right: .init(rebasing: right[range]))
            }
        }
    }
    return [left, right]
}

private func sides(_ chip: inout SoundChip, frames: Int) -> [[Float]] {
    let samples = (0..<frames).map { _ in chip.next() }
    return [scaled(samples.map(\.left)), scaled(samples.map(\.right))]
}

@Test(.needsDisc)
func playerSoundsLikeTheChip() throws {
    let map = try TestDisc.map(.opening), door = try #require(map.sounds?[.alley])
    let commands: [ChipCommand] = [
        .song(MusicMix(layers: [0, 127, 0, 0, 0, 0, 0, 0], sequence: 127)),
        .play(door, id: 1, mix: CombatMix(attenuation: 0, balance: 40, source: source), slot: nil),
    ]
    let player = ChipPlayer(map.songs)
    var chip = SoundChip(map.songs)
    for _ in 0..<2 {
        chip = SoundChip(map.songs)
        player.send(commands)
        for command in commands { chip.perform(command) }
        let expected = sides(&chip, frames: 20_000)
        #expect(expected[0].contains { $0 != 0 } && render(player, frames: 20_000) == expected)
        #expect(player.progress.batch == player.nextBatch - 1)

        // Commands that wait go too.
        player.send(commands)
        player.rewind()
        #expect(render(player, frames: 2000).allSatisfy { $0.allSatisfy { $0 == 0 } })
        player.rewind()
    }
}

// The device needs time to move a source. Later commands must not overtake those that wait.
@Test(.needsDisc)
func playerHoldsCommandsInTheirOrder() throws {
    let map = try TestDisc.map(.opening), door = try #require(map.sounds?[.alley])
    let player = ChipPlayer(map.songs), hold = 3 * blockLength
    player.send([.play(door, id: 1, mix: CombatMix(attenuation: 0), slot: nil)], hold: hold)
    player.send([.update(1, mix: CombatMix(attenuation: 255), pitchChange: 0, slot: nil)])

    #expect(render(player, frames: hold).allSatisfy { $0.allSatisfy { $0 == 0 } })
    #expect(player.progress.batch == 0)
    // The door starts and falls silent at once. In the other order it would be loud.
    let quiet = render(player, frames: 4000)[0]
    #expect(player.progress.batch == 2 && quiet.allSatisfy { abs($0) < 0.001 })

    player.send([.play(door, id: 1, mix: CombatMix(attenuation: 0), slot: nil)], hold: hold)
    #expect(render(player, frames: hold)[0].allSatisfy { abs($0) < 0.001 })
    #expect(render(player, frames: 4000)[0].contains { abs($0) > 0.01 })
}

// Without a device nobody takes the commands. None of them may get lost or change places.
@Test(.needsDisc)
func playerKeepsCommandsWithoutADevice() throws {
    let map = try TestDisc.map(.opening), door = try #require(map.sounds?[.alley])
    let player = ChipPlayer(map.songs)
    var chip = SoundChip(map.songs)
    for step in 0..<3000 {
        let mix = CombatMix(attenuation: step % 256)
        let command: ChipCommand =
            step == 0 ? .play(door, id: 1, mix: mix, slot: nil) : .update(1, mix: mix, pitchChange: 0, slot: nil)
        player.send([command])
        chip.perform(command)
    }
    #expect(render(player, frames: 4000) == sides(&chip, frames: 4000))
}

@MainActor
@Test(.needsDisc)
func effectsLeaveTheSidesForTheirPlaces() throws {
    let map = try TestDisc.map(.opening), sounds = try #require(map.sounds), door = try #require(sounds[.alley])
    let audio = try #require(
        ChipAudio(
            map: map, mix: nil, after: nil, style: .enhanced, output: SoundOutput(isMuted: true) { _ in }))
    let output = try #require(audio.device as? PlacedOutput)
    var chip = SoundChip(map.songs)

    // A sound without a place plays as in the original.
    let plain = CombatMix(attenuation: 20, balance: 50)
    audio.play(door, mix: plain)
    audio.commit(camera: camera)
    chip.perform(.play(door, id: nil, mix: plain, slot: nil))
    #expect(output.group.render(frames: output.hold).allSatisfy { $0.allSatisfy { $0.allSatisfy { $0 == 0 } } })
    var samples = output.group.render(frames: 4000)
    let stereo = sides(&chip, frames: 4000)
    for side in 0..<2 { #expect(samples[0][side].dropFirst(groupReserve) == stereo[side].dropLast(groupReserve)) }
    #expect(samples.dropFirst().allSatisfy { $0[0].allSatisfy { $0 == 0 } })

    audio.stop()
    _ = output.group.render(frames: 100)
    let placed = CombatMix(attenuation: 20, balance: 50, source: source)
    audio.play(door, mix: placed)
    audio.commit(camera: camera)
    // The source is there before its sound starts.
    #expect(output.group.sources.contains { SIMD3($0.position.x, $0.position.y, $0.position.z) == source })
    #expect(output.group.render(frames: output.hold).dropFirst().allSatisfy { $0[0].allSatisfy { $0 == 0 } })
    samples = output.group.render(frames: 4000)

    chip = SoundChip(map.songs)
    chip.perform(.play(door, id: nil, mix: placed, slot: 0))
    var expected = [Int]()
    for _ in 0..<4000 {
        var value = 0
        _ = chip.next { value += $1 }
        expected.append(value)
    }
    let heard = samples.indices.dropFirst().filter { samples[$0][0].contains { $0 != 0 } }
    let slot = try #require(heard.first)
    // The distance is in the mix already, so Atomic must not lower it again.
    #expect(heard.count == 1)
    #expect(samples[slot][0].dropFirst(groupReserve) == scaled(expected).dropLast(groupReserve))
    let position = output.group.sources[slot].position
    #expect(SIMD3(position.x, position.y, position.z) == source)
}

@MainActor
@Test(.needsDisc)
func styleChangesWhileALoopPlays() throws {
    let map = try TestDisc.map(.opening), wheel = try #require(map.sounds?[.wheel])
    let audio = try #require(ChipAudio(map: map, mix: nil, after: nil, output: SoundOutput(isMuted: true) { _ in }))
    #expect(audio.device is StereoOutput)
    let mix = CombatMix(attenuation: 0, source: source)
    audio.play(wheel, id: 1, mix: mix)
    audio.commit(camera: camera)

    audio.style = .enhanced
    let output = try #require(audio.device as? PlacedOutput)
    audio.update(1, mix: mix)
    audio.commit(camera: camera)
    _ = output.group.render(frames: output.hold)
    let samples = output.group.render(frames: 4000)
    #expect(samples.dropFirst().filter { $0[0].contains { $0 != 0 } }.count == 1)

    audio.style = .original
    #expect(audio.device is StereoOutput)
}

// The commands of the last moments in a map may still wait when the next one takes over its song.
@Test(.needsDisc)
func songGoesOnWithTheCommandsThatWait() throws {
    let map = try TestDisc.map(.opening), door = try #require(map.sounds?[.alley])
    let first = MusicMix(layers: [0, 127, 0, 0, 0, 0, 0, 0], sequence: 127)
    let player = ChipPlayer(map.songs)
    var chip = SoundChip(map.songs)
    player.send([.song(first)])
    chip.perform(.song(first))
    #expect(render(player, frames: 20_000) == sides(&chip, frames: 20_000))

    let mix = MusicMix(layers: first.layers, sequence: 60)
    let last: [ChipCommand] = [
        .song(mix), .play(door, id: 1, mix: CombatMix(attenuation: 0, source: source), slot: 5),
    ]
    player.send(last, hold: 10_000)
    for command in last { chip.perform(command) }
    var expected = try #require(chip.continued(with: map.songs, mix: mix))
    let next = ChipPlayer(map.songs, chip: try #require(player.continued(with: map.songs, mix: mix)))
    let samples = sides(&expected, frames: 20_000)
    #expect(samples[0].contains { $0 != 0 } && render(next, frames: 20_000) == samples)
    #expect(ChipPlayer(map.songs).continued(with: map.songs, mix: mix) == nil)
}

@MainActor
@Test func soundStyleIsKeptApartFromTheGraphics() {
    let defaults = MemoryDefaults()
    let session = Session(defaults: defaults, isMuted: true, saveFile: .temporary)
    #expect(session.soundStyle == .original)
    session.soundStyle = .enhanced
    #expect(Session(defaults: defaults, isMuted: true, saveFile: .temporary).soundStyle == .enhanced)
    #expect(defaults.string(forKey: "graphicsPreset") == nil)
}
