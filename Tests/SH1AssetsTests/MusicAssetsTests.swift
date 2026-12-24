import Foundation
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets

@Test func scoreDecodesPackedTracks() throws {
    let score = try MusicScore(
        .kdt(tracks: [
            [
                6, 0xc6, 0x83,  // Channel 3, and the program follows at once.
                0xc9, 5, 5, 60, 0x80 | 90,  // Two notes together.
                64, 90, 5, 0xca, 0x81, 0x00, 0xff, 0,
            ],
            // 115206 units keep their low 16 bits. The beat counter passes its delay on.
            [0, 0xe3, 20, 0x87, 0x84, 0x06, 0xf6, 1, 8, 0xe3, 30, 0, 0xff, 0],
        ]))
    // Four units are a step. The first three delays of 6, 5 and 5 units carry their rest.
    #expect(
        score.tracks[0] == [
            MusicEvent(wait: 1, action: .channel(3)),
            MusicEvent(wait: 0, action: .program(5)),
            MusicEvent(wait: 1, action: .noteOn(note: 60, velocity: 90)),
            MusicEvent(wait: 0, action: .noteOn(note: 64, velocity: 90)),
            MusicEvent(wait: 2, action: .noteOff(note: 64)),
        ])
    #expect(
        score.tracks[1] == [
            MusicEvent(wait: 0, action: .loopStart),
            MusicEvent(wait: (115_206 - 65_536 + 8) / 4, action: .loopEnd),
        ])
}

@Test func damagedScoresAreRejected() {
    let good = Data.kdt(tracks: [[0, 60, 90, 0, 0xff, 0]])
    #expect(throws: Never.self) { try MusicScore(good) }
    #expect(throws: FormatError.self) { try MusicScore(good.dropLast()) }
    #expect(throws: FormatError.self) { try MusicScore(Data()) }
    // An open delay, a missing end and an unknown controller.
    for track: [UInt8] in [[0x80], [0, 60, 90, 0], [0, 0xc1, 0, 0, 0xff, 0]] {
        #expect(throws: FormatError.self) { try MusicScore(.kdt(tracks: [track])) }
    }
}

@Test func voiceSampleKeepsItsLoop() throws {
    // Shift 12 leaves the nibbles as they are. Low nibble first.
    let first: [UInt8] = [0x0c, 0, 0x21] + [UInt8](repeating: 0, count: 13)
    let loop: [UInt8] = [0x0c, 4, 0xf0] + [UInt8](repeating: 0, count: 13)
    let last: [UInt8] = [0x1c, 3, 0x07] + [UInt8](repeating: 0, count: 13)
    let sample = try VoiceSample(Data(first + loop + last + first))
    #expect(sample.blockCount == 3 && sample.loopBlock == 1)

    var history = VoiceSample.History(), values = [Int32](repeating: 9, count: 29)
    sample.decode(block: 0, history: &history, into: &values, at: 1)
    #expect(Array(values[0...4]) == [9, 1, 2, 0, 0])
    sample.decode(block: 1, history: &history, into: &values, at: 1)
    #expect(Array(values[1...3]) == [0, -1, 0])
    // Filter 1 adds 60/64 of the last value: 7, 7, 7 and so on by rounding.
    sample.decode(block: 2, history: &history, into: &values, at: 1)
    #expect(Array(values[1...3]) == [7, 7, 7])

    #expect(throws: FormatError.self) { try VoiceSample(Data(first)) }
    #expect(throws: FormatError.self) { try VoiceSample(Data(first.dropLast())) }
}

// SLES-01514 SND/B.KDT and B.VAB, counted by a separate Python reader. Steps are four units.
@Test(.needsDisc)
func crashSiteSong() throws {
    let music = try #require(try TestDisc.map(.opening).songs.first)
    let tracks = music.score.tracks
    try #require(tracks.count == 17)

    func notes(_ track: Int) -> [(step: Int, note: Int, velocity: Int)] {
        var step = 0
        return tracks[track].compactMap { event in
            step += event.wait
            guard case .noteOn(let note, let velocity) = event.action else { return nil }
            return (step, note, velocity)
        }
    }
    let counts = [0, 0, 60, 60, 240, 0, 624, 308, 649, 649, 76, 92, 32, 96, 96, 0, 0]
    #expect(tracks.indices.map { notes($0).count } == counts)

    // The drone: channels 11 to 13 with programs 4 and 6.
    let drone: [(track: Int, channel: Int, program: Int, notes: [[Int]])] = [
        (12, 11, 4, [[35, 44, 57], [1030, 45, 70], [2060, 49, 52]]),
        (13, 12, 6, [[30, 38, 81], [199, 50, 68], [618, 38, 66]]),
        (14, 13, 6, [[120, 38, 81], [289, 50, 68], [708, 38, 66]]),
    ]
    for part in drone {
        let actions = tracks[part.track].map(\.action)
        #expect(actions.contains(.channel(part.channel)) && actions.contains(.program(part.program)))
        let opening: [[Int]] = notes(part.track).prefix(3).map { [$0.step, $0.note, $0.velocity] }
        #expect(opening == part.notes)
        #expect(music.channelLayers[part.channel] == 1)
        #expect(notes(part.track).allSatisfy { (38...50).contains($0.note) })
    }

    var step = 0
    let loop = tracks[1].compactMap { event -> Int? in
        step += event.wait
        return event.action == .loopStart || event.action == .loopEnd ? step : nil
    }
    #expect(loop == [26, 12_444])

    let bank = music.bank
    #expect(bank.volume == 127 && bank.pan == 64)
    #expect(bank.programs.map(\.tones.count) == [Int](repeating: 1, count: 9))
    let low = bank.programs[4].tones[0], high = bank.programs[6].tones[0]
    #expect(low.center == 63 && low.shift == 50)
    #expect(low.attackDecay == 0xb9ff && low.sustainRelease == 0x5fd0)
    // Bit 2 of the mode. Channels 4, 6 and 10 turn it off again.
    #expect(bank.programs.map(\.tones[0].hasReverb) == [true, true, true, true, true, false, true, true, true])
    let dry = tracks.indices.filter { tracks[$0].contains { $0.action == .reverb(.off) } }
    #expect(dry == [5, 7, 11] && music.reverbDepth == 20)
    #expect(high.center == 61 && high.shift == 121)
    #expect(high.attackDecay == 0x9bff && high.sustainRelease == 0x5fce)
}

// An independent read of program 0 in MAP000.VAB, and of programs 0 and 1 in BASE.VAB.
@Test(.needsDisc)
func storySounds() throws {
    let sounds = try #require(try TestDisc.map(.opening).opening).sounds
    let tones: [(cue: StorySounds.Cue, center: Int, shift: Int, attackDecay: Int, sustainRelease: Int)] = [
        (.footstep, 20, 39, 0x80ff, 0xdff5), (.alley, 76, 122, 0x80ff, 0xdff5),
        (.lockedDoor, 78, 57, 0x80ff, 0xdff5), (.lighter, 78, 122, 0x80ff, 0xdff5),
        (.wheel, 83, 0, 0xafff, 0xdfee), (.darkness, 93, 99, 0xa5ff, 0xdfef), (.rain, 89, 57, 0xc8ff, 0xdfee),
        (.ambience, 118, 55, 0xb9ff, 0xdff0),
    ]
    for expected in tones {
        let tone = try #require(sounds[expected.cue]).tone
        #expect(tone.hasReverb && tone.center == expected.center && tone.shift == expected.shift)
        #expect(tone.attackDecay == expected.attackDecay && tone.sustainRelease == expected.sustainRelease)
    }
    #expect(Set(sounds.steps.filter(\.value.tone.hasReverb).keys) == [.concrete, .metal, .floor8])

    let looping: [StorySounds.Cue] = [.wheel, .darkness, .rain, .ambience]
    for cue in StorySounds.Cue.crashSite {
        #expect((sounds[cue]?.sample.loopBlock != nil) == looping.contains(cue), "\(cue)")
    }
    #expect(sounds[.ambience]?.sample.blockCount == 992 && sounds[.ambience]?.sample.loopBlock == 3)
    #expect(sounds.steps[.concrete]?.sample.blockCount == 55 && sounds[.footstep]?.sample.blockCount == 92)
}

private extension Data {
    /// A KDT1 file with 480 units a quarter.
    static func kdt(tracks: [[UInt8]]) -> Data {
        let header = 16 + 2 * tracks.count
        var bytes = AssetBytes(count: header)
        for (offset, letter) in "KDT1".utf8.enumerated() { bytes.write(letter, at: offset) }
        bytes.write(UInt32(header + tracks.joined().count), at: 4)
        bytes.write(UInt32(480), at: 8)
        bytes.write(UInt32(tracks.count), at: 12)
        for (index, track) in tracks.enumerated() { bytes.write(UInt16(track.count), at: 16 + 2 * index) }
        return bytes.data + Data(tracks.joined())
    }
}
