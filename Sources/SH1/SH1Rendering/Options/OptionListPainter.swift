import SH1Assets
import SH1Game

/// Draws the entries of a page of the options, with a line under the one that is selected.
@MainActor
struct OptionListPainter {
    struct Row {
        let title: String
        /// How long the line under it is.
        let width: Int
        /// A text and its left edge.
        var value: (String, x: Int)?
        /// The tips of the arrows on both sides of the value. Nil for one that cannot change now.
        var arrows: (left: Int, right: Int)?
        var color = TextColor.white
    }

    private typealias Corner = ScreenCanvas.Corner

    /// Where the first entry stands.
    static let mainTop = 48, extraTop = 64
    /// How many entries there is room for under each other.
    private static let visibleRows = 12, visibleExtraRows = 11
    /// How many of these make way for the note of the selected entry.
    static let noteRows = 2
    /// How far a line of the note can go, and how far the lines are apart.
    static let noteWidth = -2 * lineStart
    private static let noteSpacing = 14
    private static let titleRow = 20, spacing = 16
    /// From the row of a text to its place from the middle of the picture.
    private static let middle = MenuFont.middle.y
    private static let left = 64
    /// Where the line begins, and how far it is from there to the title of an entry.
    private static let lineStart = -121, lineLead = 25
    /// The usual middle of the values, and the least distance of an arrow from it.
    private static let valueMiddle = 79, valueGap = 4, valueReach = 20
    /// How far an arrow stays from the edge of the picture.
    private static let edgeGap = 2
    private static let arrowLength = 8
    /// Half the height of the frame around an arrow.
    private static let frameReach = 10
    private static let bronze = SIMD3<Float>(160, 128, 64), silver = SIMD3<Float>(repeating: 176)
    private static let shadow = SIMD3<Float>(repeating: 96), cyan = SIMD3<Float>(0, 240, 240)

    let font: MenuFont

    /// The entries of a page that the original does not have. Its values stand under each other, farther to the right
    /// than usual if a title needs the room.
    func rows(of page: SettingsPage) -> [Row] {
        let reaches = page.entries.map { reach(of: $0) }
        let needed = zip(page.entries, reaches).compactMap { entry, reach in
            reach.map { Self.left - MenuFont.middle.x + font.width(of: entry.title) + Self.valueGap + $0 }
        }
        let room = ScreenCanvas.columns / 2 - Self.edgeGap - (reaches.compactMap(\.self).max() ?? 0)
        let middle = min(max(Self.valueMiddle, needed.max() ?? 0), room)
        return zip(page.entries, reaches).map { entry, reach in
            var row = row(entry.title, color: entry.isEnabled ? .white : .gray)
            guard let reach, case .choice(let words, let selected) = entry.kind else { return row }

            if entry.isEnabled { row.arrows = (middle - reach, middle + reach) }
            row.value = (words[selected], MenuFont.middle.x + middle - font.width(of: words[selected]) / 2)
            return row
        }
    }

    func row(_ title: String, color: TextColor = .white) -> Row {
        Row(title: title, width: Self.lineLead + font.width(of: title), color: color)
    }

    /// How far the arrows of an entry stand from the middle of its values. Nil for an entry without a value.
    private func reach(of entry: SettingsPage.Entry) -> Int? {
        guard case .choice(let words, let selected) = entry.kind, words.indices.contains(selected) else { return nil }

        let widest = words.map(font.width).max() ?? 0
        return max(widest / 2 + Self.valueGap, Self.valueReach) + Self.arrowLength
    }

    /// - Parameters:
    ///   - title: Of the page, with its left edge.
    ///   - top: Where the first entry stands.
    ///   - hasNote: Whether ``paint(note:on:)`` has the place under the list.
    /// - Returns: The rows with the arrows, which look different in every picture. Nil without arrows.
    func paint(
        _ rows: [Row], title: (String, x: Int), top: Int, hasNote: Bool = false, _ screen: OptionsScreen,
        on canvas: inout ScreenCanvas
    ) -> Range<Int>? {
        guard !rows.isEmpty else { return nil }

        // The selected entry stays in sight of a list that is too long.
        let cursor = screen.cursor
        let room = (top > Self.mainTop ? Self.visibleExtraRows : Self.visibleRows) - (hasNote ? Self.noteRows : 0)
        let hidden = max(0, min(cursor.selected - room / 2, rows.count - room))
        func place(of index: Int) -> Int { top + Self.spacing * (index - hidden) }

        let arrows = rows[cursor.selected].arrows, arrowRow = place(of: cursor.selected) - Self.middle + 6
        if let arrows { paintArrows(arrows, y: arrowRow, screen, on: &canvas) }
        paintLine(rows, cursor, place: place, on: &canvas)

        let raise = top > Self.mainTop ? 0 : Self.mainTop - top
        font.draw(title.0, at: [title.x, Self.titleRow - raise], on: &canvas)
        for index in hidden..<min(hidden + room, rows.count) {
            let row = rows[index], y = place(of: index)
            paintBullet(at: y - Self.middle + 1, isSelected: index == cursor.selected, on: &canvas)
            font.draw(row.title, at: [Self.left, y], color: row.color, on: &canvas)
            if let value = row.value { font.draw(value.0, at: [value.x, y], color: row.color, on: &canvas) }
        }
        return arrows.map { _ in arrowRow - Self.frameReach..<arrowRow + Self.frameReach + 1 }
    }

    /// What the selected entry of a page does. It stands under a list from ``extraTop``.
    func paint(note: String, on canvas: inout ScreenCanvas) {
        let top = Self.extraTop + Self.spacing * (Self.visibleExtraRows - Self.noteRows)
        let left = MenuFont.middle.x + Self.lineStart
        for (index, line) in font.lines(of: note, room: Self.noteWidth).enumerated() {
            font.draw(line, at: [left, top + Self.noteSpacing * index], color: .gray, on: &canvas)
        }
    }

    // MARK: - The line

    /// Options_Selection_HighlightDraw
    private func paintLine(
        _ rows: [Row], _ cursor: OptionCursor, place: (Int) -> Int, on canvas: inout ScreenCanvas
    ) {
        func end(of index: Int) -> SIMD2<Int> {
            let index = min(index, rows.count - 1)
            return [Self.lineStart + rows[index].width, place(index) - Self.middle + Self.spacing - 2]
        }

        // The way of a sine from one entry to the next, in Q12.
        let share = Int(sinTable(cursor.timer)), from = end(of: cursor.previous), to = end(of: cursor.selected)
        let last = SIMD2(
            from.x + ((to.x - from.x) * share) >> 12, from.y + ((to.y - from.y) * share) >> 12)
        let first = SIMD2(Self.lineStart, last.y), height = SIMD2(0, Self.spacing)
        canvas.quad(
            [
                Corner(point: SIMD2<Float>(first &- height), color: .zero),
                Corner(point: SIMD2<Float>(first), color: Self.shadow),
                Corner(point: SIMD2<Float>(last &- height), color: .zero),
                Corner(point: SIMD2<Float>(last), color: Self.shadow),
            ], blend: .subtract)
        canvas.line(from: first, to: last, Self.silver, Self.bronze)
    }

    private func sinTable(_ timer: Int) -> Double {
        // Math_Sin of 128 units for each picture, of 4096 in a turn.
        [0, 799, 1567, 2276, 2896, 3406, 3784, 4017, 4096][min(timer, OptionCursor.length)]
    }

    // MARK: - Bullets

    /// Options_Selection_BulletPointDraw
    private func paintBullet(at top: Int, isSelected: Bool, on canvas: inout ScreenCanvas) {
        func corners(_ low: SIMD2<Int>, _ size: Int) -> [SIMD2<Float>] {
            [[0, 0], [0, size], [size, 0], [size, size]].map { SIMD2<Float>(low &+ $0) }
        }
        func triangle(_ points: [SIMD2<Float>], _ colors: [SIMD3<Float>]) {
            let corners = zip(points, colors).map { Corner(point: $0, color: $1) }
            canvas.triangle(corners[0], corners[1], corners[2])
        }

        let frame = corners([-121, top - 1], 14), face = corners([-120, top], 12)
        let frameColors: [SIMD3<Float>] =
            isSelected
            ? [.init(repeating: 255), Self.bronze, .init(repeating: 64)]
            : [.init(repeating: 128), Self.bronze / 4, .init(repeating: 16)]
        let light = SIMD3<Float>(repeating: isSelected ? 255 : 160)
        let faceColors = [isSelected ? Self.bronze : Self.bronze / 2, light, light]
        triangle([frame[0], frame[1], frame[3]], frameColors)
        triangle([frame[0], frame[2], frame[3]], frameColors)
        triangle([face[3], face[1], face[2]], faceColors)
        triangle([face[0], face[1], face[2]], faceColors)
    }

    // MARK: - Arrows

    /// Options_Selection_ArrowDraw. A direction that is held down has a frame around its arrow.
    ///
    /// - Parameter tips: Of the left and the right arrow.
    func paintArrows(
        _ tips: (left: Int, right: Int), y: Int, _ screen: OptionsScreen,
        on canvas: inout ScreenCanvas
    ) {
        for (tip, way, button) in [(tips.left, 1, .left), (tips.right, -1, .right)] as [(Int, Int, MenuButton)] {
            if screen.held.contains(button) {
                let base = tip + way * 9
                paintFrame([[tip - way, y], [base, y - Self.frameReach], [base, y + Self.frameReach]], on: &canvas)
            }
            let base = tip + way * Self.arrowLength
            paintArrow([[tip, y], [base, y - 8], [base, y + 8]], frame: screen.frame, on: &canvas)
        }
    }

    /// Those of the position of the picture.
    func paintUprightArrows(_ screen: OptionsScreen, on canvas: inout ScreenCanvas) {
        for (way, button) in [(-1, .up), (1, .down)] as [(Int, MenuButton)] {
            if screen.held.contains(button) {
                paintFrame([[0, way * 101], [-10, way * 91], [9, way * 91]], on: &canvas)
            }
            paintArrow([[0, way * 100], [-8, way * 92], [8, way * 92]], frame: screen.frame, on: &canvas)
        }
    }

    private func paintFrame(_ points: [SIMD2<Int>], on canvas: inout ScreenCanvas) {
        let corners = points.map { Corner(point: SIMD2<Float>($0), color: Self.cyan) }
        canvas.triangle(corners[0], corners[1], corners[2])
    }

    /// The light goes from the base to the tip and back.
    private func paintArrow(_ points: [SIMD2<Int>], frame: Int, on canvas: inout ScreenCanvas) {
        let time = frame % 128, full = 32
        let base = time < full ? time : time < 64 ? full : max(0, 96 - time)
        let tip = time < full ? 0 : time < 64 ? time - full : time < 96 ? full : 128 - time
        let corners = zip(points, [tip, base, base]).map {
            Corner(point: SIMD2<Float>($0), color: [0, Float($1 * 7), 255])
        }
        canvas.triangle(corners[0], corners[1], corners[2])
    }
}
