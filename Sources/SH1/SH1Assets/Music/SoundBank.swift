import Foundation

/// The instruments of a song or a set of effects, a VAB with every program and sample.
///
/// ``MapSound`` reads the single effects of combat from the same format. EUR libsd/smf_io.c `key_on`
/// finds the tones of a program after those of every earlier program that has any.
package struct SoundBank: Sendable {
    private enum Header {
        static let size = 32
        static let magic = Data("pBAV".utf8)
        static let programCount = 18
        static let volume = 24
        static let pan = 25
    }

    private enum Program {
        static let slots = 128
        static let size = 16
        static let toneCount = 0
        static let volume = 1
        static let pan = 4
    }

    private enum Tone {
        static let slots = 16
        static let size = 32
        static let mode = 1
        static let volume = 2
        static let pan = 3
        static let center = 4
        static let shift = 5
        static let lowestNote = 6
        static let highestNote = 7
        static let bendDown = 12
        static let bendUp = 13
        static let attackDecay = 16
        static let sustainRelease = 18
        static let sample = 22
    }

    /// The bit of a tone's mode that `key_on` checks.
    private static let reverbMode = 4
    private static let toneTable = Header.size + Program.slots * Program.size
    private static let sampleSlots = 256
    /// The size table counts 8-byte units.
    private static let sizeUnit = 8

    package let volume, pan: Int
    package let programs: [SoundProgram]
    package let samples: [VoiceSample]
}

extension SoundBank {
    package init(_ data: Data) throws {
        try data.check(0, Self.toneTable)
        guard data.starts(with: Header.magic) else { throw FormatError("Not a VAB sound bank.") }

        let count = data.u16(Header.programCount)
        guard (1...Program.slots).contains(count) else { throw FormatError("Invalid VAB program count.") }

        let sizeTable = Self.toneTable + count * Tone.slots * Tone.size
        try data.check(sizeTable, 2 * Self.sampleSlots)
        volume = data.u8(Header.volume)
        pan = data.u8(Header.pan)

        var loader = SampleLoader(data: data, sizeTable: sizeTable, body: sizeTable + 2 * Self.sampleSlots)
        var slot = 0
        programs = try (0..<count).map { index in
            let entry = Header.size + index * Program.size
            let tones = data.u8(entry + Program.toneCount)
            guard tones <= Tone.slots, tones == 0 || slot < count else { throw FormatError("Invalid VAB program.") }

            defer { slot += tones == 0 ? 0 : 1 }
            return SoundProgram(
                volume: data.u8(entry + Program.volume), pan: data.u8(entry + Program.pan),
                tones: try (0..<tones).compactMap { tone in
                    let offset = Self.toneTable + (slot * Tone.slots + tone) * Tone.size
                    return try Self.tone(in: data, at: offset, loader: &loader)
                })
        }
        samples = loader.samples
    }

    /// Nil for a tone without a sample, which `key_on` skips.
    private static func tone(in data: Data, at offset: Int, loader: inout SampleLoader) throws -> SoundTone? {
        let number = data.u16(offset + Tone.sample)
        guard number != 0 else { return nil }

        let lowest = data.u8(offset + Tone.lowestNote), highest = data.u8(offset + Tone.highestNote)
        guard number < sampleSlots, lowest <= highest else { throw FormatError("Invalid VAB tone.") }

        return SoundTone(
            notes: lowest...highest,
            center: data.u8(offset + Tone.center), shift: data.u8(offset + Tone.shift),
            volume: data.u8(offset + Tone.volume), pan: data.u8(offset + Tone.pan),
            hasReverb: data.u8(offset + Tone.mode) & reverbMode != 0,
            bendDown: data.u8(offset + Tone.bendDown), bendUp: data.u8(offset + Tone.bendUp),
            attackDecay: data.u16(offset + Tone.attackDecay),
            sustainRelease: data.u16(offset + Tone.sustainRelease),
            sample: try loader.index(of: number))
    }
}

private extension SoundBank {
    /// Reads each used sample once.
    struct SampleLoader {
        let data: Data
        let sizeTable, body: Int
        private(set) var samples: [VoiceSample] = []
        private var indices: [Int: Int] = [:]

        init(data: Data, sizeTable: Int, body: Int) {
            self.data = data
            self.sizeTable = sizeTable
            self.body = body
        }

        mutating func index(of number: Int) throws -> Int {
            if let known = indices[number] { return known }

            let offset = (0..<number).reduce(body) { $0 + size(of: $1) }
            let count = size(of: number)
            try data.check(offset, count)
            samples.append(try VoiceSample(data[data.startIndex + offset..<data.startIndex + offset + count]))
            indices[number] = samples.count - 1
            return samples.count - 1
        }

        private func size(of number: Int) -> Int {
            data.u16(sizeTable + 2 * number) * sizeUnit
        }
    }
}
