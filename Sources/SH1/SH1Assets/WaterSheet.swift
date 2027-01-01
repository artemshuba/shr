/// The picture on the water of the sewers, from TIM/DR_WAVE.TIM.
///
/// func_8008E5B4 puts the waves together anew for every picture: the image itself moves up, and it moves sideways over
/// that at half the speed. All ``steps`` of this lie here side by side, with the reflection of the lamp below them.
package struct WaterSheet: Sendable {
    /// After so many pictures the waves begin again.
    package static let steps = 128
    /// The side of one step, and the size of the reflection, in texels.
    package static let side = 32, reflection = SIMD2(64, 32)
    private static let columns = 16
    package static let width = columns * side, height = steps / columns * side + reflection.y

    /// The two halves of the file and their palettes.
    private static let waves = (x: 0, palette: 0), mirror = (x: 64, palette: 1)
    /// The waves that move sideways come from this line on.
    private static let line = 8

    /// RGBA
    package let rgba: [UInt8]

    init(_ library: Library) throws {
        let atlas = try Atlas(library.file("TIM/DR_WAVE.TIM"))
        guard atlas.width == 128, atlas.height == 64, atlas.palettes == 2 else {
            throw FormatError("Unexpected picture of the water.")
        }

        let pixels = atlas.unpacked()
        func channel(_ part: (x: Int, palette: Int), _ x: Int, _ y: Int, _ channel: Int) -> Int {
            let left = part.palette % atlas.columns * atlas.width + part.x
            let top = part.palette / atlas.columns * atlas.height
            return Int(pixels[((top + y) * atlas.atlasWidth + left + x) * 4 + channel])
        }

        var image = [UInt8](repeating: .max, count: Self.width * Self.height * 4)
        func paint(_ x: Int, _ y: Int, color: (Int) -> Int) {
            for index in 0..<3 { image[(y * Self.width + x) * 4 + index] = UInt8(min(255, color(index))) }
        }

        for step in 0..<Self.steps {
            let up = step / 2 % Self.side, across = (step + 1) / 4 % Self.side, corner = Self.corner(of: step)
            for y in 0..<Self.side {
                for x in 0..<Self.side {
                    paint(corner.x + x, corner.y + y) {
                        channel(Self.waves, x, up + y, $0) + channel(Self.waves, across + x, Self.line + y, $0)
                    }
                }
            }
        }

        for y in 0..<Self.reflection.y {
            for x in 0..<Self.reflection.x {
                paint(x, Self.reflectionCorner.y + y) { channel(Self.mirror, x, y, $0) }
            }
        }
        rgba = image
    }

    /// Where the waves of a step begin, in texels.
    package static func corner(of step: Int) -> SIMD2<Int> {
        SIMD2(step % columns, step / columns) &* side
    }

    /// Where the reflection begins, in texels.
    package static let reflectionCorner = SIMD2(0, steps / columns * side)
}
