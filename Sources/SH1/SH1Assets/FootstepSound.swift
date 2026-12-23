import Foundation

/// Map, enemy and weapon VABs. Tone and note from EUR g_Vab_InfoTable.
package struct MapSound: Sendable {
    package let samples: [Int16]
    package let sampleRate: Int
    private let noteOffset: Int

    enum Cue: Int { case footstep = 2, alley = 3, lockedDoor = 4, concrete = 7, ambience = 13 }

    init(bank: Data, cue: Cue) throws {
        try self.init(bank: bank, toneIndex: cue.rawValue, note: 0, cue: cue)
    }

    init(bank: Data, program: Int = 0, toneIndex: Int, note: Int, cue: Cue? = nil, loopOnly: Bool = false) throws {
        try bank.check(0, 0x820)
        let programs = bank.u16(18)
        guard (0..<programs).contains(program), (0..<16).contains(toneIndex) else {
            throw FormatError("Invalid VAB program or tone.")
        }
        let tone = 0x820 + program * 512 + toneIndex * 32
        let sizes = 0x820 + programs * 512
        try bank.check(sizes, 512)
        guard bank.starts(with: "pBAV".utf8), (1...128).contains(programs), bank.u8(32 + 16 * program) > toneIndex
        else {
            throw FormatError("Invalid VAB header.")
        }
        let sound = bank.u16(tone + 22)
        guard (1...255).contains(sound), sound <= bank.u16(22) else {
            throw FormatError("Invalid map sound sample index.")
        }
        let offset = (0..<sound).reduce(sizes + 512) { $0 + 8 * bank.u16(sizes + $1 * 2) }
        let count = bank.u16(sizes + sound * 2) * 8
        try bank.check(offset, count)
        let center = bank.u8(tone + 4), shift = bank.u8(tone + 5)
        noteOffset = 128 * (note - center) + shift
        switch cue {
        case nil:
            sampleRate = Self.rate(noteOffset)
        case .footstep, .alley:  // g_Vab_InfoTable[73,74], 1353 and 1354.
            sampleRate = Self.mapRate(note: cue == .footstep ? 5 : 51, center: center, shift: shift)
        case .lockedDoor:  // g_Vab_InfoTable[75], 1355.
            sampleRate = Self.mapRate(note: 52, center: center, shift: shift)
        case .concrete:  // 1311, BASE.VAB program 0, tone 7, note 5.
            guard center == 35, shift == 57 else { throw FormatError("Unexpected concrete footstep tone.") }
            sampleRate = Self.concreteRate(fine: 0)
        case .ambience:  // 1361, Note2Pitch(61, 0, 118, 55) = PitchTbl[3][55] >> 5.
            guard center == 118, shift == 55 else { throw FormatError("Unexpected ambient tone.") }
            sampleRate = (44100 * 156 + 2048) / 4096
        }
        guard count > 0, count.isMultiple(of: 16), (1000...96000).contains(sampleRate) else {
            throw FormatError("Invalid map sound sample.")
        }

        // Each SPU ADPCM block encodes 28 signed nibbles, low nibble first.
        let filters = [(0, 0), (60, 0), (115, -52), (98, -55), (122, -60)]
        var pcm = [Int16]()
        var loopStart: Int?
        var repeats = false
        var last = 0, older = 0
        for p in stride(from: offset, to: offset + count, by: 16) {
            let flags = bank.u8(p + 1)
            if flags & 4 != 0 { loopStart = pcm.count }
            let filter = bank.u8(p) >> 4, shift = bank.u8(p) & 15
            guard filters.indices.contains(filter), shift <= 12 else { throw FormatError("Invalid SPU block.") }
            let (a, b) = filters[filter]
            for i in 0..<28 {
                let bits = bank.u8(p + 2 + i / 2) >> ((i % 2) * 4)
                let delta = Int(Int16(truncatingIfNeeded: bits << 12)) >> shift
                let value = Int16(clamping: delta + ((a * last + b * older + 32) >> 6))
                pcm.append(value)
                older = last
                last = Int(value)
            }
            if flags & 1 != 0 {
                repeats = flags & 2 != 0
                break
            }
        }
        if cue == .ambience || loopOnly {
            // Decode the prefix for the ADPCM predictors. AVAudioPlayer loops
            // the entire clip, so give it just the marked repeating region.
            guard repeats, let loopStart else { throw FormatError("Missing SPU loop markers.") }
            pcm.removeFirst(loopStart)
        }
        samples = pcm
    }
}

extension MapSound {
    /// Mono PCM container for the host audio player. Kept in memory only.
    package var wave: Data { wave(rate: sampleRate) }

    // Sd_SfxWithPitchPlay keeps note 5 throughout the walking pitch range.
    // The nonpositive branch includes zero. Change sample rate so the host
    // changes pitch and duration together, without time stretching.
    package func concreteWave(pitch: Int) -> Data {
        precondition((-16...15).contains(pitch))
        let fine = pitch > 0 ? pitch * 5 : 127 + pitch * 5
        return wave(rate: Self.concreteRate(fine: fine))
    }

    private static func mapRate(note: Double, center: Int, shift: Int) -> Int {
        let semitones = note - Double(center) + Double(shift) / 128
        return Int((44100 * pow(2, semitones / 12)).rounded())
    }

    private static func concreteRate(fine: Int) -> Int {
        // Note2Pitch(5, fine, 35, 57). Matches all 32 PAL PitchTbl results.
        let semitones = -30 + Double(57 + fine) / 128
        let spuPitch = Int(4096 * pow(2, semitones / 12))
        return (44100 * spuPitch + 2048) / 4096
    }

    // Sd_SfxWithPitchPlay adjusts the note and fraction before
    // Note2Pitch. Only quantize the sample rate after both adjustments.
    package func wave(fine: Int) -> Data {
        wave(rate: fine == 0 ? sampleRate : Self.rate(noteOffset + fine))
    }

    private static func rate(_ offset: Int) -> Int {
        let pitch = min(0x3fff, Int(4096 * pow(2, Double(offset) / 1536)))
        return (44100 * pitch + 2048) / 4096
    }

    private func wave(rate sampleRate: Int) -> Data {
        Self.pcmWave(samples, rate: sampleRate, channels: 1)
    }

    static func pcmWave(_ samples: [Int16], rate sampleRate: Int, channels: Int) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: "RIFF".utf8)
        append(bytes + 36)
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(channels))
        append(UInt32(sampleRate))
        append(UInt32(sampleRate * channels * 2))
        append(UInt16(channels * 2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(bytes)
        samples.withUnsafeBytes { data.append(contentsOf: $0) }  // Little-endian PCM on supported hosts.
        return data
    }
}
