import Foundation

/// The flame of the lighter in FLAME.TIM, which func_8003E740 adds to the picture behind it.
package struct FlameSprite: Sendable {
    package static let size = 64

    private static let paletteSize = 16
    /// The palette block ends with sixteen colors after its size and rectangle.
    private static let palette = 8 + 12
    /// Four-bit pixels, in bytes per row.
    private static let stride = size / 2

    package let rgba: [UInt8]

    init(_ tim: Data) throws {
        try tim.check(0, Self.palette + Self.paletteSize * 2)
        guard tim.u32(0) == 16, tim.u32(4) == 8 else { throw FormatError("Expected an indexed 4-bit TIM.") }
        let block = 8 + tim.u32(8)
        try tim.check(block, 12 + Self.stride * Self.size)
        guard tim.u16(block + 8) * 2 == Self.stride, tim.u16(block + 10) == Self.size else {
            throw FormatError("Unexpected FLAME picture.")
        }

        let pixels = block + 12
        rgba = (0..<Self.size * Self.size).flatMap { index in
            let entry = tim.u8(pixels + index / 2) >> (index % 2 * 4) & 15
            let color = tim.u16(Self.palette + entry * 2)
            return [0, 5, 10].map { UInt8((color >> $0 & 31) * 8) } + [255]
        }
    }
}
