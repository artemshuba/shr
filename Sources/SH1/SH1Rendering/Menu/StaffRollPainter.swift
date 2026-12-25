import Foundation
import SH1Assets
import SH1Game
import simd

/// Draws the names of the people who have made the game: `Credits_TextDraw`.
@MainActor
package final class StaffRollPainter {
    private typealias Pixel = SIMD4<UInt8>

    /// A line as it looks on black, wherever it stands.
    private struct Strip {
        /// The upper left corner, from the middle of the picture and from the top of the line.
        let corner: SIMD2<Int>
        let size: SIMD2<Int>
        let pixels: [Pixel]
    }

    /// A letter is drawn three times: once by itself, and then a row above and a row below it for soft edges.
    /// The shares of its color are out of ``fullShade``.
    private static let fullShade = 128, bodyShade = 64, edgeShade = 48
    private static let edgeRows = [-1, 1]
    private static let black = Pixel(0, 0, 0, 255)

    private let roll: StaffRoll
    /// By the line. The name of the studio has the number after the last one.
    private var strips = [Int: Strip]()

    package init(_ roll: StaffRoll) { self.roll = roll }

    package func picture(of scene: StaffRollScene) -> MenuPainter.Picture {
        let size = SIMD2(StaffRollScene.columns, StaffRollScene.rows)
        var canvas = [Pixel](repeating: Self.black, count: size.x * size.y)
        if scene.showsNames {
            let lines = scene.lines
            for (line, top) in lines { put(strip(of: line), top: top, on: &canvas, size: size) }
            if let top = scene.studio { put(strip(of: roll.lines.count), top: top, on: &canvas, size: size) }
            forget(before: lines.first?.line ?? 0)
        }
        return MenuPainter.Picture(width: size.x, height: size.y, rgba: canvas.withUnsafeBytes { Data($0) })
    }

    /// The lines that have left the picture do not come back.
    private func forget(before line: Int) { strips = strips.filter { $0.key >= line } }

    private func strip(of line: Int) -> Strip {
        if let strip = strips[line] { return strip }

        let strip = makeStrip(line < roll.lines.count ? roll.lines[line] : roll.studio)
        strips[line] = strip
        return strip
    }

    private func makeStrip(_ glyphs: [StaffRoll.Glyph]) -> Strip {
        guard var low = glyphs.first?.place else { return Strip(corner: .zero, size: .zero, pixels: []) }

        var high = low
        for glyph in glyphs {
            low = pointwiseMin(low, glyph.place)
            high = pointwiseMax(high, glyph.place &+ glyph.size)
        }
        low.y -= 1
        high.y += 1

        let size = high &- low
        var bodies = [SIMD3<Int>](repeating: .zero, count: size.x * size.y), edges = bodies
        // The chip draws the last letter first, so that an earlier one lies on it.
        for glyph in glyphs.reversed() {
            for row in 0..<glyph.size {
                for column in 0..<glyph.size {
                    guard let color = texel(glyph.corner &+ [column, row]) else { continue }

                    let place = glyph.place &- low &+ [column, row]
                    bodies[place.y * size.x + place.x] = color &* Self.bodyShade / Self.fullShade
                    for edge in Self.edgeRows {
                        edges[(place.y + edge) * size.x + place.x] &+= color &* Self.edgeShade / Self.fullShade
                    }
                }
            }
        }

        let pixels = zip(bodies, edges).map { body, edge in
            let color = (body &+ edge).clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 255))
            return Pixel(UInt8(color.x), UInt8(color.y), UInt8(color.z), 255)
        }
        return Strip(corner: low, size: size, pixels: pixels)
    }

    /// - Returns: Nil for a hole.
    private func texel(_ place: SIMD2<Int>) -> SIMD3<Int>? {
        let start = (place.y * roll.font.atlasWidth + place.x) * 4, rgba = roll.font.rgba
        guard rgba[start + 3] > 0 else { return nil }

        return SIMD3(Int(rgba[start]), Int(rgba[start + 1]), Int(rgba[start + 2]))
    }

    private func put(_ strip: Strip, top: Int, on canvas: inout [Pixel], size: SIMD2<Int>) {
        let corner = strip.corner &+ size / 2 &+ [0, top]
        let columns = max(0, -corner.x)..<max(0, -corner.x, min(strip.size.x, size.x - corner.x))
        for row in 0..<strip.size.y where (0..<size.y).contains(corner.y + row) {
            for column in columns {
                let place = (corner.y + row) * size.x + corner.x + column
                canvas[place] = pointwiseMax(canvas[place], strip.pixels[row * strip.size.x + column])
            }
        }
    }
}
