import Foundation
import SH1Assets
import SH1Game

/// The pictures that the game shows before its first map, except for the movies.
///
/// The places are pixels of the original from the middle of the picture. The main menu has twice as many rows as the
/// list of saves, and the logos have twice as many columns as well.
@MainActor
package final class TitlePainter {
    /// What the last picture shows.
    private enum Shown: Equatable {
        case boot(BootPicture)
        case title(TitleState)
        case saves(frame: Int)
        case options(frame: Int)
    }

    private struct TitleState: Equatable {
        let fogSteps: Int
        let choices: TitleChoices
        let showsDifficulties: Bool
    }

    private typealias Corner = ScreenCanvas.Corner

    /// As the inventory has them. The original shows 15 more on each side.
    static let rows = 480
    private static let white = SIMD3<Float>(repeating: 255)
    /// The width and height of a place of the fog, and where the first corner of its first row is.
    private static let fogCell = SIMD2<Float>(16, 24), fogOrigin = SIMD2<Float>(-160, -239)
    /// How high the name of the game is in its file. The line for the bottom of the picture is under it.
    private static let nameHeight = 80
    private static let namePlace = SIMD2<Float>(-160, -120), linePlace = SIMD2<Float>(-160, 224)
    /// Every row of words has a left edge of its own, so that they stand in the middle.
    private static let wordsColumn = 158, lineHeight = 20
    private static let entriesRow = 184, difficultiesRow = 204

    private let assets: TitleAssets
    private let font: MenuFont
    private let saves: SavePainter
    private let options: OptionsPainter
    private let title: ScreenCanvas.Texture
    private var shown: Shown?
    private var wasFine = false

    package init(_ assets: TitleAssets) {
        self.assets = assets
        font = MenuFont(assets.font)
        saves = SavePainter(assets.saveTexts, background: assets.saveBackground, font: font)
        options = OptionsPainter(assets.options)
        title = ScreenCanvas.Texture(assets.title)
    }

    /// - Parameter isFine: Whether the picture has more pixels than the original.
    /// - Returns: Nil while the last picture is still right, and for a movie.
    package func picture(of page: FrontEnd.Page, isFine: Bool) -> MenuPainter.Picture? {
        let next = Self.state(of: page)
        guard next != shown || isFine != wasFine else { return nil }

        shown = next
        wasFine = isFine
        let canvas: ScreenCanvas
        switch page {
        case .boot(let picture): canvas = paint(picture, isFine: isFine)
        case .title(let screen):
            var paper = ScreenCanvas(rows: Self.rows, scale: isFine ? [4, 2] : [1, 1])
            paint(screen, on: &paper)
            canvas = paper
        case .saves(let screen):
            var paper = ScreenCanvas(rows: SavePainter.rows, scale: isFine ? [4, 4] : [1, 1])
            saves.paint(screen, on: &paper)
            canvas = paper
        case .options(let screen): return options.picture(of: screen, isFine: isFine)
        case .movie: return nil
        }
        return MenuPainter.Picture(width: canvas.width, height: canvas.height, rgba: canvas.rgba)
    }

    private static func state(of page: FrontEnd.Page) -> Shown? {
        switch page {
        case .boot(let picture): .boot(picture)
        case .title(let screen):
            .title(
                TitleState(
                    fogSteps: screen.fog.steps, choices: screen.choices, showsDifficulties: screen.showsDifficulties))
        case .saves(let screen): .saves(frame: screen.frame)
        case .options(let screen): .options(frame: screen.frame)
        case .movie: nil
        }
    }

    // MARK: - Pictures of the start

    private func paint(_ picture: BootPicture, isFine: Bool) -> ScreenCanvas {
        switch picture {
        case .warning:
            var canvas = ScreenCanvas(rows: SavePainter.rows, scale: isFine ? [4, 4] : [1, 1])
            let texture = ScreenCanvas.Texture(assets.warning)
            let size = SIMD2(Float(texture.width), Float(texture.height))
            canvas.draw(texture, at: -size / 2, size: size, from: .zero, extent: size)
            return canvas
        case .firstLogo: return paintLogo(assets.firstLogo, isFine: isFine)
        case .secondLogo: return paintLogo(assets.secondLogo, isFine: isFine)
        }
    }

    /// Two texels of a logo are as wide as a pixel of the other pictures.
    private func paintLogo(_ picture: DiscPicture, isFine: Bool) -> ScreenCanvas {
        var canvas = ScreenCanvas(rows: Self.rows, scale: isFine ? [4, 2] : [2, 1])
        let corner = SIMD2(Float(ScreenCanvas.columns), Float(Self.rows)) / 2
        canvas.fill(-corner, corner, Self.white)

        let texture = ScreenCanvas.Texture(picture), extent = SIMD2(Float(texture.width), Float(texture.height))
        let size = extent / [2, 1]
        canvas.draw(texture, at: -size / 2, size: size, from: .zero, extent: extent, smooth: isFine)
        return canvas
    }

    // MARK: - The main menu

    func paint(_ screen: TitleScreen, on canvas: inout ScreenCanvas) {
        let width = Float(title.width), height = Float(Self.nameHeight), lines = Float(title.height) - height
        canvas.draw(title, at: Self.namePlace, size: [width, height], from: .zero, extent: [width, height])
        canvas.draw(title, at: Self.linePlace, size: [width, lines], from: [0, height], extent: [width, lines])

        if screen.showsDifficulties {
            for (index, difficulty) in CombatDifficulty.allCases.enumerated() {
                let (word, half) = Self.word(for: difficulty)
                draw(
                    word, half: half, row: Self.difficultiesRow + index * Self.lineHeight,
                    isSelected: difficulty == screen.choices.difficulty, on: &canvas)
            }
        } else {
            for entry in screen.entries {
                let (word, half) = Self.word(for: entry)
                draw(
                    word, half: half, row: Self.entriesRow + entry.rawValue * Self.lineHeight,
                    isSelected: entry == screen.choices.entry, on: &canvas)
            }
        }

        // The fog adds to the words as well.
        paint(screen.fog, on: &canvas)
    }

    /// MainMenu_FogDraw
    private func paint(_ fog: TitleFog, on canvas: inout ScreenCanvas) {
        func corner(_ row: Int, _ column: Int) -> Corner {
            Corner(
                point: Self.fogOrigin + Self.fogCell * SIMD2(Float(column), Float(row)),
                color: SIMD3<Float>(assets.fogColors[fog.density(row: row, column: column)]))
        }

        for row in TitleFog.firstVisibleRow..<TitleFog.rows {
            for column in 1..<TitleFog.columns {
                canvas.quad(
                    [
                        corner(row - 1, column - 1), corner(row - 1, column), corner(row, column - 1),
                        corner(row, column),
                    ], blend: .add)
            }
        }
    }

    /// MainMenu_MainTextDraw and MainMenu_DifficultyTextDraw. The brackets of the font are quotation marks.
    private func draw(_ word: TitleWord, half: Int, row: Int, isSelected: Bool, on canvas: inout ScreenCanvas) {
        let text = isSelected ? "[\(assets[word])]" : "_\(assets[word])"
        font.draw(text, at: [Self.wordsColumn - half, row], on: &canvas)
    }

    /// The word of an entry and half of its width.
    private static func word(for entry: TitleScreen.Entry) -> (TitleWord, half: Int) {
        switch entry {
        case .load: (.load, 29)
        case .resume: (.resume, 50)
        case .start: (.start, 32)
        case .options: (.options, 39)
        }
    }

    private static func word(for difficulty: CombatDifficulty) -> (TitleWord, half: Int) {
        switch difficulty {
        case .easy: (.easy, 28)
        case .normal: (.normal, 43)
        case .hard: (.hard, 30)
        }
    }
}
