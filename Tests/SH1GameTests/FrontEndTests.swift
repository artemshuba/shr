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

    init(
        boots: Bool = false, choices: TitleChoices = TitleChoices(), card: SaveCard = SaveCard(),
        autosave: SaveRecord? = nil
    ) {
        end = FrontEnd(boots: boots, choices: choices, card: card, autosave: autosave)
        if !boots { run(Self.settling) }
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
    mutating func run(until isDone: (Front) -> Bool) -> Int {
        for picture in 1...1000 {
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
    /// Measured on PAL SLES-01514 in PCSX-Redux, in pictures: 64 up, 234 full, 27 down for the warning, 87 up and 85
    /// down for one logo, 76 up and 75 down for the other.
    @Test func bootTakesItsTime() {
        var front = Front(boots: true)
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

    /// A button does nothing until the picture is there.
    @Test func buttonsShortenTheLogos() {
        var front = Front(boots: true)
        front.end.menuKey(.enter, down: true)
        let length = front.run { $0.movie == .intro }
        #expect((410...440).contains(length))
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

    @Test func newGameAsksForItsDifficulty() {
        var front = Front()
        front.press(.enter)
        #expect(front.title?.showsDifficulties == true && front.end.blackOpacity == 0)
        front.press(.cancel)
        #expect(front.title?.showsDifficulties == false && front.sounds == [.accepts, .declines])

        front.press(.action, .down, .enter)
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
        #expect(front.outcomes == [.options] && front.title?.choices.entry == .options)
        front.run(60)
        #expect(front.end.blackOpacity == 0)
    }

    /// MainMenu: 29 seconds without a button.
    @Test func movieComesBack() {
        var front = Front()
        front.run(1300)
        #expect(front.title != nil)
        front.press(.down)
        front.run(1300)
        #expect(front.title != nil)
        front.run(200)
        #expect(front.movie == .intro)
    }

    /// The buttons for the main menu work in the movie of a new game, but not in the first one.
    @Test func resetLeadsBack() {
        var front = Front()
        front.press(.enter, .enter)
        #expect(front.movie == .opening)
        front.end.returnToTitle()
        #expect(front.title?.showsDifficulties == false)
        front.run(1600)
        front.end.returnToTitle()
        #expect(front.movie == .intro)
    }
}
