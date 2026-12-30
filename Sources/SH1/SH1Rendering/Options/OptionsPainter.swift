import Foundation
import SH1Assets
import SH1Game
import simd

/// Draws the options. The places are pixels from the middle of the picture, and those of texts are as the original
/// counts them.
///
/// The PAL original shows 256 rows of them, and the last ones hold the pages that it does not have.
@MainActor
final class OptionsPainter {
    typealias Corner = ScreenCanvas.Corner

    /// What a page with a list shows, but for the arrows.
    private struct ListState: Equatable {
        let page: OptionsScreen.Page
        let cursor: OptionCursor
        let options: GameOptions
        let pages: [SettingsPage]
        let choosesLanguage, isFine: Bool

        init(_ screen: OptionsScreen, isFine: Bool) {
            page = screen.page
            cursor = screen.cursor
            options = screen.options
            pages = screen.pages
            choosesLanguage = screen.choosesLanguage
            self.isFine = isFine
        }
    }

    static let rows = 256
    /// How far up the main page moves so that two more entries fit under those of the original.
    private static let lift = 12
    /// OPTION.TIM has fewer rows than the picture.
    private static let shade = SIMD3<Float>(repeating: 96)
    /// Where the two shadows at the edges begin and end.
    private static let upperShade: (dark: Float, clear: Float) = (-128, -96)
    private static let lowerShade: (dark: Float, clear: Float) = (128, 72)

    let assets: OptionAssets
    let font: MenuFont
    let list: OptionListPainter
    private let background: ScreenCanvas.Texture
    private let letters: ScreenCanvas.Texture
    private let buttons: [ScreenCanvas.Texture]
    /// The portrait behind the lists, for ``ScreenCanvas/isFine``.
    private var portraits = [Bool: ScreenCanvas]()
    /// The last list. A picture takes longer to draw than it shows, and most of the time only the arrows change.
    private var lastList: (state: ListState, canvas: ScreenCanvas, arrowRows: Range<Int>?)?

    init(_ assets: OptionAssets) {
        self.assets = assets
        font = MenuFont(assets.font)
        list = OptionListPainter(font: font)
        background = ScreenCanvas.Texture(assets.background)
        letters = ScreenCanvas.Texture(assets.letters)
        buttons = assets.buttons.map { ScreenCanvas.Texture($0) }
    }

    /// - Parameter isFine: Whether the picture has more pixels than the original.
    func picture(of screen: OptionsScreen, isFine: Bool) -> MenuPainter.Picture {
        var canvas: ScreenCanvas
        switch screen.page {
        case .main, .extra, .settings: canvas = list(of: screen, isFine: isFine)
        case .brightness, .pad, .position: canvas = Self.emptyCanvas(isFine: isFine)
        }
        switch screen.page {
        case .main, .extra, .settings: break
        case .brightness: paintBrightness(screen, on: &canvas)
        case .pad(let page): paint(page, of: screen, on: &canvas)
        case .position(let page): paint(page, of: screen, on: &canvas)
        }
        return MenuPainter.Picture(width: canvas.width, height: canvas.height, rgba: canvas.rgba)
    }

    private static func emptyCanvas(isFine: Bool) -> ScreenCanvas {
        ScreenCanvas(rows: rows, scale: isFine ? [4, 4] : [1, 1])
    }

    // MARK: - Lists

    private func list(of screen: OptionsScreen, isFine: Bool) -> ScreenCanvas {
        let portrait = portrait(isFine: isFine), state = ListState(screen, isFine: isFine)
        guard let lastList, lastList.state == state else {
            var canvas = portrait
            let arrowRows = paintList(screen, on: &canvas)
            lastList = (state, canvas, arrowRows)
            return canvas
        }

        var canvas = lastList.canvas
        if let rows = lastList.arrowRows {
            canvas.repaint(rows, over: portrait) { _ = paintList(screen, on: &$0) }
        }
        return canvas
    }

    /// - Returns: The rows that change with every picture.
    private func paintList(_ screen: OptionsScreen, on canvas: inout ScreenCanvas) -> Range<Int>? {
        switch screen.page {
        case .main: paintMain(screen, on: &canvas)
        case .extra: paintExtra(screen, on: &canvas)
        case .settings(let index): paint(screen.pages[index], of: screen, on: &canvas)
        case .brightness, .pad, .position: nil
        }
    }

    private func portrait(isFine: Bool) -> ScreenCanvas {
        if let portrait = portraits[isFine] { return portrait }

        var canvas = Self.emptyCanvas(isFine: isFine)
        paintBackground(on: &canvas)
        portraits[isFine] = canvas
        return canvas
    }

    /// Options_Menu_BackgroundDraw
    private func paintBackground(on canvas: inout ScreenCanvas) {
        let size = SIMD2(Float(background.width), Float(background.height))
        canvas.draw(background, at: -size / 2, size: size, from: .zero, extent: size)

        let side = Float(ScreenCanvas.columns) / 2
        for (dark, clear) in [Self.upperShade, Self.lowerShade] {
            canvas.quad(
                [
                    Corner(point: [-side, dark], color: Self.shade), Corner(point: [-side, clear], color: .zero),
                    Corner(point: [side, dark], color: Self.shade), Corner(point: [side, clear], color: .zero),
                ], blend: .subtract)
        }
    }

    // MARK: - The main page

    private func paintMain(_ screen: OptionsScreen, on canvas: inout ScreenCanvas) -> Range<Int>? {
        let options = screen.options, others = screen.listedPages, lift = others.isEmpty ? 0 : Self.lift
        for (index, volume) in [options.musicVolume, options.effectsVolume].enumerated() {
            paintVolume(volume, row: index, lift: lift, on: &canvas)
        }

        var rows = OptionEntry.allCases.map { entry in
            let (word, width) = Self.word(for: entry), isOff = entry == .language && !screen.choosesLanguage
            return OptionListPainter.Row(
                title: assets[word], width: width, value: value(of: entry, options),
                arrows: Self.arrows(of: entry, screen), color: isOff ? .gray : .white)
        }
        rows += others.map { list.row($0.title) }
        return list.paint(
            rows, title: (assets[.title], 121), top: OptionListPainter.mainTop - lift, screen, on: &canvas)
    }

    private static func word(for entry: OptionEntry) -> (OptionWord, width: Int) {
        switch entry {
        case .exit: (.exit, 59)
        case .brightness: (.brightness, 169)
        case .controller: (.controller, 174)
        case .screenPosition: (.screenPosition, 156)
        case .vibration: (.vibration, 104)
        case .autoLoad: (.autoLoad, 112)
        case .sound: (.sound, 75)
        case .musicVolume: (.musicVolume, 129)
        case .effectsVolume: (.effectsVolume, 112)
        case .language: (.language, 107)
        }
    }

    /// The tips of the arrows beside a value.
    private static func arrows(of entry: OptionEntry, _ screen: OptionsScreen) -> (left: Int, right: Int)? {
        switch entry {
        case .exit, .brightness, .controller, .screenPosition: nil
        case .vibration, .autoLoad: (40, 96)
        case .sound: (19, 124)
        case .musicVolume, .effectsVolume: (12, 131)
        case .language: screen.choosesLanguage ? (22, 121) : nil
        }
    }

    private func value(of entry: OptionEntry, _ options: GameOptions) -> (String, x: Int)? {
        switch entry {
        case .exit, .brightness, .controller, .screenPosition, .musicVolume, .effectsVolume: nil
        case .vibration: options.vibrates ? (assets[.on], 216) : (assets[.off], 214)
        case .autoLoad: options.loadsAtOnce ? (assets[.on], 216) : (assets[.off], 214)
        case .sound: options.isMono ? (assets[.mono], 194) : (assets[.stereo], 206)
        case .language:
            switch options.language {
            case .english: (assets[.english], 200)
            case .german: (assets[.german], 201)
            case .french: (assets[.french], 203)
            case .spanish: (assets[.spanish], 199)
            case .italian: (assets[.italian], 203)
            }
        }
    }

    /// Options_MainOptionsMenu_VolumeBarDraw: 16 notches, each with a frame.
    private func paintVolume(_ volume: Int, row: Int, lift: Int, on canvas: inout ScreenCanvas) {
        let notches = 16, notchValue = 8, spacing = 6
        for notch in 0..<notches {
            for inset in 0...1 {
                let light = inset * 64
                let level =
                    if notch < volume / notchValue {
                        160 + light
                    } else if notch > volume / notchValue {
                        64 + light
                    } else {
                        volume % notchValue * 12 + 64 + light
                    }
                let left = 24 + spacing * notch, top = 48 + 16 * row - lift
                canvas.fill(
                    SIMD2(Float(left + inset), Float(top + inset)),
                    SIMD2(Float(left + 5 - inset), Float(top + 13 - inset)), SIMD3(repeating: Float(level)))
            }
        }
    }

    // MARK: - The other lists

    private func paintExtra(_ screen: OptionsScreen, on canvas: inout ScreenCanvas) -> Range<Int>? {
        let rows = ExtraOptionEntry.allCases.prefix(screen.count).map { entry in
            let (word, width, left, right) = Self.layout(of: entry)
            return OptionListPainter.Row(
                title: assets[word], width: width, value: value(of: entry, screen.options), arrows: (left, right))
        }
        return list.paint(
            rows, title: (assets[.extraTitle], 86), top: OptionListPainter.extraTop, screen, on: &canvas)
    }

    private static func layout(of entry: ExtraOptionEntry) -> (OptionWord, width: Int, left: Int, right: Int) {
        switch entry {
        case .weaponControl: (.weaponControl, 157, 38, 120)
        case .bloodColor: (.bloodColor, 126, 38, 120)
        case .viewControl: (.viewControl, 135, 35, 123)
        case .retreatTurn: (.retreatTurn, 135, 35, 123)
        case .movement: (.movement, 157, 35, 123)
        case .autoAiming: (.autoAiming, 130, 51, 107)
        case .viewMode: (.viewMode, 112, 24, 131)
        case .bulletFactor: (.bulletFactor, 134, 57, 104)
        }
    }

    private func value(of entry: ExtraOptionEntry, _ options: GameOptions) -> (String, x: Int) {
        func direction(_ isReversed: Bool) -> (String, x: Int) {
            isReversed ? (assets[.reverse], 206) : (assets[.normal], 210)
        }

        switch entry {
        case .weaponControl: return options.holdsToAim ? (assets[.press], 217) : (assets[.switch], 212)
        case .bloodColor:
            return switch options.bloodColor {
            case .normal: (assets[.normal], 210)
            case .green: (assets[.green], 214)
            case .violet: (assets[.violet], 214)
            case .black: (assets[.black], 217)
            }
        case .viewControl: return direction(options.reversesView)
        case .retreatTurn: return direction(options.reversesRetreat)
        case .movement: return direction(options.reversesRun)
        case .autoAiming: return options.aimsForPlayer ? (assets[.on], 228) : (assets[.off], 226)
        case .viewMode: return options.usesSelfView ? (assets[.selfView], 200) : (assets[.normal], 210)
        case .bulletFactor: return (assets.bulletFactors[options.bulletFactor], 230)
        }
    }

    /// Custom, in the manner of the extra options.
    private func paint(
        _ page: SettingsPage, of screen: OptionsScreen, on canvas: inout ScreenCanvas
    ) -> Range<Int>? {
        let middle = MenuFont.middle.x - font.width(of: page.title) / 2
        let hasNotes = page.entries.contains { $0.note != nil }
        if page.entries.indices.contains(screen.cursor.selected), let note = page.entries[screen.cursor.selected].note {
            list.paint(note: note, on: &canvas)
        }
        return list.paint(
            list.rows(of: page), title: (page.title, middle), top: OptionListPainter.extraTop, hasNote: hasNotes,
            screen,
            on: &canvas)
    }

    // MARK: - The pages without a list

    /// Options_BrightnessMenu_LinesDraw, _ArrowsDraw and _ConfigDraw.
    private func paintBrightness(_ screen: OptionsScreen, on canvas: inout ScreenCanvas) {
        let level = Float(screen.options.brightness * 8 + 4), sides = 10, spacing = 12
        for line in -sides...sides {
            canvas.line(
                from: [line * spacing, -16], to: [line * spacing, 82], SIMD3(repeating: level),
                SIMD3(repeating: level))
        }

        list.paintArrows((8, 64), y: 100, screen, on: &canvas)
        font.draw(assets[.brightnessHint], at: [40, 32], on: &canvas)
        let end = font.draw(assets[.level], at: [80, 206], on: &canvas)
        font.draw(screen.options.brightness, at: end, on: &canvas)
    }

    /// Options_ControllerMenu_EntriesDraw
    private func paint(_ page: PadPage, of screen: OptionsScreen, on canvas: inout ScreenCanvas) {
        let firstRow = 22, rowSpacing = 20, actionSpacing = 12
        let rows = PadPage.Row.allCases
        let tops = PadAction.allCases.map { action in
            // A gap parts the menus from the game.
            firstRow + actionSpacing * (action.rawValue + (action.rawValue > PadAction.skip.rawValue ? 1 : 0))
        }

        let top = Float(page.isOnActions ? tops[page.action.rawValue] - 113 : page.row.rawValue * rowSpacing - 91)
        let low = SIMD2<Float>(page.isOnActions ? -65 : -137, top)
        let high = page.isOnActions ? SIMD2<Float>(-15, top + 10) : SIMD2<Float>(-76, top + 15)
        // Each of the two pictures that the console draws in turn has the light in the other corners.
        let white = SIMD3<Float>(repeating: 255), isEven = screen.frame.isMultiple(of: 2)
        let points: [SIMD2<Float>] = [low, [high.x, low.y], [low.x, high.y], high]
        canvas.quad(
            zip(points, [isEven, !isEven, !isEven, isEven]).map { Corner(point: $0, color: $1 ? white : .zero) },
            blend: .average)

        for row in rows {
            font.draw(assets[Self.word(for: row)], at: [24, firstRow + row.rawValue * rowSpacing], on: &canvas)
        }
        for (action, y) in zip(PadAction.allCases, tops) {
            draw(assets[Self.word(for: action)], at: SIMD2(-64, Float(y - 112)), on: &canvas)
            if action != page.refusing {
                draw(screen.options.bindings[action], at: SIMD2(-12, Float(y - 114)), on: &canvas)
            }
        }
    }

    private static func word(for row: PadPage.Row) -> OptionWord {
        switch row {
        case .exit: .padExit
        case .firstPreset: .firstPreset
        case .secondPreset: .secondPreset
        case .thirdPreset: .thirdPreset
        }
    }

    private static func word(for action: PadAction) -> OptionWord {
        switch action {
        case .enter: .enter
        case .cancel: .cancel
        case .skip: .skip
        case .action: .action
        case .aim: .aim
        case .light: .light
        case .run: .run
        case .view: .view
        case .stepLeft: .stepLeft
        case .stepRight: .stepRight
        case .pause: .pause
        case .item: .item
        case .map: .map
        case .option: .option
        }
    }

    /// Text_Debug_Draw
    private func draw(_ word: String, at place: SIMD2<Float>, on canvas: inout ScreenCanvas) {
        typealias Letters = OptionAssets.SmallLetters
        let size = SIMD2<Float>(repeating: Float(Letters.size))
        for (index, byte) in word.utf8.enumerated() {
            guard let cell = Letters.cell(of: byte) else { continue }

            let corner = SIMD2(cell % Letters.columns, cell / Letters.columns) &* Letters.size
            canvas.draw(
                letters, at: place + [Float(index * Letters.size), 0], size: size, from: SIMD2<Float>(corner),
                extent: size, smooth: false)
        }
    }

    /// Options_ControllerMenu_ButtonIconsDraw, which begins with the four buttons on the right.
    private func draw(_ bound: Set<PadButton>, at place: SIMD2<Float>, on canvas: inout ScreenCanvas) {
        let size = SIMD2<Float>(repeating: Float(OptionAssets.buttonSize)), spacing: Float = 14
        let count = PadButton.allCases.count, first = PadButton.triangle.rawValue
        var place = place
        for button in PadButton.allCases.map({ PadButton.allCases[($0.rawValue + first) % count] })
        where bound.contains(button) {
            canvas.draw(buttons[button.rawValue], at: place, size: size, from: .zero, extent: size)
            place.x += spacing
        }
    }

    /// Options_ScreenPosMenu_Control, _ArrowsDraw and _ConfigDraw.
    private func paint(_ page: PositionPage, of screen: OptionsScreen, on canvas: inout ScreenCanvas) {
        let side = Float(ScreenCanvas.columns) / 2, edge = Float(Self.rows) / 2, width: Float = 2
        func across(_ y: Int, _ color: SIMD3<Float>) {
            canvas.fill([-side, Float(y)], [side, Float(y) + width], color)
        }
        func upright(_ x: Int, _ color: SIMD3<Float>) {
            canvas.fill([Float(x), -edge], [Float(x) + width, edge], color)
        }

        let fade = Float(page.isInverted ? page.fade : 255 - page.fade)
        canvas.fill([-side, -edge], [side, edge], SIMD3(repeating: fade))
        let lines = SIMD3<Float>(repeating: 255 - fade), red = SIMD3<Float>(255, 0, 0)
        for line in 0..<13 { across(16 * line - 97, lines) }
        for line in 13..<30 { upright(16 * line - 337, lines) }
        for line in 0..<3 { across(112 * line - 113, red) }
        for line in 3..<6 { upright(144 * line - 577, red) }

        list.paintArrows((-148, 148), y: 0, screen, on: &canvas)
        list.paintUprightArrows(screen, on: &canvas)
        paintBox(screen.options, on: &canvas)
    }

    /// The box stays where it is while the picture around it moves.
    private func paintBox(_ options: GameOptions, on canvas: inout ScreenCanvas) {
        let shift = SIMD2(options.screenX, options.screenY)
        let corners = [SIMD2(-60, 40), SIMD2(-60, 70), SIMD2(60, 70), SIMD2(60, 40)].map { $0 &- shift }
        canvas.fill(SIMD2<Float>(corners[0]), SIMD2<Float>(corners[2]), .zero)
        for (index, corner) in corners.enumerated() {
            let color = SIMD3<Float>(repeating: index < 2 ? 240 : 128)
            canvas.line(from: corner, to: corners[(index + 1) % corners.count], color, color)
        }

        for (word, number, x) in [(.column, options.screenX, 108), (.row, options.screenY, 168)]
            as [(OptionWord, Int, Int)]
        {
            let end = font.draw(assets[word], at: SIMD2(x, 162) &- shift, on: &canvas)
            font.draw(number, at: end, on: &canvas)
        }
    }
}
