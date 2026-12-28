import SH1Assets
import SHCore

/// Everything before the first map: the logos, the first movie, the main menu, the saved games, the options and the movie
/// that a new game begins with. One tick is one picture of the PAL original.
package struct FrontEnd: Sendable {
    /// What the player sees first.
    package enum Beginning: Sendable {
        /// The console has started.
        case logos
        /// The game is over: Game_WarmBoot and GameState_MovieIntro.
        case movie
        /// Game_WarmBoot
        case title
    }

    package enum Page: Sendable {
        case boot(BootPicture)
        case movie(TitleAssets.Movie)
        case title(TitleScreen)
        case saves(SaveScreen)
        case options(OptionsScreen)
    }

    /// What the host has to do.
    package enum Outcome: Sendable, Equatable {
        /// The movie before a new game begins. The host can load the first map in the meantime.
        case prepare(CombatDifficulty)
        /// The movie is over, and the front end with it.
        case newGame(CombatDifficulty)
        /// The picture is black, and the front end is over.
        case load(SaveRecord)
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
    package private(set) var options: GameOptions
    /// What the player has chosen on the pages of the host since the last update.
    package private(set) var settingsRequests = [SettingsRequest]()
    private var settingsPages: [SettingsPage]
    /// The new game that comes after the movie.
    private var upcoming: CombatDifficulty?
    /// Without the menu, whose fog is all that draws random numbers.
    private var restingRandom: CombatRandom
    private let card: SaveCard
    private let autosave: SaveRecord?
    private let skipsLogosAtOnce: Bool
    private var screen = BlackScreen.black
    private var pad = MenuPad()
    private var input = MenuInput()
    private var clock = SimulationClock(hz: hz)
    /// Pictures since the page has opened.
    private var frame = 0
    private var isLeaving = false

    /// GameState_MovieIntro_Update: the player who has seen the ending Good+ gets another one.
    private var firstMovie: TitleAssets.Movie {
        card.seenEndings & GameResult.Ending.goodPlus.rawValue != 0 ? .laterIntro : .intro
    }

    /// Where the random numbers are now. The game goes on with them.
    package var random: CombatRandom { if case .title(let title) = page { title.fog.random } else { restingRandom } }
    package var blackOpacity: Double { screen.opacity }
    /// The demo that the host has to load behind the menu, by the number of its files.
    package var awaitedDemo: Int? { if case .title(let title) = page { title.awaitedDemo } else { nil } }
    /// Nil while no movie is on.
    package var movieFrame: Int? {
        guard case .movie = page else { return nil }

        return frame * StoryMedia.fps / Self.hz
    }

    /// - Parameters:
    ///   - choices: What the player chose in the menu before.
    ///   - autosave: What the game has kept by itself.
    ///   - random: Where the game before has left the random numbers.
    ///   - pages: What the host adds to the options.
    ///   - skipsLogosAtOnce: Whether a button ends the warning or a logo as soon as it goes down. The original reads
    ///     none during the warning, waits until the whole logo is there, and lets it go slowly.
    package init(
        from beginning: Beginning, choices: TitleChoices, card: SaveCard, autosave: SaveRecord?,
        random: CombatRandom = CombatRandom(), options: GameOptions = GameOptions(), pages: [SettingsPage] = [],
        skipsLogosAtOnce: Bool = false
    ) {
        restingRandom = random
        self.options = options
        settingsPages = pages
        self.choices = choices
        self.card = card
        self.autosave = autosave
        self.skipsLogosAtOnce = skipsLogosAtOnce
        page = .boot(.warning)
        switch beginning {
        case .logos: showBoot(.warning)
        case .movie:
            self.choices.advanceDemo()
            show(.movie(firstMovie))
        case .title: restart()
        }
    }

    // MARK: - Input

    package mutating func menuKey(_ button: MenuButton, down: Bool) { input.set(button, down: down) }

    /// A button of the pad has gone down, whatever it does.
    package mutating func padPress(_ button: PadButton) { input.press(button) }

    package mutating func releaseKeys() {
        for button in MenuButton.allCases { input.set(button, down: false) }
    }

    // MARK: - Updates

    package mutating func advance(seconds: Double, controls: Set<Control>, stick: PlayerStick) {
        sounds = []
        outcome = nil
        settingsRequests = []
        input.point(controls, stick: stick)
        for _ in 0..<clock.steps(for: seconds) where outcome == nil { tick() }
    }

    /// The host has changed the options itself, also while their screen is open.
    package mutating func updateOptions(_ options: GameOptions) {
        self.options = options
        guard case .options(var screen) = page else { return }

        screen.update(options)
        page = .options(screen)
    }

    /// The host has other pages now, or other values on them.
    package mutating func updateSettings(_ pages: [SettingsPage]) {
        settingsPages = pages
        guard case .options(var screen) = page else { return }

        screen.update(pages)
        page = .options(screen)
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
        case .movie(.opening): restart()
        case .saves(let saves) where !saves.isBusy: restart()
        case .options: restart()
        default: break
        }
    }

    /// The awaited demo begins, and the front end is over.
    package mutating func startDemo() {
        changeTitle { $0.startDemo() }
    }

    /// The awaited demo cannot be read.
    package mutating func skipDemo() {
        changeTitle { $0.skipDemo() }
    }

    private mutating func changeTitle(_ change: (inout TitleScreen) -> Void) {
        guard case .title(var title) = page else { return }

        change(&title)
        page = .title(title)
        choices = title.choices
    }

    private mutating func tick() {
        pad.update(input.buttons, pressed: input.pressedPad, stick: input.stick)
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
        case .options(var screen):
            screen.tick(pad, screen: self.screen)
            page = .options(screen)
            options = screen.options
            if let request = screen.request { settingsRequests.append(request) }
            if apply(screen.effects) { showTitle() }
        }
        screen.advance(raw: Self.pictureTime)
    }

    /// Any button that is down sends a logo away once it is there.
    private mutating func tick(_ picture: BootPicture) {
        if isLeaving, screen.isBlack {
            if let next = picture.next {
                showBoot(next)
            } else if options.loadsAtOnce {
                // KcetLogoStateStep_FinishAfterFade. Without a save, the list stays on the screen.
                show(.saves(SaveScreen(.load, card: card, loadsAtOnce: true)))
            } else {
                show(.movie(firstMovie))
            }
        } else if skipsLogosAtOnce, !pad.clicked.isEmpty || !pad.clickedPad.isEmpty {
            isLeaving = true
            screen.start(.covers)
        } else if !isLeaving, screen.isClear, picture.readsButtons && !pad.held.isEmpty || frame > picture.length {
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
        case .options: show(.options(OptionsScreen(options, pages: settingsPages, from: .title)))
        case .start(let difficulty):
            upcoming = difficulty
            show(.movie(.opening))
            outcome = .prepare(difficulty)
        case .movie: show(.movie(firstMovie))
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
        restingRandom = random
        self.page = page
        screen = .black
        frame = 0
        isLeaving = false
    }

    private mutating func showBoot(_ picture: BootPicture) {
        show(.boot(picture))
        screen.start(.reveals, speed: picture.revealSpeed)
    }

    /// Game_WarmBoot
    private mutating func restart() {
        choices.advanceDemo()
        showTitle()
    }

    private mutating func showTitle() {
        show(.title(TitleScreen(choices, saves: card.count, hasAutosave: autosave != nil, random: random)))
        screen.start(.reveals, speed: Self.titleSpeed)
    }
}
