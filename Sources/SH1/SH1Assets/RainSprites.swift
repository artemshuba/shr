import Foundation

/// The falling drop, its splash and its ring on water in BG_ETC.TIM, in every palette Particle_RainDraw chooses.
///
/// PAL loads the sheet at VRAM (768, 0), and the palettes lie in the pixels of its rows 104 to 111. The rings of
/// MAP4_S02 take the two rows below as well, which are pixels of the sprites. The result has one row of 16 pixels per
/// palette, with the drop, the splash and the ring from left to right.
package struct RainSprites: Sendable {
    package static let palettes = 10
    package static let cell = 16
    package static let cells = 3

    package let width = cells * cell
    package let height = palettes * cell
    package let rgba: [UInt8]

    /// The first of the cells in the sheet. The drop's columns are all the same.
    private static let origin = (x: 0, y: 112)
    private static let dropColumn = 8
    private static let paletteRow = 104
    /// The sheet of four-bit pixels, in bytes per row.
    private static let stride = 128
    private static let rows = 128

    init(_ tim: Data) throws {
        try tim.check(0, 12)
        guard tim.u32(0) == 16, tim.u32(4) == 8 else { throw FormatError("Expected an indexed 4-bit TIM.") }
        let block = 8 + tim.u32(8)
        try tim.check(block, 12 + Self.stride * Self.rows)
        guard tim.u16(block + 8) * 2 == Self.stride, tim.u16(block + 10) == Self.rows else {
            throw FormatError("Unexpected BG_ETC sheet.")
        }

        let pixels = block + 12
        func index(_ x: Int, _ y: Int) -> Int {
            tim.u8(pixels + y * Self.stride + x / 2) >> (x % 2 * 4) & 15
        }

        var rgba = [UInt8]()
        for palette in 0..<Self.palettes {
            for y in 0..<Self.cell {
                for x in 0..<Self.cells * Self.cell {
                    let column = x < Self.cell ? Self.dropColumn : Self.origin.x + x
                    let entry = index(column, Self.origin.y + y)
                    let color = tim.u16(pixels + (Self.paletteRow + palette) * Self.stride + entry * 2)
                    rgba += [0, 5, 10].map { UInt8((color >> $0 & 31) * 8) } + [255]
                }
            }
        }
        self.rgba = rgba
    }
}
