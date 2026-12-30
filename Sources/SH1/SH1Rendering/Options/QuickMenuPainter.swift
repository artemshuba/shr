import SH1Assets
import SH1Game

/// Draws a ``QuickMenu`` in the font of the game, on a dark pane that lets the game show through.
package struct QuickMenuPainter {
    /// The size of the pane in pixels of the original. Its letters are smaller than those of the other menus, since it
    /// has as many rows as fit the height of the window.
    private static let columns = 282, rows = 360
    /// Pixels for one of the original.
    private static let scale = 3
    private static let margin = 10, entryLead = 6
    /// What a title and its value share.
    static let entryWidth = columns - 2 * (margin + entryLead)
    /// Where the search and the first row stand, and how far one row is from the next.
    private static let searchTop = 12, listTop = 40, spacing = 16
    private static let visibleRows = (rows - listTop - margin / 2) / spacing
    /// How many of the rows make way for the note of the selected entry. It has a line less than that.
    static let noteRows = 3
    /// How dark the pane makes the game, as an alpha.
    private static let pane: UInt8 = 200
    private static let bar = SIMD3<Float>(56, 44, 22)
    private static let bronze = SIMD3<Float>(160, 128, 64), silver = SIMD3<Float>(repeating: 176)
    private static let hint = "Type to search", nothing = "Nothing found"

    private let font: MenuFont

    /// - Parameter font: That of the game.
    package init(font: Atlas) { self.font = MenuFont(font) }

    /// The colors hold as much as their alpha says.
    package func picture(of menu: QuickMenu) -> MenuPainter.Picture {
        var canvas = ScreenCanvas(
            columns: Self.columns, rows: Self.rows, scale: SIMD2(repeating: Self.scale))
        paintSearch(menu, on: &canvas)
        paintRows(menu, on: &canvas)
        if menu.hasNotes { paintNote(menu.selectedEntry?.note ?? "", on: &canvas) }
        return MenuPainter.Picture(width: canvas.width, height: canvas.height, rgba: canvas.rgba(over: Self.pane))
    }

    private func paintSearch(_ menu: QuickMenu, on canvas: inout ScreenCanvas) {
        let isEmpty = menu.query.isEmpty
        draw(
            isEmpty ? Self.hint : menu.query, at: [Self.margin, Self.searchTop], color: isEmpty ? .gray : .white,
            on: &canvas)
        paintLine(at: Self.searchTop + Self.spacing + 2, on: &canvas)
    }

    private func paintRows(_ menu: QuickMenu, on canvas: inout ScreenCanvas) {
        guard !menu.rows.isEmpty else {
            draw(Self.nothing, at: [Self.margin, Self.listTop], color: .gray, on: &canvas)
            return
        }

        // The selected entry stays in sight of a list that is too long.
        let room = Self.visibleRows - (menu.hasNotes ? Self.noteRows : 0), count = menu.rows.count
        let hidden = max(0, min((menu.selected ?? 0) - room / 2, count - room))
        for index in hidden..<min(hidden + room, count) {
            let y = Self.listTop + Self.spacing * (index - hidden)
            switch menu.rows[index] {
            case .heading(let title): draw(title, at: [Self.margin, y], color: .gold, on: &canvas)
            case .entry(let entry): paint(entry, at: y, isSelected: index == menu.selected, on: &canvas)
            }
        }
    }

    private func paint(_ entry: SettingsPage.Entry, at y: Int, isSelected: Bool, on canvas: inout ScreenCanvas) {
        if isSelected {
            canvas.fill(
                SIMD2<Float>(Self.place([Self.margin, y])),
                SIMD2<Float>(Self.place([Self.columns - Self.margin, y + Self.spacing])), Self.bar)
        }
        let color = entry.isEnabled ? TextColor.white : .gray, left = Self.margin + Self.entryLead
        draw(entry.title, at: [left, y], color: color, on: &canvas)
        guard case .choice(let words, let selected) = entry.kind, words.indices.contains(selected) else { return }

        let word = words[selected]
        draw(word, at: [left + Self.entryWidth - font.width(of: word), y], color: color, on: &canvas)
    }

    private func paintNote(_ note: String, on canvas: inout ScreenCanvas) {
        let top = Self.listTop + Self.spacing * (Self.visibleRows - Self.noteRows)
        paintLine(at: top + Self.spacing / 2, on: &canvas)
        for (index, line) in noteLines(note).enumerated() {
            draw(line, at: [Self.margin, top + Self.spacing * (index + 1)], color: .gray, on: &canvas)
        }
    }

    func noteLines(_ note: String) -> [String] { font.lines(of: note, room: Self.columns - 2 * Self.margin) }

    private func paintLine(at y: Int, on canvas: inout ScreenCanvas) {
        canvas.line(
            from: Self.place([Self.margin, y]), to: Self.place([Self.columns - Self.margin, y]), Self.silver,
            Self.bronze)
    }

    private func draw(_ text: String, at place: SIMD2<Int>, color: TextColor, on canvas: inout ScreenCanvas) {
        font.draw(text, at: Self.place(place) &+ MenuFont.middle, color: color, on: &canvas)
    }

    /// From the upper left corner of the pane to its middle, from where a canvas counts.
    private static func place(_ point: SIMD2<Int>) -> SIMD2<Int> { point &- [columns / 2, rows / 2] }
}
