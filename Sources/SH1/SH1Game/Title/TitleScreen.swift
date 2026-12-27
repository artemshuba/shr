import SH1Assets

/// The main menu: GameState_MainMenu_Update. One tick is one picture of the PAL original.
package struct TitleScreen: Sendable {
    /// `e_MainMenuEntry`, from the top.
    package enum Entry: Int, CaseIterable, Sendable { case load, resume, start, options }

    /// What follows once the picture is black.
    enum Outcome: Equatable, Sendable {
        case load, resume, options
        case start(CombatDifficulty)
        /// Nobody has touched a button for a while. The picture does not fade out for this.
        case movie
    }

    private enum Step: Equatable, Sendable {
        case entries, difficulties
        case leaving(Outcome)
    }

    /// Pictures without a button until a demo loads or the first movie comes back.
    private static let demoTime = 20 * 50, movieTime = 29 * 50

    package private(set) var choices: TitleChoices
    /// What the menu offers, from the top.
    package let entries: [Entry]
    package private(set) var fog: TitleFog
    /// Pictures since the menu has opened.
    package private(set) var frame = 0
    private(set) var effects = [MenuEffect]()
    private(set) var outcome: Outcome?
    /// The demo that loads behind the menu, and starts as soon as it has.
    package private(set) var awaitedDemo: Int?
    private var step = Step.entries
    private var idleFrames = 0

    /// Whether the menu asks how hard the new game shall be.
    package var showsDifficulties: Bool {
        switch step {
        case .difficulties, .leaving(.start): true
        default: false
        }
    }

    /// - Parameters:
    ///   - saves: How many saved games there are.
    ///   - hasAutosave: Whether the game has kept one of its own since it was started.
    ///   - random: What the fog goes on with.
    init(_ choices: TitleChoices, saves: Int, hasAutosave: Bool, random: CombatRandom = CombatRandom()) {
        self.choices = choices
        fog = TitleFog(random: random)
        entries = Entry.allCases.filter { entry in
            switch entry {
            case .load: saves > 0
            case .resume: saves > 0 || hasAutosave
            case .start, .options: true
            }
        }

        if saves > choices.savesSeen && choices.entry != .load { self.choices.entry = .resume }
        self.choices.savesSeen = saves
        if !entries.contains(self.choices.entry) { self.choices.entry = .start }
    }

    mutating func tick(_ pad: MenuPad, screen: BlackScreen) {
        effects = []
        outcome = nil
        switch step {
        case .entries: chooseEntry(pad)
        case .difficulties: chooseDifficulty(pad)
        case .leaving(let next): if screen.isBlack { outcome = next }
        }
        if usesButtons(pad) { awaitedDemo = nil }

        fog.tick()
        frame += 1
        idleFrames = pad.held.isEmpty ? idleFrames + 1 : 0
        if outcome == nil { passTime() }
    }

    /// The demo has loaded, and the menu makes way for it.
    mutating func startDemo() {
        awaitedDemo = nil
        choices.takeIdleTurn()
    }

    /// The demo cannot be played. The next one has to wait as long as this one did.
    mutating func skipDemo() {
        awaitedDemo = nil
        choices.advanceDemo()
        idleFrames = 0
    }

    // MARK: - Steps

    /// GameBoot_InGameStartup for a demo, and the end of GameState_MainMenu_Update for the movie.
    private mutating func passTime() {
        if let demo = choices.nextDemo {
            if case .leaving = step { return }

            if idleFrames > Self.demoTime, awaitedDemo == nil { awaitedDemo = demo }
        } else if idleFrames > Self.movieTime {
            choices.takeIdleTurn()
            outcome = .movie
        }
    }

    /// Whether the menu has a use for a button, which also stops the demo that loads. The others only start the time
    /// over.
    private func usesButtons(_ pad: MenuPad) -> Bool {
        pad.pulsed.contains(.up) || pad.pulsed.contains(.down) || pad.hasClicked(.enter)
            || showsDifficulties && pad.hasClicked(.cancel)
    }

    private mutating func chooseEntry(_ pad: MenuPad) {
        choices.entry = move(from: choices.entry, in: entries, pad)
        guard pad.hasClicked(.enter) else { return }

        switch choices.entry {
        case .load: leave(for: .load, with: .startsGame)
        case .resume: leave(for: .resume, with: .startsGame)
        case .start:
            effects.append(.call(.accepts))
            step = .difficulties
        case .options: leave(for: .options, with: .accepts)
        }
    }

    private mutating func chooseDifficulty(_ pad: MenuPad) {
        choices.difficulty = move(from: choices.difficulty, in: CombatDifficulty.allCases, pad)
        if pad.hasClicked(.enter) {
            leave(for: .start(choices.difficulty), with: .startsGame)
        } else if pad.hasClicked(.cancel) {
            effects.append(.call(.declines))
            step = .entries
        }
    }

    private mutating func leave(for next: Outcome, with sound: StorySounds.Cue) {
        effects += [.fade(.covers), .call(sound)]
        step = .leaving(next)
    }

    /// Up from the first row goes to the last one, and back.
    private mutating func move<Row: Equatable>(from row: Row, in rows: [Row], _ pad: MenuPad) -> Row {
        let way = (pad.pulsed.contains(.down) ? 1 : 0) - (pad.pulsed.contains(.up) ? 1 : 0)
        guard way != 0, let index = rows.firstIndex(of: row) else { return row }

        effects.append(.call(.choice))
        return rows[(index + way + rows.count) % rows.count]
    }
}
