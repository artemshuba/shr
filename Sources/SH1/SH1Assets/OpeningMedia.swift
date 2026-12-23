import Foundation

/// SLES-01514, MAP0_S00. Preserve compressed frames until presentation.
package struct OpeningMedia: Sendable {
    package let frames: [Data]
    /// Three lines of the sighting, then two of the nightmare.
    package let voices: [Data]
    /// The place of the first line of the nightmare in ``voices``.
    package static let firstNightmareVoice = 3
    package static let fps = 15  // 150 sectors per second, ten slots per frame.

    init(overlay: Data, movie: Int, count: Int, dialogue: Int, read: (Int) throws -> Data) throws {
        var pictures = [Data]()
        for frame in 0..<count {
            var bytes = Data()
            var length = 0, chunks = 0, next = 0
            for i in 0..<10 {
                let s = try read(movie + frame * 10 + i)
                guard s.u8(2) == 0x48 else { continue }  // Silent XA or padding.
                guard s.u32(4) == 0x80010160, s.u32(12) == frame + 1, s.u16(8) == next,
                    s.u16(20) == 320, s.u16(22) == 208, s.u16(30) == 2
                else {
                    throw FormatError("Invalid M2 video sector.")
                }
                if next == 0 {
                    length = s.u32(16)
                    chunks = s.u16(10)
                }
                bytes.append(s[36..<2052])
                next += 1
            }
            guard length >= 8, length <= bytes.count, next == chunks else {
                throw FormatError("Incomplete M2 video frame.")
            }
            pictures.append(bytes.prefix(length))
        }
        frames = pictures

        // The commands of both scenes in the English PAL overlay. The sector
        // offsets and XA filters are gSDXATable[command & 0xFFF] in sd_dat.c.
        let sighting = 0x800e1834 - MapEvent.overlayBase, nightmare = sighting + 12
        try overlay.check(sighting, 16)
        let commands = [sighting, sighting + 2, sighting + 4, nightmare, nightmare + 2]
        voices = try commands.map { command in
            let offset, file, channel: Int
            switch overlay.u16(command) {
            case 0x100d: (offset, file, channel) = (619, 2, 3)
            case 0x1023: (offset, file, channel) = (1691, 5, 3)
            case 0x1024: (offset, file, channel) = (1693, 5, 5)
            case 0x101e: (offset, file, channel) = (1457, 4, 1)
            case 0x1017: (offset, file, channel) = (1145, 3, 1)
            default: throw FormatError("Unknown MAP0_S00 dialogue command.")
            }
            var decoder = StereoXA()
            for sector in stride(from: offset, to: 2152, by: 8) {
                let s = try read(dialogue + sector)
                guard s.u8(0) == file, s.u8(1) == channel, s.u8(2) & 0x7f == 0x64, s.u8(3) == 1 else {
                    throw FormatError("Invalid voice XA sector.")
                }
                try decoder.append(s)
                if s.u8(2) & 0x80 != 0 {
                    return MapSound.pcmWave(decoder.samples, rate: 37800, channels: 2)
                }
            }
            throw FormatError("Missing XA end marker.")
        }
    }
}

/// Mode 2 Form 2, 4-bit stereo. Each sound group carries four pairs of
/// 28 samples. The predictors continue across sectors of the same stream.
private struct StereoXA {
    var samples = [Int16]()
    private var prior = [0, 0], older = [0, 0]
    private static let filters = [(0, 0), (60, 0), (115, -52), (98, -55)]

    mutating func append(_ sector: Data) throws {
        for group in stride(from: 4, to: 2308, by: 128) {
            for pair in 0..<4 {
                for sample in 0..<28 {
                    let byte = sector.u8(group + 16 + sample * 4 + pair)
                    for ch in 0...1 {
                        let param = sector.u8(group + 4 + pair * 2 + ch)
                        guard param < 64 else { throw FormatError("Invalid XA predictor.") }
                        let (a, b) = Self.filters[param >> 4]
                        let nibble = (byte >> (ch * 4)) & 15
                        let shift = param & 15
                        let value = (((nibble ^ 8) - 8) << 12) >> (shift <= 12 ? shift : 9)
                        let pcm = Int16(clamping: value + ((prior[ch] * a + older[ch] * b + 32) >> 6))
                        older[ch] = prior[ch]
                        prior[ch] = Int(pcm)
                        samples.append(pcm)
                    }
                }
            }
        }
    }
}
