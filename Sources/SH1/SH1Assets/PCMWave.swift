import Foundation

/// A PCM container for the host's audio player. Kept in memory only.
enum PCMWave {
    static func data(_ samples: [Int16], rate sampleRate: Int, channels: Int) -> Data {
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
