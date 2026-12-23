import Foundation

/// A rectangle cut from a picture on the disc, in the colors of one palette.
package struct DiscPicture: Sendable {
    package let width, height: Int
    /// RGBA. Clear where the original draws nothing.
    package let rgba: [UInt8]

    /// - Parameters:
    ///   - data: A TIM with 16 or 256 colors.
    ///   - origin: The upper left corner in texels.
    fileprivate init(_ data: Data, palette: Int, origin: SIMD2<Int>, size: SIMD2<Int>) throws {
        try data.check(0, 20)
        let mode = data.u32(4), colors = mode == 9 ? 256 : 16
        let block = 8 + data.u32(8)
        try data.check(block, 12)
        let words = data.u16(block + 8), rows = data.u16(block + 10)
        let texelsPerByte = colors == 256 ? 1 : 2
        guard data.u32(0) == 16, mode == 8 || mode == 9, palette >= 0,
            20 + (palette + 1) * colors * 2 <= block,
            origin.min() >= 0, size.min() > 0,
            origin.x + size.x <= words * 2 * texelsPerByte, origin.y + size.y <= rows
        else { throw FormatError("Unexpected picture format or area.") }
        try data.check(block + 12, words * 2 * rows)

        var pixels = [UInt8]()
        pixels.reserveCapacity(size.x * size.y * 4)
        for y in origin.y..<origin.y + size.y {
            for x in origin.x..<origin.x + size.x {
                let byte = data.u8(block + 12 + y * words * 2 + x / texelsPerByte)
                let index = colors == 256 ? byte : (byte >> (x % 2 * 4)) & 15
                let color = data.u16(20 + (palette * colors + index) * 2)
                for shift in [0, 5, 10] { pixels.append(UInt8(((color >> shift) & 31) * 255 / 31)) }
                pixels.append(color == 0 ? 0 : 255)
            }
        }
        width = size.x
        height = size.y
        rgba = pixels
    }
}

extension Library {
    /// - Parameters:
    ///   - path: The folder, name and type, such as `TIM/BG_ETC.TIM`.
    ///   - origin: The upper left corner of the wanted part in texels.
    package func picture(
        _ path: String, palette: Int = 0, origin: SIMD2<Int>, size: SIMD2<Int>
    ) throws -> DiscPicture {
        try DiscPicture(file(path), palette: palette, origin: origin, size: size)
    }
}
