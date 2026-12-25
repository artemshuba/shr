import SH1Assets
import SH1Game
import simd

/// Draws the inventory as Gfx_ItemScreens_DrawInit does. The places are half lines from the middle of the picture, and
/// the numbers are those of the PAL release.
@MainActor
final class InventoryPainter {
    private typealias Corner = ScreenCanvas.Corner

    /// Half lines.
    static let rows = 480
    /// How far the color of the scan reaches up from where it is full.
    private static let glowRise = 32
    /// The light of the newest frame, and what each older one has less. The last one of the trail is black but for its
    /// blue.
    private static let frameLight = 96, frameStep = 32
    /// Pictures that the arrows take for one round.
    private static let arrowRound = 32
    /// Where the name and the description of a thing begin.
    private static let nameRow = 200, textPlace = SIMD2(30, 232)

    private let assets: MenuAssets
    private let font: MenuFont
    private let portrait: ScreenCanvas.Texture
    private let items: MenuItemPainter
    /// The picture that has been looked at last.
    private var look: (item: StoryItem, picture: ScreenCanvas.Texture)?

    init(_ assets: MenuAssets, font: MenuFont) {
        self.assets = assets
        self.font = font
        portrait = ScreenCanvas.Texture(assets.portrait)
        items = MenuItemPainter { assets.model(of: $0) }
    }

    func paint(_ screen: InventoryScreen, on canvas: inout ScreenCanvas) {
        paintHealth(screen.scan, on: &canvas)
        // It hides what the sweep leaves above the portrait.
        canvas.fill([-150, -256], [-50, -196], .zero)
        items.paint(screen, on: &canvas)
        paintFrames(screen, on: &canvas)
        paintLook(screen, on: &canvas)

        if screen.selection == .item { paintArrows(screen, on: &canvas) }
        paintDoubledLines(screen, on: &canvas)
        if screen.hasBars { paintBars(screen, on: &canvas) }
        paintCommands(screen, on: &canvas)
        paintWords(screen, on: &canvas)
    }

    // MARK: - Harry

    /// Gfx_Inventory_HealthStatusDraw. The color of the scan shows through the holes in the portrait.
    private func paintHealth(_ scan: HealthScan, on canvas: inout ScreenCanvas) {
        if let glow = scan.glow {
            let color = SIMD3<Float>(glow.color)
            for end in [glow.top - Self.glowRise, glow.bottom] {
                fade(from: glow.top, to: end, columns: (-136, -56), color, blend: .opaque, on: &canvas)
            }
        }

        let place = SIMD2<Float>(-138, -200), size = SIMD2(Float(portrait.width), Float(portrait.height))
        canvas.draw(portrait, at: place, size: size, from: .zero, extent: size)
        for row in [scan.row, scan.noise].compactMap({ $0 }) {
            // The strip is two pixels to the right of its place.
            canvas.draw(
                portrait, at: [place.x + 2, place.y + Float(row)], size: [size.x, 2], from: [0, Float(row)],
                extent: [size.x, 2])
        }
        fade(
            from: scan.shade, to: scan.shade + 30, columns: (-136, -54), SIMD3(repeating: 255), blend: .subtract,
            on: &canvas)
    }

    /// A color that gets black towards the second row.
    private func fade(
        from start: Int, to end: Int, columns: (Float, Float), _ color: SIMD3<Float>, blend: ScreenCanvas.Blend,
        on canvas: inout ScreenCanvas
    ) {
        canvas.quad(
            [
                Corner(point: [columns.0, Float(start)], color: color),
                Corner(point: [columns.0, Float(end)], color: .zero),
                Corner(point: [columns.1, Float(start)], color: color),
                Corner(point: [columns.1, Float(end)], color: .zero),
            ], blend: blend)
    }

    // MARK: - Frames

    /// Up and down between 0 and 63.
    private static func pulse(_ frame: Int) -> Int {
        let time = frame % 128
        return time < 64 ? time : 127 - time
    }

    private static func frameColor(_ age: Int) -> SIMD3<Float> {
        let gray = Float(frameLight - frameStep * age)
        return [gray, gray, 255]
    }

    /// Gfx_Inventory_2dBackgroundDraw
    private func paintFrames(_ screen: InventoryScreen, on canvas: inout ScreenCanvas) {
        if let corner = screen.frames.corner {
            let shift = Float(Self.pulse(screen.frame))
            let first = SIMD3<Float>(176 - shift, 176 - shift, 255), last = SIMD3<Float>(112 + shift, 112 + shift, 255)
            let low = corner.frame.low, high = corner.frame.high, half = corner.size / 2
            let lines: [(SIMD2<Int>, SIMD2<Int>)] = [
                (high, [0, -half.y]), (high &- [0, 1], [-half.x, 0]), (high, [-half.x, 0]),
                (low, [0, half.y]), (low &- [0, 1], [half.x, 0]), (low, [half.x, 0]),
            ]
            for (start, way) in lines {
                canvas.line(from: start, to: start &+ way, first, last)
            }
        }
        for (age, frame) in screen.frames.trail.enumerated().reversed() {
            let color = Self.frameColor(age), low = frame.low, high = frame.high
            let lines: [(SIMD2<Int>, SIMD2<Int>)] = [
                ([high.x, low.y], low), (high, [high.x, low.y]), ([low.x, high.y], high), (low, [low.x, high.y]),
            ]
            for (start, end) in lines {
                canvas.line(from: start, to: end, color, color)
            }
        }
    }

    /// The horizontal lines of the frames once more, one row below.
    private func paintDoubledLines(_ screen: InventoryScreen, on canvas: inout ScreenCanvas) {
        for (age, frame) in screen.frames.trail.enumerated().reversed() {
            let color = Self.frameColor(age)
            for row in [frame.low.y + 1, frame.high.y + 1] {
                canvas.line(from: [frame.low.x, row], to: [frame.high.x, row], color, color)
            }
        }
    }

    private func paintArrows(_ screen: InventoryScreen, on canvas: inout ScreenCanvas) {
        let time = Float(screen.frame % Self.arrowRound * 8), tip = SIMD3<Float>(repeating: 255 - time)
        for (point, base) in [(60, 52), (52, 44), (-52, -44), (-60, -52)] as [(Float, Float)] {
            canvas.triangle(
                Corner(point: [point, 12], color: tip), Corner(point: [base, 4], color: SIMD3(repeating: time)),
                Corner(point: [base, 20], color: SIMD3(repeating: time)), blend: .add)
        }
    }

    // MARK: - Bars and words

    /// The bars behind the words above and below. The one that is selected changes its color.
    private func paintBars(_ screen: InventoryScreen, on canvas: inout ScreenCanvas) {
        let selected: SIMD2<Int>? =
            switch screen.selection {
            case .hand: [1, 0]
            case .exit: [1, 1]
            case .options: [0, 1]
            case .map: [2, 1]
            case .itemCommand, .handCommand: [2, 0]
            case .health: [0, 0]
            case .item, .look: nil
            }
        for row in 0..<2 {
            for column in 0..<3 {
                let isSelected = screen.isSettled && selected == [column, row]
                let color = Self.barColor(screen.difficulty, pulse: isSelected ? Self.pulse(screen.frame) : nil)
                let left = Float(-140 + column * 96), top = row == 0 ? -208 : 208
                paintBar(columns: (left, left + 88), top: top, color, on: &canvas)
            }
        }
    }

    private static func barColor(_ difficulty: CombatDifficulty, pulse: Int?) -> SIMD3<Float> {
        /// Bright in the middle of the bar, and what changes with the pulse.
        let main: Float = 192, second: Float = 128
        let rising = pulse.map { Float($0 * 3) } ?? 0, falling = pulse.map { Float($0) + second } ?? second
        return switch difficulty {
        case .easy: [falling, main, rising]
        case .normal: [rising, falling, main]
        case .hard: [falling, rising, main]
        }
    }

    /// Two halves of six rows, black at the outer edges.
    private func paintBar(
        columns: (Float, Float), top: Int, _ color: SIMD3<Float>, on canvas: inout ScreenCanvas
    ) {
        fade(from: top + 6, to: top, columns: columns, color, blend: .opaque, on: &canvas)
        fade(from: top + 6, to: top + 12, columns: columns, color, blend: .opaque, on: &canvas)
    }

    /// Gfx_Inventory_CmdOptionsDraw
    private func paintCommands(_ screen: InventoryScreen, on canvas: inout ScreenCanvas) {
        guard let box = screen.commands else { return }

        let words: [MenuWord] =
            switch box.command {
            case .heal, .use: [.use]
            case .equip: [.equip]
            case .unequip: [.unequip]
            case .equipOrReload: [.equip, .reload]
            case .unequipOrReload: [.unequip, .reload]
            case .switchOnOrOff: [.on, .off]
            case .reload: [.reload]
            case .look: [.look]
            case .useOrLook: [.use, .look]
            case .none, .empty: []
            }
        let shift = words.count == 2 ? -8 : 0
        if let line = box.line {
            paintBar(columns: (56, 136), top: -162 + shift + line * 16, [0, 192, 64], on: &canvas)
        }
        for (index, word) in words.enumerated() {
            font.draw(
                assets[word], at: [222, -50 + shift + index * 16], color: box.line == nil ? .black : .white,
                on: &canvas)
        }
    }

    private func paintWords(_ screen: InventoryScreen, on canvas: inout ScreenCanvas) {
        for (word, place) in [
            (.equipment, [118, -96]), (.exit, [144, 320]), (.options, [36, 320]), (.map, [240, 320]),
            (.command, [218, -96]), (.status, [40, -96]),
        ] as [(MenuWord, SIMD2<Int>)] {
            font.draw(assets[word], at: place, on: &canvas)
        }

        if let rounds = screen.roundsInHand {
            font.drawTimes(at: [165, 22], on: &canvas)
            font.draw(rounds, at: [rounds < 10 ? 188 : 178, 22], on: &canvas)
        }
        if let note = screen.mapNote {
            font.draw(assets[note == .missing ? .noMap : .tooDarkForMap], at: Self.textPlace, on: &canvas)
        }
        if let item = screen.note.item { paintNote(screen, item, on: &canvas) }
    }

    /// Gfx_Inventory_ItemDescriptionDraw
    private func paintNote(_ screen: InventoryScreen, _ item: StoryItem, on canvas: inout ScreenCanvas) {
        let row = Self.nameRow
        if let text = assets.texts[item] {
            font.draw(text.name, at: [22, row], length: screen.note.nameLength, on: &canvas)
        }
        switch item {
        case .flashlight: font.draw(assets[screen.isFlashlightOn ? .isOn : .isOff], at: [208, row], on: &canvas)
        case .radio: font.draw(assets[screen.isRadioOn ? .isOn : .isOff], at: [208, row], on: &canvas)
        case .hyperBlaster: font.draw(assets[.isUsable], at: [192, row], on: &canvas)
        case _ where item.group == .medicine || item.group == .gun || item.group == .ammunition:
            let count = screen.count(of: item), left = count >= 100 ? 246 : count >= 10 ? 256 : 266
            font.drawTimes(at: [left, row], on: &canvas)
            font.draw(count, at: [left + 14, row], on: &canvas)
        default: break
        }

        switch screen.note.line {
        case .text(let length)?:
            font.draw(assets.texts[item]?.description ?? "", at: Self.textPlace, length: length, on: &canvas)
        case .cannotUse?: font.draw(assets[.cannotUse], at: Self.textPlace, on: &canvas)
        case .tooDark?: font.draw(assets[.tooDarkForItem], at: Self.textPlace, on: &canvas)
        case nil: break
        }
    }

    // MARK: - The picture of a thing

    /// The picture that "Look" opens, and the flash that comes before and after it.
    private func paintLook(_ screen: InventoryScreen, on canvas: inout ScreenCanvas) {
        guard let item = screen.lookedAt, let frame = screen.frames.trail.last else { return }

        let time = screen.lookTime, middle = 33
        let low = SIMD2<Float>(frame.low), high = SIMD2<Float>(frame.high)
        if (time >= middle) != screen.isClosingLook, let picture = picture(of: item) {
            canvas.draw(
                picture, at: low, size: high - low, from: .zero,
                extent: [Float(picture.width), Float(picture.height)])
        }

        // The corners flash one after another.
        let light: [Int] =
            time < middle
            ? [(16, 16), (32, 8), (8, 32), (16, 16)].map { time >= $0.0 ? 254 : time * $0.1 }
            : [(48, 16), (64, 8), (40, 32), (48, 16)].map { max(0, $0.0 - time) * $0.1 }
        let points = [low + [1, 2], [low.x + 1, high.y], [high.x, low.y + 2], high]
        canvas.quad(
            zip(points, light).map { Corner(point: $0, color: SIMD3(repeating: Float($1))) }, blend: .add)
    }

    private func picture(of item: StoryItem) -> ScreenCanvas.Texture? {
        if let look, look.item == item { return look.picture }

        guard let picture = assets.picture(of: item).map(ScreenCanvas.Texture.init) else { return nil }

        look = (item, picture)
        return picture
    }
}
