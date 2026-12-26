import SH1Assets
import SH1Game

/// Draws the results after the credits and the question about the next game: Ranking_DisplayInfo and Gfx_Results_Save.
/// The places are half lines, and the numbers are those of the PAL release.
@MainActor
final class ResultsPainter {
    /// The first columns of the names and of those that belong to another one, and what a digit takes.
    private static let left = 24, inner = 72, digit = 10
    /// The things that the game counts: all of them, as the results have it.
    private static let itemTotal = 204

    private let assets: MenuAssets
    private let font: MenuFont
    private let items: MenuItemPainter

    init(_ assets: MenuAssets, font: MenuFont, items: MenuItemPainter) {
        self.assets = assets
        self.font = font
        self.items = items
    }

    func paint(_ screen: ResultsScreen, on canvas: inout ScreenCanvas) {
        items.paint(screen, on: &canvas)
        guard let saves = screen.saves else {
            paint(screen.result, on: &canvas)
            return
        }

        paintQuestion(saves: saves, after: screen.result.difficulty, on: &canvas)
    }

    // MARK: - Results

    private func paint(_ result: GameResult, on canvas: inout ScreenCanvas) {
        canvas.bar(columns: (-64, 66), top: -196, ScreenCanvas.barColor(result.difficulty, pulse: nil))
        draw(.gameResult, [100, -84], on: &canvas)
        paintGame(result, on: &canvas)
        paintTime(result, on: &canvas)
        paintWay(result.walked, .walked, row: 70, on: &canvas)
        paintWay(result.ran, .ran, row: 91, on: &canvas)
        paintItems(result, on: &canvas)
        paintFights(result, on: &canvas)
        paintRank(result.score, on: &canvas)
    }

    private func paintGame(_ result: GameResult, on canvas: inout ScreenCanvas) {
        draw(.mode, [Self.left, -56], on: &canvas)
        switch result.difficulty {
        case .easy: draw(.easy, [252, -56], on: &canvas)
        case .normal: draw(.normal, [222, -56], on: &canvas)
        case .hard: draw(.hard, [247, -56], on: &canvas)
        }

        draw(.ending, [Self.left, -14], on: &canvas)
        let ending: (word: MenuWord, column: Int)? =
            switch result.ending {
            case .goodPlus: (.goodPlus, 234)
            case .good: (.good, 244)
            case .badPlus: (.badPlus, 249)
            case .bad: (.bad, 258)
            case .ufo: (.ufo, 256)
            case nil: nil
            }
        if let ending { draw(ending.word, [ending.column, -14], color(.ending, in: result), on: &canvas) }

        let counts: [(MenuWord, row: Int, Int, GameResult.Part)] = [
            (.gameClear, -35, result.clearedGames, .clearedGames), (.saves, 7, result.saves, .saves),
            (.continues, 28, result.continues, .continues),
        ]
        for (word, row, count, part) in counts {
            draw(word, [Self.left, row], on: &canvas)
            draw(count, endingAt: [296, row], color(part, in: result), on: &canvas)
        }
    }

    private func paintTime(_ result: GameResult, on canvas: inout ScreenCanvas) {
        let row = 49, color = color(.time, in: result)
        draw(.totalTime, [Self.left, row], on: &canvas)
        let minutes = result.seconds / 60
        for (count, column, word) in [
            (minutes / 60, 220, .hours), (minutes % 60, 254, .minutes), (result.seconds % 60, 288, .seconds),
        ] as [(Int, Int, MenuWord)] {
            draw(count, endingAt: [column, row], color, on: &canvas)
            draw(word, [column, row], color, on: &canvas)
        }
    }

    /// Kilometres with all of their digits.
    private func paintWay(_ metres: Int, _ word: MenuWord, row: Int, on canvas: inout ScreenCanvas) {
        draw(word, [Self.left, row], on: &canvas)
        var place = draw(metres / 1000, endingAt: [239, row], .white, on: &canvas)
        place = draw(.point, place, on: &canvas)
        let rest = String(metres % 1000)
        place = font.draw(String(repeating: "0", count: 3 - rest.count) + rest, at: place, on: &canvas)
        draw(.kilometres, place, on: &canvas)
    }

    private func paintItems(_ result: GameResult, on canvas: inout ScreenCanvas) {
        let row = 112, color = color(.items, in: result), special = self.color(.specialItems, in: result)
        draw(.items, [Self.left, row], on: &canvas)
        var place = draw(result.items, endingAt: [228, row], color, on: &canvas)
        place = draw(.slash, place, color, on: &canvas)
        place = font.draw(Self.itemTotal, at: place, color: color, on: &canvas)
        place = draw(.open, place, special, on: &canvas)
        if result.specialItems > 0 {
            place = draw(.plus, place, special, on: &canvas)
            font.draw(result.specialItems, at: place, color: special, on: &canvas)
        }
        draw(.close, [292, row], special, on: &canvas)
    }

    private func paintFights(_ result: GameResult, on canvas: inout ScreenCanvas) {
        let kills = color(.kills, in: result)
        draw(.fightingKills, [Self.left, 133], on: &canvas)
        draw(result.fightingKills, endingAt: [296, 133], kills, on: &canvas)
        draw(.shootingKills, [Self.left, 154], on: &canvas)
        draw(result.shootingKills, endingAt: [296, 154], kills, on: &canvas)
        guard let style = result.style else { return }

        draw(.shootingStyle, [Self.left, 175], on: &canvas)
        for (word, row, share) in [
            (.shortShots, 196, style.short), (.middleShots, 217, style.middle), (.longShots, 238, style.long),
            (.blindShots, 259, style.blind),
        ] as [(MenuWord, Int, Int)] {
            draw(word, [Self.inner, row], on: &canvas)
            let text = "\(share / 100).\(share / 10 % 10)\(share % 10)"
            font.draw(text, at: [262, row], color: color(.shooting, in: result), on: &canvas)
        }
    }

    /// A large star for ten points and a small one for each of the rest.
    private func paintRank(_ score: Int, on canvas: inout ScreenCanvas) {
        draw(.rank, [Self.left, 292], on: &canvas)
        let tens = score / 10, ones = score % 10, color: TextColor = score >= 100 ? .gold : .white
        let rows = tens == 0 ? (tall: 0, small: 292) : (tall: ones == 0 ? 198 : 194, small: 300)
        for (count, row, isTall) in [(tens, rows.tall, true), (ones, rows.small, false)] {
            let stars = String(repeating: assets[.star], count: count)
            font.draw(stars, at: [160, row], color: color, isTall: isTall, on: &canvas)
        }
    }

    // MARK: - Question

    private func paintQuestion(saves: Bool, after difficulty: CombatDifficulty, on canvas: inout ScreenCanvas) {
        paintFrame(at: [-104, -72], size: [208, 144], corner: [100, 64], inset: [4, 8], on: &canvas)
        paintFrame(at: [saves ? -76 : 26, 6], size: [48, 48], corner: [22, 20], inset: [2, 4], on: &canvas)

        font.draw(assets[.okToSave], at: [90, 92], isTall: true, on: &canvas)
        font.draw(assets[.yesOrNo], at: [94, 122], isTall: true, on: &canvas)
        draw(.nextGame, [82, 200], on: &canvas)
        if difficulty == .easy {
            draw(.nextNormal, [123, 240], on: &canvas)
        } else {
            draw(.nextHard, [136, 240], on: &canvas)
        }
    }

    /// The lines of D_80026B58: two open corners, a frame inside, and their horizontal lines once more beside them.
    private func paintFrame(
        at place: SIMD2<Int>, size: SIMD2<Int>, corner: SIMD2<Int>, inset: SIMD2<Int>,
        on canvas: inout ScreenCanvas
    ) {
        func line(_ start: SIMD2<Int>, _ end: SIMD2<Int>, light: Float) {
            let color = SIMD3<Float>(light, light, 255)
            canvas.line(from: place &+ start, to: place &+ end, color, color)
        }

        let low = inset, high = size &- inset
        line(.zero, [0, corner.y], light: 96)
        line(.zero, [corner.x, 0], light: 96)
        line(size, [size.x, size.y - corner.y], light: 96)
        line(size, [size.x - corner.x, size.y], light: 96)
        line(low, [high.x, low.y], light: 32)
        line([low.x, high.y], high, light: 32)
        line(low, [low.x, high.y], light: 32)
        line([high.x, low.y], high, light: 32)
        line([0, 1], [corner.x, 1], light: 224)
        line(size &- [0, 1], [size.x - corner.x, size.y - 1], light: 224)
        line(low &- [0, 1], [high.x, low.y - 1], light: 160)
        line([low.x, high.y + 1], high &+ [0, 1], light: 160)
    }

    // MARK: - Words

    private func color(_ part: GameResult.Part, in result: GameResult) -> TextColor {
        result.gold.contains(part) ? .gold : .white
    }

    /// - Returns: Where the next letter would stand.
    @discardableResult
    private func draw(
        _ word: MenuWord, _ place: SIMD2<Int>, _ color: TextColor = .white, on canvas: inout ScreenCanvas
    ) -> SIMD2<Int> { font.draw(assets[word], at: place, color: color, on: &canvas) }

    /// A number whose last digit ends at a place: Ranking_DigitCount.
    @discardableResult
    private func draw(
        _ number: Int, endingAt end: SIMD2<Int>, _ color: TextColor, on canvas: inout ScreenCanvas
    ) -> SIMD2<Int> {
        font.draw(number, at: [end.x - String(number).count * Self.digit, end.y], color: color, on: &canvas)
    }
}
