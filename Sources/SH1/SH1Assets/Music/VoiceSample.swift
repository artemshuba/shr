import Foundation

/// An SPU ADPCM sample that a sound chip voice decodes while it plays.
///
/// The voice keeps its predictor history when it jumps back to the loop, so a loop
/// cannot be reduced to one decoded buffer without changing its first samples.
package struct VoiceSample: Sendable, Equatable {
    /// The last two decoded values.
    package struct History: Sendable, Equatable {
        package var last = 0
        package var older = 0

        package init() {}
    }

    private enum Flag {
        static let end = 1
        static let repeats = 2
        static let loopStart = 4
    }

    static let blockSize = 16
    package static let samplesPerBlock = 28
    private static let headerSize = 2
    private static let highestShift = 12
    /// Predictor weights in 1/64 for the last and the older value.
    private static let filters: [SIMD2<Int>] = [[0, 0], [60, 0], [115, -52], [98, -55], [122, -60]]

    private let bytes: [UInt8]
    /// The block that follows the last one, or nil when the sample plays once.
    package let loopBlock: Int?
    package let blockCount: Int

    /// Blocks after the one that ends the sample are never played.
    init(_ encoded: Data) throws {
        guard !encoded.isEmpty, encoded.count.isMultiple(of: Self.blockSize) else {
            throw FormatError("Invalid SPU sample size.")
        }

        bytes = [UInt8](encoded)
        var loopStart = 0
        for block in 0..<bytes.count / Self.blockSize {
            let offset = block * Self.blockSize
            let header = Int(bytes[offset]), flags = Int(bytes[offset + 1])
            guard Self.filters.indices.contains(header >> 4), header & 15 <= Self.highestShift else {
                throw FormatError("Invalid SPU block.")
            }
            if flags & Flag.loopStart != 0 { loopStart = block }
            guard flags & Flag.end != 0 else { continue }

            blockCount = block + 1
            loopBlock = flags & Flag.repeats != 0 ? loopStart : nil
            return
        }
        throw FormatError("Unterminated SPU sample.")
    }

    /// Decodes one block into 28 values from `offset`, low nibble first.
    package func decode(
        block: Int, history: inout History, into samples: inout [Int32], at offset: Int
    ) {
        precondition(block < blockCount)

        let start = block * Self.blockSize
        let header = Int(bytes[start])
        let filter = Self.filters[header >> 4], shift = header & 15
        for index in 0..<Self.samplesPerBlock {
            let bits = Int(bytes[start + Self.headerSize + index / 2]) >> (index % 2 * 4)
            let delta = Int(Int16(truncatingIfNeeded: bits << 12)) >> shift
            let prediction = (filter.x * history.last + filter.y * history.older + 32) >> 6
            let value = Int(Int16(clamping: delta + prediction))
            samples[offset + index] = Int32(value)
            history.older = history.last
            history.last = value
        }
    }
}
