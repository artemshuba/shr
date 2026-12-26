import Foundation
import SH1Assets
import SH1Game
import simd

/// Draws the list of saves: SaveScreen_ScreenDraw. The places are pixels from the middle of the picture.
///
/// The numbers of the second slot are ``column`` pixels to the right. Nothing is ever in it.
@MainActor
final class SavePainter {
    private typealias Corner = ScreenCanvas.Corner
    private typealias Quad = [SIMD2<Float>]

    /// The save screen has half as many lines as the inventory.
    static let rows = 240
    /// SLOT_COLUMN_OFFSET and SLOT_ROW_OFFSET
    private static let column = 150, row = 20
    /// What lightens the picture behind the boxes.
    private static let veil = SIMD3<Float>(repeating: 48)
    private static let gray = SIMD3<Float>(repeating: 160)
    /// The lists of the original count from the upper left corner of a scroll bar.
    private static let bar = SIMD2<Float>(-139, -60)
    /// Each file on a card has a color of its own.
    private static let fileColors: [SIMD3<Float>] = [
        [32, 160, 32], [96, 160, 32], [160, 160, 32], [160, 128, 32], [160, 96, 32], [160, 32, 32], [160, 32, 96],
        [160, 32, 128], [160, 32, 160], [128, 32, 160], [96, 32, 160], [32, 32, 160], [32, 64, 160], [32, 96, 160],
        [32, 160, 160],
    ]

    private let texts: SaveTexts
    private let font: MenuFont
    private let background: ScreenCanvas.Texture

    init(_ texts: SaveTexts, background: DiscPicture, font: MenuFont) {
        self.texts = texts
        self.font = font
        self.background = ScreenCanvas.Texture(background)
    }

    func paint(_ screen: SaveScreen, on canvas: inout ScreenCanvas) {
        let size = SIMD2(Float(background.width), Float(background.height))
        canvas.draw(background, at: -size / 2, size: size, from: .zero, extent: size)
        paintDetailsBox(on: &canvas)
        for (word, left) in [(.firstSlot, 59), (.secondSlot, 59 + Self.column)] as [(SaveTexts.Word, Int)] {
            font.draw(texts[word], at: [left, 16], on: &canvas)
        }

        if screen.rows == [.noData] {
            paintStatus(.noData, at: [38, 90], slot: 0, on: &canvas)
        } else {
            paintList(screen, on: &canvas)
        }
        paintStatus(.notInserted, at: [22, 82], slot: 1, on: &canvas)
        paintBottom(screen, on: &canvas)
    }

    /// The light of whatever is selected, between 32 and 96.
    private static func glow(_ frame: Int) -> SIMD3<Float> {
        let time = frame % 64, level = Float(time < 32 ? time * 2 + 32 : 96 - (time - 32) * 2)
        return [level, level, 32]
    }

    private static func corners(
        _ quad: Quad, _ first: SIMD3<Float>, _ second: SIMD3<Float> = .zero
    ) -> [Corner] {
        zip(quad, [first, second, first, second]).map { Corner(point: $0, color: $1) }
    }

    // MARK: - The list

    private func paintList(_ screen: SaveScreen, on canvas: inout ScreenCanvas) {
        canvas.fill([-139, -81], [-9, 37], Self.veil, blend: .add)
        paintScrollBar(screen, on: &canvas)
        paintSlotFrame(on: &canvas)

        let top = Float((screen.selected - screen.hidden) * Self.row - 62)
        canvas.fill([-130, top], [-10, top + 19], Self.glow(screen.frame), blend: .add)

        let visible = screen.hidden..<min(screen.hidden + SaveScreen.visibleRows, screen.rows.count)
        for index in visible { paintFrame(of: index, in: screen, on: &canvas) }
        for index in visible { paintName(of: index, in: screen, on: &canvas) }
        if let place = screen.rows[screen.selected].place {
            font.draw(texts[.file], at: [32, 35], on: &canvas)
            font.draw(place.file + 1, at: [82, 35], on: &canvas)
        }
        paintFlash(screen, on: &canvas)
    }

    /// SaveScreen_NavigationDraw
    private func paintScrollBar(_ screen: SaveScreen, on canvas: inout ScreenCanvas) {
        let height: Float = 96, bar = Self.bar
        for side in [0, 8] as [Float] {
            canvas.quad(
                [[side, 0], [side, height], [4, 0], [4, height]].enumerated().map { index, point in
                    Corner(point: bar + point, color: SIMD3(repeating: index < 2 ? 32 : 128))
                })
        }
        for (tip, base) in [(-1, 7), (96, 88)] as [(Float, Float)] {
            // The upper arrow is wider by a pixel.
            let left: Float = tip < 0 ? -1 : 0
            canvas.triangle(
                Corner(point: bar + [4, tip], color: Self.gray), Corner(point: bar + [left, base], color: Self.gray),
                Corner(point: bar + [8, base], color: Self.gray))
        }

        // What the slider can move by, and how high it is for so many rows.
        let way = 79, count = screen.rows.count
        let top = Float(screen.selected * way / count + 8), size = Float(Self.sliderHeight(for: count))
        canvas.fill(bar + [0, top], bar + [8, top + size], SIMD3(repeating: 80))
        canvas.fill(bar + [1, top + 1], bar + [7, top + size - 1], SIMD3(repeating: 112))
    }

    /// THUMB_Y_OFFESTS
    private static func sliderHeight(for count: Int) -> Int {
        let heights = [79, 40, 27, 20, 16, 14, 12, 10, 9, 8, 8, 7, 7, 6, 6, 5, 5, 5, 5]
        // The last count for four rows. All others have three.
        let fourRows = 50
        return heights.indices.contains(count - 1) ? heights[count - 1] : count <= fourRows ? 4 : 3
    }

    /// SaveScreen_SlotBorder: a green line two pixels wide, open at the top, with a glow on both sides.
    private func paintSlotFrame(on canvas: inout ScreenCanvas) {
        let glows: [Quad] = [
            [[-106, -88], [-106, -92], [-146, -88], [-150, -92]],
            [[-106, -87], [-106, -83], [-146, -87], [-142, -83]],
            [[-42, -88], [-42, -92], [-2, -88], [2, -92]], [[-42, -87], [-42, -83], [-2, -87], [-6, -83]],
            [[-146, -88], [-150, -92], [-146, 42], [-150, 46]], [[-145, -87], [-141, -83], [-145, 41], [-141, 37]],
            [[-2, -88], [2, -92], [-2, 42], [2, 46]], [[-3, -87], [-7, -83], [-3, 41], [-7, 37]],
            [[-146, 42], [-150, 46], [-2, 42], [2, 46]], [[-145, 41], [-141, 37], [-3, 41], [-7, 37]],
        ]
        for quad in glows { canvas.quad(Self.corners(quad, [0, 128, 0]), blend: .add) }

        let green = SIMD3<Float>(0, 255, 0)
        let lines: [(SIMD2<Int>, SIMD2<Int>)] = [
            ([-107, -88], [-146, -88]), ([-107, -87], [-146, -87]), ([-42, -88], [-2, -88]), ([-42, -87], [-2, -87]),
            ([-146, -88], [-146, 42]), ([-145, -87], [-145, 41]), ([-2, -88], [-2, 42]), ([-3, -87], [-3, 41]),
            ([-146, 42], [-2, 42]), ([-145, 41], [-3, 41]),
        ]
        for line in lines { canvas.line(from: line.0, to: line.1, green, green) }
    }

    /// SaveScreen_SaveBorderDraw: one frame around all saves of a file, with corners at its ends.
    private func paintFrame(of index: Int, in screen: SaveScreen, on canvas: inout ScreenCanvas) {
        guard let place = screen.rows[index].place else { return }

        let line = index - screen.hidden, top = line * Self.row - 62, left = -131, right = -11
        let color = Self.fileColors[place.file], isInside = line > 0 && place.index > 0
        if !isInside { canvas.line(from: [left, top], to: [right, top], color, color) }
        canvas.line(from: [left, top + 19], to: [right, top + 19], color, color)
        for column in [left, right] {
            // The line begins where the one above has ended.
            canvas.line(from: [column, isInside ? top - 1 : top], to: [column, top + 18], color, color)
        }

        let next = screen.rows.indices.contains(index + 1) ? screen.rows[index + 1].place : nil
        let ends = (place.index == 0 ? [top] : []) + (next?.file != place.file ? [top + 16] : [])
        for row in ends {
            for column in [left, left + 117] {
                let low = SIMD2(Float(column), Float(row))
                canvas.fill(low, low + 4, color)
            }
        }
    }

    private func paintName(of index: Int, in screen: SaveScreen, on canvas: inout ScreenCanvas) {
        let row = (index - screen.hidden) * Self.row + 53
        switch screen.rows[index] {
        case .save(let record, _):
            guard texts.places.indices.contains(record.place) else { return }

            let name = texts.places[record.place]
            font.draw(
                name.name, at: [90 - name.width / 2, row], color: record.isNextFear ? .gold : .white, on: &canvas)
        case .newSave: font.draw(texts[.newSave], at: [6, row], on: &canvas)
        case .newFile: font.draw(texts[.newFile], at: [6, row], on: &canvas)
        case .noData: break
        }
    }

    /// SaveScreen_SaveFlash
    private func paintFlash(_ screen: SaveScreen, on canvas: inout ScreenCanvas) {
        guard let saved = screen.savedRow, (0..<SaveScreen.visibleRows).contains(saved - screen.hidden) else { return }

        let share = Float(screen.flash) / Float(SaveScreen.flashLength), top = Float((saved - screen.hidden) * Self.row)
        let light = 255 * (1 - sin(share * .pi / 2))
        canvas.fill([-130, top - 62], [-11, top - 43], SIMD3(repeating: light), blend: .add)
    }

    // MARK: - Boxes

    /// SaveScreen_SlotStatusMsgDraw: a red box says what is wrong with a slot.
    private func paintStatus(
        _ word: SaveTexts.Word, at place: SIMD2<Int>, slot: Int, on canvas: inout ScreenCanvas
    ) {
        let shift = slot * Self.column, side = Float(shift)
        canvas.fill([side - 142, -33], [side - 6, 0], Self.veil, blend: .add)

        let glows: [Quad] = [
            [[-144, -36], [-148, -40], [-4, -36], [0, -40]], [[-144, 2], [-148, 6], [-4, 2], [0, 6]],
            [[-144, -36], [-148, -40], [-144, 2], [-148, 6]], [[-4, -36], [0, -40], [-4, 2], [0, 6]],
        ]
        for quad in glows { canvas.quad(Self.corners(quad.map { $0 + [side, 0] }, [127, 0, 0]), blend: .add) }

        let red = SIMD3<Float>(255, 0, 0)
        let lines: [(SIMD2<Int>, SIMD2<Int>)] = [
            ([-144, -36], [-4, -36]), ([-144, 2], [-4, 2]), ([-144, -36], [-144, 2]), ([-4, -36], [-4, 2]),
        ]
        for line in lines { canvas.line(from: line.0 &+ [shift, 0], to: line.1 &+ [shift, 0], red, red) }
        font.draw(texts[word], at: [place.x + shift, place.y], on: &canvas)
    }

    /// SaveScreen_RectSaveInfoDraw: the box at the bottom, which lacks two of its corners.
    private func paintDetailsBox(on canvas: inout ScreenCanvas) {
        let low = SIMD2(-136, 60), high = SIMD2(136, 100), cut = 8
        canvas.fill(SIMD2<Float>(low), SIMD2<Float>(high), Self.veil, blend: .add)
        let corners: [[SIMD2<Int>]] = [
            [[high.x, low.y], [high.x - cut, low.y], [high.x, low.y + cut]],
            [[low.x, high.y], [low.x + cut, high.y], [low.x, high.y - cut]],
        ]
        for corner in corners.map({ $0.map { Corner(point: SIMD2<Float>($0), color: Self.veil) } }) {
            canvas.triangle(corner[0], corner[1], corner[2], blend: .subtract)
        }

        let points: [SIMD2<Int>] = [
            low, [high.x - cut, low.y], [high.x, low.y + cut], high, [low.x + cut, high.y], [low.x, high.y - cut],
        ]
        let silver = SIMD3<Float>(repeating: 176), gold = SIMD3<Float>(160, 128, 64)
        for index in points.indices {
            let colors = index.isMultiple(of: 2) ? (silver, gold) : (gold, silver)
            canvas.line(from: points[index], to: points[(index + 1) % points.count], colors.0, colors.1)
        }
    }

    // MARK: - The box at the bottom

    private func paintBottom(_ screen: SaveScreen, on canvas: inout ScreenCanvas) {
        if let overwrites = screen.overwrites {
            canvas.fill(
                overwrites ? [-66, 82] : [18, 82], overwrites ? [-18, 98] : [66, 98], Self.glow(screen.frame),
                blend: .add)
            font.draw(texts[.overwrites], at: [70, 178], on: &canvas)
            font.draw(texts[.answers], at: [104, 196], on: &canvas)
        } else if let message = screen.message {
            // The words and how wide they are.
            let (word, width): (SaveTexts.Word, Int) =
                switch message {
                case .isSaving: (.isSaving, 107)
                case .finishedSaving: (.finishedSaving, 136)
                case .isLoading: (.isLoading, 114)
                case .finishedLoading: (.finishedLoading, 143)
                }
            font.draw(texts[word], at: [160 - width / 2, 186], on: &canvas)
        } else if screen.showsDetails {
            paintDetails(of: screen.rows[screen.selected], on: &canvas)
        }
    }

    /// SaveScreen_ElementInfoDraw
    private func paintDetails(of row: SaveScreen.Row, on canvas: inout ScreenCanvas) {
        if case .newFile = row { font.draw(texts[.needsBlock], at: [66, 178], on: &canvas) }
        guard case .save(let record, let place) = row else { return }

        let first = 178, second = 196, number = place.index + 1
        font.draw(texts[.data], at: [40, first], on: &canvas)
        font.draw(number, at: [number < 10 ? 97 : 92, first], on: &canvas)
        font.draw(texts[.save], at: [40, second], on: &canvas)
        let count = min(record.count, 999)
        font.draw(count, at: [count < 10 ? 97 : 92, second], on: &canvas)

        font.draw(texts[.time], at: [128, first], on: &canvas)
        let time = Int(record.seconds), hours = time / 3600
        let missing = hours < 10 ? 2 : hours < 100 ? 1 : 0
        var end = font.draw(hours, at: [176 + missing * 10, first], on: &canvas)
        font.draw(texts[.colon], at: end, on: &canvas)
        end = font.draw(time / 60 % 60, at: [time / 60 % 60 < 10 ? 230 : 220, first], on: &canvas)
        font.draw(texts[.colon], at: end, on: &canvas)
        font.draw(time % 60, at: [time % 60 < 10 ? 264 : 254, first], on: &canvas)
    }
}
