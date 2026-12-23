import Foundation

/// The insects of the alley in BG_ETC.TIM: moths in the upper row, those on the ground in the lower one, with four
/// pictures of their wings and legs each.
package struct InsectSprites: Sendable {
    package static let cell = 16
    package static let steps = 4
    package static let kinds = 2

    package let width = steps * cell
    package let height = kinds * cell
    /// Transparent where the original leaves the picture as it is.
    package let rgba: [UInt8]

    /// PARTICLE_TEX_U and PARTICLE_TEX_V of PAL.
    private static let origin = (x: 128, y: 112)
    /// The first palette is the one of the moths. The insects on the ground take the next.
    private static let palette = 8 + 12
    private static let paletteSize = 16
    /// The sheet of four-bit pixels, in bytes per row.
    private static let stride = 128
    private static let rows = 128

    init(_ tim: Data) throws {
        try tim.check(0, Self.palette + Self.kinds * Self.paletteSize * 2)
        guard tim.u32(0) == 16, tim.u32(4) == 8 else { throw FormatError("Expected an indexed 4-bit TIM.") }
        let block = 8 + tim.u32(8)
        try tim.check(block, 12 + Self.stride * Self.rows)
        guard tim.u16(block + 8) * 2 == Self.stride, tim.u16(block + 10) == Self.rows else {
            throw FormatError("Unexpected BG_ETC sheet.")
        }

        let pixels = block + 12
        var rgba = [UInt8]()
        for kind in 0..<Self.kinds {
            for y in 0..<Self.cell {
                for x in 0..<Self.steps * Self.cell {
                    let column = Self.origin.x + kind * Self.steps * Self.cell + x
                    let byte = tim.u8(pixels + (Self.origin.y + y) * Self.stride + column / 2)
                    let entry = byte >> (column % 2 * 4) & 15
                    let color = tim.u16(Self.palette + (kind * Self.paletteSize + entry) * 2)
                    let isDrawn = color & 0x7fff != 0
                    rgba += [0, 5, 10].map { UInt8((color >> $0 & 31) * 8) } + [isDrawn ? 255 : 0]
                }
            }
        }
        self.rgba = rgba
    }
}
