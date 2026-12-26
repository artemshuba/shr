import SH1Assets
import SHCore

/// Everything before the first map: the logos, the first movie, the main menu, the saved games and the movie that a new
/// game begins with. One tick is one picture of the PAL original.
package struct FrontEnd: Sendable {
    package enum Page: Sendable {
        case boot(BootPicture)
        case movie(TitleAssets.Movie)
        case title(TitleScreen)
        case saves(SaveScreen)
    }

    /// What the host has to do.
    package enum Outcome: Sendable, Equatable {
        /// The movie before a new game begins. The host can load the first map in the meantime.
        case prepare(CombatDifficulty)
        /// The movie is over, and the front end with it.
        case newGame(CombatDifficulty)
        /// The picture is black, and the front end is over.
        case load(SaveRecord)
        /// The picture is black. The menu comes back afterwards.
        case options
    }

    /// Pictures in a second, and the Q12 seconds of one.
    private static let hz = 50, pictureTime = 82
    /// `g_ScreenFadeTimestep` as the menu opens.
    private static let titleSpeed = 2.0

    package private(set) var page: Page
    package private(set) var outcome: Outcome?
    /// The sounds since the last update.
    package private(set) var sounds = [StorySounds.Cue]()
    package private(set) var choices: TitleChoices
    /// The new game that comes after the movie.
    private var upcoming: CombatDifficulty?
    private let card: SaveCard
    private let autosave: SaveRecord?
    private var screen = BlackScreen.black
    private var pad = MenuPad()
    private var input = MenuInput()
    private var clock = SimulationClock(hz: hz)
    /// Pictures since the page has opened.
    private var frame = 0
    private var isLeaving = false

    package var blackOpacity: Double { screen.opacity }
    /// Nil while no movie is on.
    package var movieFrame: Int? {
        guard case .movie = page else { return nil }

        return frame * StoryMedia.fps / Self.hz
    }

    /// - Parameters:
    ///   - boots: Whether the logos and the movie come first, as after a start of the console.
    ///   - choices: What the player chose in the menu before.
    ///   - autosave: What the game has kept by itself.
    package init(boots: Bool, choices: TitleChoices, card: SaveCard, autosave: SaveRecord?) {
        self.choices = choices
        self.card = card
        self.autosave = autosave
        page = .boot(.warning)
        if boots { showBoot(.warning) } else { showTitle() }
    }

    // MARK: - Input

    /// Two buttons of the original have a second meaning: Cross does what Start does, and Triangle cancels.
    package mutating func menuKey(_ button: MenuButton, down: Bool) {
        input.set(button, down: down)
        switch button {
        case .action: input.set(.enter, down: down)
        case .map: input.set(.cancel, down: down)
        default: break
        }
    }

    package mutating func releaseKeys() {
        for button in MenuButton.allCases { input.set(button, down: false) }
    }

    // MARK: - Updates

    package mutating func advance(seconds: Double, controls: Set<Control>, stick: PlayerStick) {
        sounds = []
        outcome = nil
        input.point(controls, stick: stick)
        for _ in 0..<clock.steps(for: seconds) where outcome == nil { tick() }
    }

    /// The movie is over, or the player has skipped it.
    package mutating func endMovie() {
        guard case .movie(let movie) = page else { return }

        outcome = nil
        switch (movie, upcoming) {
        case (.opening, let difficulty?): outcome = .newGame(difficulty)
        default: showTitle()
        }
    }

    /// The buttons that lead back to the main menu. The start of the console and the main menu do not know them, and
    /// neither does a save that is being read.
    package mutating func returnToTitle() {
        switch page {
        case .movie(.opening): showTitle()
        case .saves(let saves) where !saves.isBusy: showTitle()
        default: break
        }
    }

    private mutating func tick() {
        pad.update(input.buttons, stick: input.stick)
        input.clearPresses()
        frame += 1
        switch page {
        case .boot(let picture): tick(picture)
        case .movie: break
        case .title(var title):
            title.tick(pad, screen: screen)
            page = .title(title)
            choices = title.choices
            apply(title.effects)
            title.outcome.map { follow($0) }
        case .saves(var saves):
            saves.tick(pad, screen: screen)
            page = .saves(saves)
            if case .load(let record) = saves.outcome { outcome = .load(record) }
            if apply(saves.effects) { showTitle() }
        }
        screen.advance(raw: Self.pictureTime)
    }

    /// Any button that is down sends a picture away once it is there.
    private mutating func tick(_ picture: BootPicture) {
        if isLeaving {
            guard screen.isBlack else { return }

            if let next = picture.next { showBoot(next) } else { show(.movie(.intro)) }
        } else if screen.isClear, !pad.held.isEmpty || frame > picture.length {
            isLeaving = true
            screen.start(.covers, speed: picture.coverSpeed)
        }
    }

    private mutating func follow(_ next: TitleScreen.Outcome) {
        switch next {
        case .load: show(.saves(SaveScreen(.load, card: card)))
        case .resume:
            if let autosave {
                outcome = .load(autosave)
            } else {
                show(.saves(SaveScreen(.load, card: card, loadsAtOnce: true)))
            }
        case .options:
            showTitle()
            outcome = .options
        case .start(let difficulty):
            upcoming = difficulty
            show(.movie(.opening))
            outcome = .prepare(difficulty)
        case .idle: show(.movie(.intro))
        }
    }

    /// - Returns: Whether the screen is over.
    @discardableResult
    private mutating func apply(_ effects: [MenuEffect]) -> Bool {
        var isOver = false
        for effect in effects {
            switch effect {
            case .sound(let cue, _), .call(let cue): sounds.append(cue)
            case .fade(let fade): screen.start(fade)
            case .setFlag: break
            case .leave: isOver = true
            }
        }
        return isOver
    }

    // MARK: - Pages

    private mutating func show(_ page: Page) {
        self.page = page
        screen = .black
        frame = 0
        isLeaving = false
    }

    private mutating func showBoot(_ picture: BootPicture) {
        show(.boot(picture))
        screen.start(.reveals, speed: picture.revealSpeed)
    }

    private mutating func showTitle() {
        show(.title(TitleScreen(choices, saves: card.count, hasAutosave: autosave != nil)))
        screen.start(.reveals, speed: Self.titleSpeed)
    }
}
