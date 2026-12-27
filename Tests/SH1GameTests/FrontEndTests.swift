import SH1Assets
import SHCore
import Testing
@testable import SH1Game

/// The logos and the main menu without a window.
private struct Front {
    /// Longer than any fade of the menu.
    private static let settling = 90

    var end: FrontEnd
    private(set) var sounds = [StorySounds.Cue]()
    private(set) var outcomes = [FrontEnd.Outcome]()
    /// Whether the host goes on without the front end.
    private var isOver = false

    var title: TitleScreen? { if case .title(let title) = end.page { title } else { nil } }
    var movie: TitleAssets.Movie? { if case .movie(let movie) = end.page { movie } else { nil } }
    var saves: SaveScreen? { if case .saves(let saves) = end.page { saves } else { nil } }

    var options: OptionsScreen? { if case .options(let options) = end.page { options } else { nil } }

    init(
        from beginning: FrontEnd.Beginning = .title, choices: TitleChoices = TitleChoices(),
        card: SaveCard = SaveCard(), autosave: SaveRecord? = nil,
        options: GameOptions = GameOptions(), skipsLogosAtOnce: Bool = false
    ) {
        end = FrontEnd(
            from: beginning, choices: choices, card: card, autosave: autosave, options: options,
            skipsLogosAtOnce: skipsLogosAtOnce)
        if beginning == .title { run(Self.settling) }
    }

    mutating func run(_ pictures: Int) {
        for _ in 0..<pictures where !isOver {
            end.advance(seconds: 1.0 / 50, controls: [], stick: PlayerStick(tilt: .zero))
            sounds += end.sounds
            guard let outcome = end.outcome else { continue }

            outcomes.append(outcome)
            if case .load = outcome { isOver = true }
        }
    }

    /// Pictures until something is so.
    @discardableResult
    mutating func run(until isDone: (Front) -> Bool) -> Int {
        for picture in 1...1600 {
            run(1)
            if isDone(self) { return picture }
        }
        return .max
    }

    mutating func press(_ buttons: MenuButton...) {
        for button in buttons {
            end.menuKey(button, down: true)
            run(1)
            end.menuKey(button, down: false)
            run(Self.settling)
        }
    }
}

private func record(count: Int = 1) -> SaveRecord {
    var story = StorySave(
        flags: [], position: .zero, yaw: 0, belongings: Belongings(), condition: StoryCondition())
    story.saveCount = count
    return SaveRecord(story, in: Location.cafe.name, at: 1)
}

private func card(_ record: SaveRecord) -> SaveCard {
    var card = SaveCard()
    card.write(record, to: .init(file: 0, index: 0))
    return card
}

struct FrontEndTests {
    /// A second of the menu.
    private static let menuPictures = 50

    /// Measured on PAL SLES-01514 in PCSX-Redux, in pictures: 64 up, 234 full, 27 down for the warning, 87 up and 85
    /// down for one logo, 76 up and 75 down for the other.
    @Test func bootTakesItsTime() {
        var front = Front(from: .logos)
        func isOn(_ picture: BootPicture) -> (Front) -> Bool {
            { if case .boot(picture) = $0.end.page { true } else { false } }
        }

        #expect((322...330).contains(front.run(until: isOn(.firstLogo))))
        #expect((233...241).contains(front.run(until: isOn(.secondLogo))))
        #expect((223...231).contains(front.run { $0.movie == .intro }))
        front.end.endMovie()
        front.run(30)
        #expect(front.title?.entries == [.start, .options] && front.end.blackOpacity == 0 && front.sounds.isEmpty)
    }

    /// The warning reads no button, and a logo only once it is there.
    @Test func buttonsShortenOnlyTheLogos() {
        var front = Front(from: .logos)
        front.end.menuKey(.enter, down: true)
        let warning = front.run { if case .boot(.firstLogo) = $0.end.page { true } else { false } }
        #expect((322...330).contains(warning))
        let logos = front.run { $0.movie == .intro }
        #expect((318...330).contains(logos))
    }

    /// What SHR adds: a short press ends the warning or a logo at any time, even while it appears.
    @Test func logosCanEndAtOnce() {
        /// A picture for the press, the usual fade of a third of a second and one more for the change.
        let skipped = 1...20
        func shows(_ picture: BootPicture) -> (Front) -> Bool {
            { if case .boot(picture) = $0.end.page { true } else { false } }
        }
        func tap(_ button: PadButton, in front: inout Front) {
            front.end.padPress(button)
            front.run(1)
        }

        var front = Front(from: .logos, skipsLogosAtOnce: true)
        front.run(5)
        front.end.menuKey(.enter, down: true)
        #expect(skipped.contains(front.run(until: shows(.firstLogo))))

        // A button that is still down from the warning is no new press.
        front.run(5)
        #expect(shows(.firstLogo)(front))
        front.end.menuKey(.enter, down: false)
        front.run(1)
        front.end.menuKey(.enter, down: true)
        #expect(skipped.contains(front.run(until: shows(.secondLogo))))
        front.end.menuKey(.enter, down: false)
        front.run(5)
        tap(.cross, in: &front)
        #expect(skipped.contains(front.run { $0.movie == .intro }))

        // Without a button, everything takes its time.
        var idle = Front(from: .logos, skipsLogosAtOnce: true)
        #expect((322...330).contains(idle.run(until: shows(.firstLogo))))
        #expect((233...241).contains(idle.run(until: shows(.secondLogo))))
    }

    /// KcetLogoStateStep_FinishAfterFade with `autoLoad`.
    @Test func newestSaveCanFollowTheLogos() {
        var options = GameOptions()
        options.loadsAtOnce = true
        let saved = record()
        var front = Front(from: .logos, card: card(saved), options: options)
        front.run { !$0.outcomes.isEmpty }
        #expect(front.outcomes == [.load(saved)])

        // Without one, the list stays until the player leaves it.
        var empty = Front(from: .logos, options: options)
        empty.run { $0.saves != nil }
        empty.run(200)
        #expect(empty.saves?.rows == [.noData] && empty.outcomes.isEmpty)
        empty.press(.cancel)
        #expect(empty.title != nil)
    }

    @Test func menuOffersWhatThereIs() {
        #expect(Front().title?.entries == [.start, .options] && Front().title?.choices.entry == .start)

        let kept = Front(autosave: record())
        #expect(kept.title?.entries == [.resume, .start, .options] && kept.title?.choices.entry == .start)

        // The first look at a card with saves picks CONTINUE, and the next one leaves the choice alone.
        var saved = Front(card: card(record()))
        #expect(saved.title?.entries == TitleScreen.Entry.allCases && saved.title?.choices.entry == .resume)
        saved.press(.down)
        #expect(saved.title?.choices.entry == .start)
        let again = Front(choices: saved.end.choices, card: card(record()))
        #expect(again.title?.choices.entry == .start)
    }

    @Test func choiceGoesAround() {
        var front = Front()
        front.press(.up)
        #expect(front.title?.choices.entry == .options)
        front.press(.down)
        #expect(front.title?.choices.entry == .start && front.sounds == [.choice, .choice])
    }

    /// `g_RngSeed` lasts as long as the program. Only the fog of the menu draws from it here.
    @Test func randomNumbersGoOn() {
        let start = CombatRandom(seed: 7), fog = TitleFog(random: start)
        var end = FrontEnd(
            from: .title, choices: TitleChoices(), card: SaveCard(), autosave: nil, random: start)
        #expect(end.random.seed == fog.random.seed)

        for _ in 0..<Self.menuPictures { end.advance(seconds: 1.0 / 50, controls: [], stick: .neutral) }
        #expect(end.random.seed != fog.random.seed)
    }

    @Test func newGameAsksForItsDifficulty() {
        var front = Front()
        front.press(.enter)
        #expect(front.title?.showsDifficulties == true && front.end.blackOpacity == 0)
        front.press(.cancel)
        #expect(front.title?.showsDifficulties == false && front.sounds == [.accepts, .declines])

        front.press(.enter, .down, .enter)
        #expect(front.movie == .opening && front.outcomes == [.prepare(.hard)])
        #expect(front.sounds.suffix(3) == [.accepts, .choice, .startsGame])
        front.end.endMovie()
        #expect(front.end.outcome == .newGame(.hard) && front.end.choices.difficulty == .hard)
    }

    @Test func saveIsLoaded() {
        let saved = record(count: 3)
        var front = Front(card: card(saved))
        front.press(.up, .enter)
        #expect(front.saves != nil && front.sounds == [.choice, .startsGame])
        front.press(.cancel)
        #expect(front.title?.choices.entry == .load && front.sounds.last == .declines)
        front.press(.enter, .enter)
        #expect(front.outcomes == [.load(saved)])
    }

    /// What the game has kept goes before the saves on the card.
    @Test func gameGoesOn() {
        let saved = record(count: 3), kept = record(count: 7)
        var front = Front(card: card(saved), autosave: kept)
        front.press(.enter)
        #expect(front.outcomes == [.load(kept)])

        var started = Front(card: card(saved))
        started.press(.enter)
        started.run(100)
        #expect(started.outcomes == [.load(saved)] && started.sounds == [.startsGame])
    }

    @Test func optionsComeBackToTheMenu() {
        var front = Front()
        front.press(.up, .enter)
        #expect(front.options?.page == .main && front.options?.choosesLanguage == true)
        #expect(front.end.blackOpacity == 0 && front.sounds == [.choice, .accepts])

        // Past the exit to the language, which has only this way to change.
        front.press(.up, .right)
        #expect(front.end.options.language == .german)
        front.press(.cancel)
        #expect(front.options?.cursor.selected == 0)
        front.press(.cancel)
        #expect(front.title?.choices.entry == .options && front.end.blackOpacity == 0 && front.outcomes.isEmpty)
        #expect(front.end.options.language == .german)
    }

    /// GameBoot_InGameStartup: a demo loads after 20 seconds without a button, and a choice in the menu stops it.
    @Test func idleMenuPlaysADemo() {
        var front = Front()
        front.run(900)
        #expect(front.end.awaitedDemo == nil)
        front.press(.down)
        front.run(900)
        #expect(front.end.awaitedDemo == nil)
        front.run(100)
        #expect(front.end.awaitedDemo == 0xd)

        // A button without a use here lets it load on.
        front.press(.cancel)
        #expect(front.end.awaitedDemo == 0xd)
        front.press(.up)
        #expect(front.end.awaitedDemo == nil)
        front.press(.up)
        front.run(1000)
        #expect(front.end.awaitedDemo == 0xd && front.movie == nil)
    }

    /// The end of GameState_ItemScreens_Update and GameState_MovieIntro_Update.
    @Test func finishedGameLeadsToTheMovie() {
        var choices = TitleChoices()
        choices.takeIdleTurn()
        choices.forgetIdleTurns()
        #expect(choices.idleTurns == 0)

        var card = SaveCard()
        card.keep(endings: GameResult.Ending.good.rawValue)
        var front = Front(from: .movie, choices: choices, card: card)
        #expect(front.movie == .intro && front.end.choices.demo == 1)
        front.end.endMovie()
        guard case .title = front.end.page else {
            Issue.record("No main menu after the movie.")
            return
        }

        card.keep(endings: GameResult.Ending.goodPlus.rawValue)
        #expect(Front(from: .movie, card: card).movie == .laterIntro)
    }

    /// `g_Demo_ReproducedCount` and `g_Demo_DemoId`: the movie follows two demos, and every way back to the menu leads
    /// to the next of the four.
    @Test func demosTakeTurnsWithTheMovie() {
        var front = Front(from: .logos), turns = [Int?]()
        front.run { $0.movie == .intro }
        front.end.endMovie()
        for _ in 0..<7 {
            front.run { $0.end.awaitedDemo != nil || $0.movie == .intro }
            turns.append(front.end.awaitedDemo)
            if front.movie == nil {
                front.end.startDemo()
                front = Front(choices: front.end.choices)
            } else {
                front.end.endMovie()
            }
        }
        #expect(turns == [0xc, 0xd, nil, 0x3, 0x5, nil, 0xc])
    }

    @Test func brokenDemoIsLeftOut() {
        var front = Front()
        front.run(1000)
        #expect(front.end.awaitedDemo == 0xd)
        front.end.skipDemo()
        front.run(900)
        #expect(front.end.awaitedDemo == nil)
        front.run(200)
        #expect(front.end.awaitedDemo == 0x3)
    }

    /// MainMenu: 29 seconds without a button, once two demos have been on.
    @Test func movieComesBack() {
        var front = Front(choices: afterDemos)
        front.run(1300)
        #expect(front.title != nil)
        front.press(.down)
        front.run(1300)
        #expect(front.title != nil)
        front.run(200)
        #expect(front.movie == .intro)
    }

    private var afterDemos: TitleChoices {
        var choices = TitleChoices()
        for _ in 0..<2 { choices.takeIdleTurn() }
        return choices
    }

    /// The buttons for the main menu work in the movie of a new game, but not in the first one.
    @Test func resetLeadsBack() {
        var front = Front()
        front.press(.enter, .enter)
        #expect(front.movie == .opening)
        front.end.returnToTitle()
        #expect(front.title?.showsDifficulties == false)
        front = Front(choices: afterDemos)
        front.run(1600)
        front.end.returnToTitle()
        #expect(front.movie == .intro)
    }
}
