import SH1Assets
import SH1Game
import simd

/// Draws the paper map: Gfx_PaperMap_Draw and what goes over it. The places are half lines from the middle of the
/// picture.
@MainActor
final class MapPainter {
    private typealias Corner = ScreenCanvas.Corner

    /// Half lines.
    static let rows = 480
    private static let size = SIMD2<Float>(320, 480), middle = size / 2
    /// The same in pixels, which are two half lines high.
    private static let columns = 320, lines = 240
    /// Where the lower bar of the PAL picture begins, in half lines.
    private static let lowerBar: Float = 236
    /// The size of a piece of the map in the memory of the chip, and the row of the first one that the map begins with.
    private static let pieceSize = 128, firstRow = 8
    /// Half of the width of Harry's arrow, and of its length.
    private static let arrow = SIMD2<Float>(4, 6)
    /// Q12.
    private static let one: Float = 4096

    private let assets: MenuAssets
    /// The pictures of the map that has been drawn last.
    private var shown: (page: Int, paper: ScreenCanvas.Texture, ink: ScreenCanvas.Texture?)?

    init(_ assets: MenuAssets) { self.assets = assets }

    /// - Parameter marks: What Harry has written on this map until now.
    func paint(_ screen: PaperMapScreen, marks: [PaperMapTables.Mark], on canvas: inout ScreenCanvas) {
        if shown?.page != screen.page { load(screen.page) }
        if let shown {
            Self.paint(shown.paper, view: screen.view, on: &canvas)
            shown.ink.map { Self.paint(marks, ink: $0, view: screen.view, on: &canvas) }
        }

        Self.paintLowerBar(on: &canvas)
        if let harry = screen.harry { Self.paint(harry, view: screen.view, on: &canvas) }
        if screen.above != nil { paintFloorArrow(up: true, on: &canvas) }
        if screen.below != nil { paintFloorArrow(up: false, on: &canvas) }
        if screen.darkness > 0 {
            canvas.fill(
                -Self.middle, Self.middle, SIMD3(repeating: Float(screen.darkness)), blend: .subtract)
        }
    }

    private func load(_ page: Int) {
        shown = assets.paperMap(page).map {
            (page, ScreenCanvas.Texture($0), assets.marks(on: page).map(ScreenCanvas.Texture.init))
        }
    }

    // MARK: - Parts that scenes share

    static func paint(_ paper: ScreenCanvas.Texture, view: PaperMapScreen.View, on canvas: inout ScreenCanvas) {
        guard canvas.isFine else { return paintPieces(of: paper, view: view, on: &canvas) }

        canvas.draw(
            paper, at: -middle, size: size, from: corner(of: view), extent: size * (Float(view.scale) / one))
    }

    /// The chip leaves out the last column and the last row of a mark, and with them the end of a word. A fine canvas
    /// shows the whole mark.
    ///
    /// - Parameter shade: The share of the ink.
    static func paint(
        _ marks: [PaperMapTables.Mark], ink: ScreenCanvas.Texture, view: PaperMapScreen.View, shade: Float = 1,
        on canvas: inout ScreenCanvas
    ) {
        let part = Float(view.scale) / one, corner = corner(of: view)
        for mark in marks {
            let place = (SIMD2<Float>(mark.place) + middle - corner) / part - middle
            guard !canvas.isFine else {
                // The smooth edge lies in the empty border.
                let whole = ink.framed(mark.origin, mark.size &+ 1)
                let size = SIMD2(Float(whole.width), Float(whole.height))
                canvas.draw(
                    whole, at: place - 1 / part, size: size / part, from: .zero, extent: size,
                    shade: SIMD3(repeating: shade), blend: .subtract)
                continue
            }

            let size = SIMD2<Float>(mark.size)
            canvas.draw(
                ink, at: place, size: size / part, from: SIMD2<Float>(mark.origin), extent: size,
                shade: SIMD3(repeating: shade), blend: .subtract)
        }
    }

    /// The lower bar of the PAL picture is a little too high for the map.
    static func paintLowerBar(on canvas: inout ScreenCanvas) {
        canvas.fill([-middle.x, lowerBar], middle, .zero)
    }

    /// A pixel of the scroll is two half lines.
    private static func corner(of view: PaperMapScreen.View) -> SIMD2<Float> { SIMD2<Float>(view.scroll) * [1, 2] }

    /// PaperMap_DrawScaled. The picture lies in the memory of the chip in pieces of 128 pixels, and the last row of each
    /// one is a line short. So its lower half moves up by a line.
    private static func paintPieces(
        of paper: ScreenCanvas.Texture, view: PaperMapScreen.View, on canvas: inout ScreenCanvas
    ) {
        let columns = Self.pieces(from: view.scroll.x, count: Self.columns, scale: view.scale)
        let rows = Self.pieces(from: view.scroll.y + Self.firstRow, count: Self.lines, scale: view.scale)
        var left = -Self.middle.x
        for column in columns {
            let width = Float(column.count << 12 / view.scale)
            var top = -Self.middle.y
            for row in rows {
                let height = Float(row.count << 13 / view.scale)
                canvas.draw(
                    paper, at: [left, top], size: [width, height],
                    from: [Float(column.lowerBound), Float((row.lowerBound - Self.firstRow) * 2)],
                    extent: [Float(column.count), Float(row.count * 2 - 1)])
                top += height
            }
            left += width
        }
    }

    /// The parts of the pieces that are on the screen. The last pixel is missing.
    private static func pieces(from first: Int, count: Int, scale: Int) -> [Range<Int>] {
        let last = first + (count * scale) >> 12 - 1
        return stride(from: 0, through: last, by: pieceSize).compactMap { start in
            let low = max(first, start), high = min(start + pieceSize, last)
            return low < high ? low..<high : nil
        }
    }

    /// The arrow for Harry, blue at its tip.
    static func paint(_ harry: PaperMapPlace, view: PaperMapScreen.View, on canvas: inout ScreenCanvas) {
        let middle = SIMD2(Self.columns, Self.lines) / 2
        // Q12.
        let place = SIMD2<Int>(
            (harry.point.x - view.scroll.x + middle.x) * 4096 / view.scale - middle.x,
            (harry.point.y - view.scroll.y + middle.y) * 4096 / view.scale - middle.y)

        let angle = Float(harry.yaw) / Self.one * 2 * .pi, sine = sin(angle), cosine = cos(angle)
        let tip = SIMD2(sine, -cosine) * Self.arrow.y, side = SIMD2(cosine, sine) * Self.arrow.x
        let points = [tip, side - tip, -side - tip].map { corner in
            (SIMD2<Float>(place) + (canvas.isFine ? corner : corner.rounded(.down))) * [1, 2]
        }
        canvas.triangle(
            Corner(point: points[0], color: [0, 0, 255]), Corner(point: points[1], color: [0, 255, 0]),
            Corner(point: points[2], color: [0, 255, 0]))

        let outline = SIMD3<Float>(repeating: 16)
        let corners = points.map { SIMD2(Int($0.x.rounded()), Int($0.y.rounded())) }
        for index in 0..<3 { canvas.line(from: corners[index], to: corners[(index + 1) % 3], outline, outline) }
    }

    /// Another floor has a map as well.
    private func paintFloorArrow(up: Bool, on canvas: inout ScreenCanvas) {
        let way: Float = up ? -1 : 1, base = SIMD3<Float>(128, 128, 196)
        canvas.triangle(
            Corner(point: [0, 216 * way], color: [16, 16, 196]), Corner(point: [-8, 200 * way], color: base),
            Corner(point: [8, 200 * way], color: base))
    }
}
