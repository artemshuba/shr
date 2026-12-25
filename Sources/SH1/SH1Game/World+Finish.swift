import SH1Assets

/// The end of the game, after the last movie: func_800E9C28 of MAP7_S03 and the results that follow it.
extension World {
    package var resultsScreen: ResultsScreen? {
        if case .results(let screen) = menu?.page { return screen }
        return nil
    }

    /// The card remembers the ending, and the results come up.
    ///
    /// - Parameter ending: The bit of the ending in `e_GameEndingFlags`.
    mutating func finishGame(_ ending: Int) {
        saveCard.keep(endings: ending)
        savedCard = saveCard
        playthrough.finish(with: ending)

        let result = GameResult(
            playthrough, ending: ending, saves: saveCount, seconds: playTime, seenEndings: saveCard.seenEndings,
            hasBlaster: encounter?.scene.carried.contains(.blaster) == true)
        let next = NextGame.save(
            after: playthrough, flags: events.flags, endings: saveCard.seenEndings, beam: result.beam)
        screen = .black
        hasMenuMusic = true
        previousStep = nil
        encounter?.scene.stop()
        show(.results(ResultsScreen(result, nextGame: next)))
    }

    mutating func advance(_ incoming: ResultsScreen, pad: MenuPad) {
        var page = incoming
        page.tick(pad, screen: screen)
        menu?.page = .results(page)
        guard apply(page.effects) else { return }

        if page.saves == true {
            menu?.page = .saves(SaveScreen(.save(page.nextGame), card: saveCard))
        } else {
            beginAnew()
        }
    }

    /// Game_WarmBoot. The picture is black, and the game is back at its beginning.
    mutating func beginAnew() {
        departure = nil
        nextLocation = .opening
    }
}
