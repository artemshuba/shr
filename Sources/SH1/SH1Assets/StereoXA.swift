import Foundation

/// Mode 2 Form 2, 4-bit stereo. Each sound group carries four pairs of
/// 28 samples. The predictors continue across sectors of the same stream.
struct StereoXA {
    static let rate = 37_800
    private static let filters = [(0, 0), (60, 0), (115, -52), (98, -55)]

    private(set) var samples = [Int16]()
    private var prior = [0, 0], older = [0, 0]

    /// Whether nothing has been recorded.
    var isSilent: Bool { samples.allSatisfy { $0 == 0 } }
    var wave: Data { PCMWave.data(samples, rate: Self.rate, channels: 2) }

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
