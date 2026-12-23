import Foundation

/// PlayStation STR version 2. M2 has one independent 320 × 208 image per frame.
/// Decode directly into RGBA8 without a renderer or a platform video codec.
package enum MDEC {
    package static let width = 320, height = 208

    private struct Bits {
        let words: [UInt16]
        var offset = 0

        // Most significant bit first within each little-endian word. The
        // sentinel permits a 16-bit lookahead across the final word.
        var prefix: Int {
            let i = offset >> 4
            let pair = Int(words[i]) << 16 | Int(words[i + 1])
            return (pair >> (16 - (offset & 15))) & 65535
        }

        mutating func take(_ count: Int) throws -> Int {
            guard offset + count <= (words.count - 1) * 16 else { throw FormatError("Truncated STR bitstream.") }
            let value = prefix >> (16 - count)
            offset += count
            return value
        }
    }

    private struct Code {
        var length: UInt8 = 0
        var zeros: UInt8 = 0
        var magnitude: UInt8 = 0
    }

    // MPEG-1 intra AC codebook (ISO/IEC 11172-2, table B.14). Each row
    // starts at a prefix of a given length. The sign follows the code.
    private static let codes: [Code] = {
        var table = [Code](repeating: Code(), count: 65536)
        func add(_ bits: Int, _ first: Int, _ pairs: [(UInt8, UInt8)]) {
            let stride = 1 << (16 - bits)
            for (index, pair) in pairs.enumerated() {
                let base = (first + index) * stride
                for i in base..<(base + stride) {
                    table[i] = Code(length: UInt8(bits), zeros: pair.0, magnitude: pair.1)
                }
            }
        }
        add(2, 3, [(0, 1)])
        add(3, 3, [(1, 1)])
        add(4, 4, [(0, 2), (2, 1)])
        add(5, 5, [(0, 3), (4, 1), (3, 1)])
        add(6, 4, [(7, 1), (6, 1), (1, 2), (5, 1)])
        add(7, 4, [(2, 2), (9, 1), (0, 4), (8, 1)])
        add(8, 32, [(13, 1), (0, 6), (12, 1), (11, 1), (3, 2), (1, 3), (0, 5), (10, 1)])
        add(10, 8, [(16, 1), (5, 2), (0, 7), (2, 3), (1, 4), (15, 1), (14, 1), (4, 2)])
        add(
            12, 16,
            [
                (0, 11), (8, 2), (4, 3), (0, 10), (2, 4), (7, 2), (21, 1), (20, 1), (0, 9), (19, 1), (18, 1), (1, 5),
                (3, 3), (0, 8), (6, 2), (17, 1),
            ])
        add(
            13, 16,
            [
                (10, 2), (9, 2), (5, 3), (3, 4), (2, 5), (1, 7), (1, 6), (0, 15), (0, 14), (0, 13), (0, 12), (26, 1),
                (25, 1), (24, 1), (23, 1), (22, 1),
            ])
        add(
            14, 16,
            [
                (0, 31), (0, 30), (0, 29), (0, 28), (0, 27), (0, 26), (0, 25), (0, 24), (0, 23), (0, 22), (0, 21),
                (0, 20), (0, 19), (0, 18), (0, 17), (0, 16),
            ])
        add(
            15, 16,
            [
                (0, 40), (0, 39), (0, 38), (0, 37), (0, 36), (0, 35), (0, 34), (0, 33), (0, 32), (1, 14), (1, 13),
                (1, 12), (1, 11), (1, 10), (1, 9), (1, 8),
            ])
        add(
            16, 16,
            [
                (1, 18), (1, 17), (1, 16), (1, 15), (6, 3), (16, 2), (15, 2), (14, 2), (13, 2), (12, 2), (11, 2),
                (31, 1), (30, 1), (29, 1), (28, 1), (27, 1),
            ])
        return table
    }()

    // Inverse DCT of each unit coefficient in scan order. Accumulate only
    // nonzero coefficients. DC uses the PS1 scale of two instead of eight.
    private static let scan = [
        0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5,
        12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28,
        35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51,
        58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63,
    ]
    private static let quant = [
        2, 16, 19, 22, 26, 27, 29, 34, 16, 16, 22, 24, 27, 29, 34, 37,
        19, 22, 26, 27, 29, 34, 34, 38, 22, 22, 26, 27, 29, 34, 37, 40,
        22, 26, 27, 29, 32, 35, 40, 48, 26, 27, 29, 32, 35, 40, 48, 58,
        26, 27, 29, 34, 38, 46, 56, 69, 27, 29, 35, 38, 46, 56, 69, 83,
    ]
    private typealias Block = SIMD64<Float>
    private static let basis: [Block] = scan.map { frequency in
        func axis(_ f: Int, _ x: Int) -> Float {
            f == 0 ? 1 : sqrt(2) * cos(Float((2 * x + 1) * f) * .pi / 16)
        }
        var values = Block.zero
        for i in 0..<64 { values[i] = axis(frequency % 8, i % 8) * axis(frequency / 8, i / 8) / 8 }
        return values
    }

    private static func block(_ bits: inout Bits, scale: Int) throws -> Block {
        let dc = try bits.take(10)
        var pixels = Block(repeating: Float((dc ^ 512) - 512) / 4)
        var k = 0
        while bits.offset + 2 <= (bits.words.count - 1) * 16 {
            let prefix = bits.prefix
            if prefix >> 14 == 2 {
                bits.offset += 2
                return pixels
            }
            let value: Int
            if prefix >> 10 == 1 {
                bits.offset += 6
                k += try bits.take(6) + 1
                value = try (bits.take(10) ^ 512) - 512
            } else {
                let code = codes[prefix]
                guard code.length > 0 else { throw FormatError("Unknown STR code.") }
                bits.offset += Int(code.length)
                k += Int(code.zeros) + 1
                value = try bits.take(1) == 1 ? -Int(code.magnitude) : Int(code.magnitude)
            }
            guard k < 64 else { throw FormatError("Invalid STR coefficient position.") }
            let weight = (value * quant[scan[k]] * scale + 4) >> 3
            pixels += basis[k] * Float(max(-1024, min(1023, weight)))
        }
        throw FormatError("Missing STR block terminator.")
    }

    package static func decode(_ data: Data) throws -> Data {
        guard data.startIndex == 0, data.count >= 10, data.count.isMultiple(of: 2),
            data.u16(2) == 0x3800, data.u16(6) == 2, (1...63).contains(data.u16(4))
        else {
            throw FormatError("Unsupported STR picture.")
        }
        let scale = data.u16(4)
        var words = stride(from: 8, to: data.count, by: 2).map { UInt16(data.u16($0)) }
        words.append(0)
        var bits = Bits(words: words)
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for x in stride(from: 0, to: width, by: 16) {
            for y in stride(from: 0, to: height, by: 16) {
                let cr = try block(&bits, scale: scale)
                let cb = try block(&bits, scale: scale)
                for tile in 0..<4 {
                    let luma = try block(&bits, scale: scale)
                    for i in 0..<64 {
                        let dx = (tile % 2) * 8 + i % 8
                        let dy = (tile / 2) * 8 + i / 8
                        let c = (dy / 2) * 8 + dx / 2
                        let p = ((y + dy) * width + x + dx) * 4
                        let light = luma[i] + 128
                        pixels[p] = UInt8(clamping: Int(light + 1.402 * cr[c]))
                        pixels[p + 1] = UInt8(clamping: Int(light - 0.344136 * cb[c] - 0.714136 * cr[c]))
                        pixels[p + 2] = UInt8(clamping: Int(light + 1.772 * cb[c]))
                    }
                }
            }
        }
        return Data(pixels)
    }
}
