import Foundation
import SH1Assets
import Synchronization
import simd

/// Gives a repaint the broad tones of the page it replaces.
///
/// The cells of a page meet in many combinations on the street, and the disc paints the dirt at their edges so that
/// they fit. A repaint that loses some of it shows a straight seam there. This keeps the fine detail of the repaint and
/// moves its color, averaged over a few texels, to the one of the original. Ground and paint are averaged apart, so
/// that the road does not take on the light of a line beside it.
struct RepaintTone {
    /// Sums of color in `xyz` and of its weight in `w`.
    private typealias Sum = SIMD4<Float>

    /// In texels. The tone of one cell must not leak into the next.
    private static let cell = 32
    /// In texels. Two passes of this square average the dither and still follow the dirt.
    private static let radius = 2
    /// Less than this share of ground or paint around a texel says nothing about its tone.
    private static let leastWeight: Float = 0.02

    private let columns, rows, scale: Int
    /// How much of a color is paint, by its green value.
    private let painted: [Float]
    /// What to add to the ground and to the paint, by texel.
    private var ground = [SIMD3<Float>](), paint = [SIMD3<Float>]()

    /// - Parameters:
    ///   - repaint: RGBA pixels in rows, `scale` times as large as `region` in each direction.
    ///   - region: Left, top, width and height in texels of the page.
    static func match(
        _ repaint: [UInt8], scale: Int, to atlas: Atlas, palette: Int, region: SIMD4<Int>, highlights: SIMD2<Float>
    ) -> [UInt8] {
        let tone = RepaintTone(
            repaint, scale: scale, atlas: atlas, palette: palette, region: region, highlights: highlights)
        return tone.applied(to: repaint)
    }

    private init(
        _ repaint: [UInt8], scale: Int, atlas: Atlas, palette: Int, region: SIMD4<Int>, highlights: SIMD2<Float>
    ) {
        columns = region.z
        rows = region.w
        self.scale = scale
        painted = (0..<256).map { simd_smoothstep(highlights.x, highlights.y, Float($0) / 255) }

        let left = palette % atlas.columns * atlas.width + region.x
        let top = palette / atlas.columns * atlas.height + region.y
        let page = sums(atlas.unpacked(), width: atlas.atlasWidth, left: left, top: top, scale: 1)
        let sheet = sums(repaint, width: columns * scale, left: 0, top: 0, scale: scale)
        ground = difference(page.ground, sheet.ground)
        paint = difference(page.paint, sheet.paint)
    }

    /// The ground and the paint of every texel.
    private func sums(
        _ bytes: [UInt8], width: Int, left: Int, top: Int, scale: Int
    ) -> (ground: [Sum], paint: [Sum]) {
        let share = 1 / Float(scale * scale)
        let texels = Self.rows(rows) { row in
            (0..<columns).map { column in
                var ground = Sum.zero, paint = Sum.zero
                for y in row * scale..<(row + 1) * scale {
                    let line = ((top + y) * width + left + column * scale) * 4
                    for first in stride(from: line, to: line + scale * 4, by: 4) {
                        let color = Sum(Float(bytes[first]), Float(bytes[first + 1]), Float(bytes[first + 2]), 1)
                        let part = painted[Int(bytes[first + 1])]
                        if part < 1 { ground += color * (1 - part) }
                        if part > 0 { paint += color * part }
                    }
                }
                return (ground: ground * share, paint: paint * share)
            }
        }
        return (texels.map(\.ground), texels.map(\.paint))
    }

    private func difference(_ page: [Sum], _ sheet: [Sum]) -> [SIMD3<Float>] {
        zip(averaged(page), averaged(sheet)).map { page, sheet in
            guard min(page.w, sheet.w) > Self.leastWeight else { return .zero }
            return SIMD3(page.x, page.y, page.z) / page.w - SIMD3(sheet.x, sheet.y, sheet.z) / sheet.w
        }
    }

    private func averaged(_ values: [Sum]) -> [Sum] {
        var result = values
        for _ in 0..<2 {
            result = averaged(result, step: 1) { texel in texel % columns }
            result = averaged(result, step: columns) { texel in texel / columns }
        }
        return result
    }

    /// One pass along the rows or the columns, within each cell.
    private func averaged(_ values: [Sum], step: Int, place: (Int) -> Int) -> [Sum] {
        values.indices.map { texel in
            let inside = place(texel) % Self.cell
            let first = max(-Self.radius, -inside), last = min(Self.radius, Self.cell - 1 - inside)
            var sum = Sum.zero
            for offset in first...last { sum += values[texel + offset * step] }
            return sum / Float(last - first + 1)
        }
    }

    private func applied(to repaint: [UInt8]) -> [UInt8] {
        let width = columns * scale, across = (0..<width).map(neighbors)
        return Self.rows(rows * scale) { y in
            let down = neighbors(y), start = y * width * 4
            func blend(_ tones: [SIMD3<Float>]) -> [SIMD3<Float>] {
                (0..<columns).map { column in
                    let first = tones[down.first * columns + column], second = tones[down.second * columns + column]
                    return first + (second - first) * down.share
                }
            }

            let ground = blend(ground), paint = blend(paint)
            var line = Array(repaint[start..<start + width * 4])
            for x in 0..<width {
                let side = across[x], part = painted[Int(line[x * 4 + 1])]
                var change = SIMD3<Float>.zero
                if part < 1 {
                    change += (ground[side.first] * (1 - side.share) + ground[side.second] * side.share) * (1 - part)
                }
                if part > 0 {
                    change += (paint[side.first] * (1 - side.share) + paint[side.second] * side.share) * part
                }
                for channel in 0..<3 {
                    let value = Float(line[x * 4 + channel]) + change[channel]
                    line[x * 4 + channel] = UInt8(max(0, min(255, value.rounded())))
                }
            }
            return line
        }
    }

    /// Makes rows on all cores and joins them in order. A sheet has a million pixels or more.
    private static func rows<Element: Sendable>(_ count: Int, make: @Sendable (Int) -> [Element]) -> [Element] {
        let done = Mutex([Int: [Element]]())
        DispatchQueue.concurrentPerform(iterations: count) { row in
            let elements = make(row)
            done.withLock { $0[row] = elements }
        }

        let made = done.withLock { $0 }
        return (0..<count).flatMap { made[$0] ?? [] }
    }

    /// The two texels to blend for a pixel, both in its own cell.
    private func neighbors(_ pixel: Int) -> (first: Int, second: Int, share: Float) {
        let start = pixel / scale / Self.cell * Self.cell
        let place = (Float(pixel) + 0.5) / Float(scale) - 0.5 - Float(start)
        let inside = simd_clamp(place, 0, Float(Self.cell - 1))
        let first = Int(inside)
        return (start + first, start + min(first + 1, Self.cell - 1), inside - Float(first))
    }
}
