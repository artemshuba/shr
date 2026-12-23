import Foundation

/// One tile for each palette row of an indexed PlayStation TIM.
public struct Atlas: Sendable {
    public let width, height, palettes, columns: Int
    public var atlasWidth: Int { width * columns }
    public var atlasHeight: Int { height * ((palettes + columns - 1) / columns) }
    public let rgba: [UInt8]
    /// The palettes whose every visible color has the STP bit. An opaque packet writes it to the picture as the
    /// mask bit.
    let maskedPalettes: Set<Int>

    init(_ data: Data) throws {
        try data.check(0, 20)
        let count = data.u16(18)
        guard data.u32(0) == 16, data.u32(4) == 8, data.u16(16) == 16,
            (1...64).contains(count), data.u32(8) == 12 + count * 32
        else {
            throw FormatError("Expected an indexed 4-bit TIM.")
        }
        let block = 8 + data.u32(8)
        try data.check(block, 12)
        let w = data.u16(block + 8) * 4, h = data.u16(block + 10)
        guard (1...256).contains(w), (1...256).contains(h), data.u32(block) == 12 + w * h / 2 else {
            throw FormatError("Invalid TIM dimensions.")
        }
        try data.check(block + 12, w * h / 2)
        width = w
        height = h
        palettes = count
        let cols = Int(Double(count).squareRoot().rounded(.up))
        columns = cols
        maskedPalettes = Set(
            (0..<count).filter { row in
                (0..<16).allSatisfy { index in
                    let color = data.u16(20 + row * 32 + index * 2)
                    return color == 0 || color & 0x8000 != 0
                }
            })
        var pixels = [UInt8](repeating: 0, count: w * h * cols * ((count + cols - 1) / cols) * 4)
        for row in 0..<count {
            let colors = (0..<16).map { index -> UInt32 in
                let color = data.u16(20 + row * 32 + index * 2)
                func channel(_ shift: Int) -> UInt32 { UInt32(((color >> shift) & 31) * 255 / 31) }
                return color == 0 ? 0 : channel(0) | channel(5) << 8 | channel(10) << 16 | 0xff000000
            }
            for y in 0..<h {
                let dst = ((row / cols * h + y) * cols + row % cols) * w
                for x in 0..<w {
                    let byte = data.u8(block + 12 + (y * w + x) / 2)
                    let color = colors[(byte >> ((x % 2) * 4)) & 15]
                    let p = (dst + x) * 4
                    pixels[p] = UInt8(truncatingIfNeeded: color)
                    pixels[p + 1] = UInt8(truncatingIfNeeded: color >> 8)
                    pixels[p + 2] = UInt8(truncatingIfNeeded: color >> 16)
                    pixels[p + 3] = UInt8(truncatingIfNeeded: color >> 24)
                }
            }
        }
        rgba = pixels
    }

    func uv(_ x: Int, _ y: Int, _ palette: Int) throws -> SIMD2<Float> {
        guard x < width, y < height, palette < palettes else {
            throw FormatError("ILM texture coordinates outside TIM.")
        }
        return SIMD2(
            (Float(x + palette % columns * width) + 0.5) / Float(atlasWidth),
            (Float(y + palette / columns * height) + 0.5) / Float(atlasHeight))
    }
}
