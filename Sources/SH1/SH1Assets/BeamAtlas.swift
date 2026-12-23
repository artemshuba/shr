import Foundation

/// Page 12 is BG_ETC.TIM. The laser indexes colours embedded in the
/// image words at X 768, not the CLUT block in the TIM header. Pack
/// the endpoint at left and the eight depth variants at right.
package struct BeamAtlas: Sendable {
    package let rgba: [UInt8]

    init(_ data: Data) throws {
        try data.check(0, 20)
        let block = 8 + data.u32(8)
        try data.check(block, 12)
        guard data.u32(0) == 16, data.u32(4) == 8,
            data.u16(block + 8) == 64, data.u16(block + 10) == 128,
            data.u32(block) == 12 + 128 * 128
        else {
            throw FormatError("Unexpected BG_ETC beam page.")
        }
        let base = block + 12
        try data.check(base, 128 * 128)
        var pixels: [UInt8] = []
        pixels.reserveCapacity(16 * 8 * 4)
        for y in 0..<8 {
            for x in 0..<16 {
                let v = x < 8 ? 112 + y : 116
                let clut = x < 8 ? 96 : 104 + y
                let pair = data.u8(base + v * 128 + (x >> 1))
                let index = (pair >> (4 * (x & 1))) & 15
                let color = data.u16(base + clut * 128 + index * 2)
                for shift in [0, 5, 10] {
                    pixels.append(UInt8(((color >> shift) & 31) * 255 / 31))
                }
                pixels.append(color == 0 ? 0 : 255)
            }
        }
        rgba = pixels
    }
}
