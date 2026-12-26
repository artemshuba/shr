import Carbon.HIToolbox
import Foundation
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Game
@testable import SHR

/// The start of the game by way of the window, the controller and the file with the saves.
@MainActor private struct TitleHost {
    let session: Session
    var title: TitleSession {
        get throws {
            // A failed requirement would describe the whole session, which takes minutes.
            let title = session.title
            return try #require(title)
        }
    }

    init(saveFile: SaveFile = .temporary) async throws {
        session = Session(defaults: MemoryDefaults(), isMuted: true, saveFile: saveFile)
        session.open(try #require(TestDisc.url))
        try await load()
        let error = session.error, hasGame = session.game != nil
        #expect(error == nil && !hasGame)
    }

    func load() async throws {
        while session.loading { try await Task.sleep(for: .milliseconds(10)) }
    }

    func run(_ updates: Int = 100) throws {
        for _ in 0..<updates { session.title?.tick(seconds: 1 / 60) }
    }

    func key(_ code: Int) throws {
        let actions = KeyBindings.actions(for: UInt16(code))
        session.press(try #require(actions.first(where: session.accepts)), on: .keyboard)
        try run(2)
        for action in actions { session.release(action, on: .keyboard) }
        try run()
    }

    func pad(_ buttons: Set<GamepadButton>) throws {
        session.gamepad.onChange?(GamepadState(), GamepadState(buttons: buttons))
        try run(2)
        session.gamepad.onChange?(GamepadState(buttons: buttons), GamepadState())
        try run()
    }

    /// Goes through the logos, each of which a button ends, and the first movie.
    func openMenu() async throws {
        for _ in 0..<8 where try title.front.movieFrame == nil { try key(kVK_Return) }
        try await waitForMovie()
        try key(kVK_Space)
        guard case .title = try title.front.page else {
            Issue.record("No main menu after the movie.")
            return
        }
    }

    func waitForMovie() async throws {
        for _ in 0..<500 where try title.movieImage == nil {
            try await Task.sleep(for: .milliseconds(10))
            try run(1)
        }
        let width = try title.movieImage?.width, black = try title.blackOpacity
        #expect(width == MDEC.width && black == 1)
    }
}

@MainActor @Test(.needsDisc, .needsMetal)
func newGameBeginsInTheMainMenu() async throws {
    let host = try await TitleHost()
    let shows = try host.title.picture != nil && !host.title.isWhite, pauses = host.session.accepts(.pause)
    #expect(shows && !pauses)
    try await host.openMenu()
    let hasMovie = try host.title.movieImage != nil, menuBlack = try host.title.blackOpacity
    #expect(!hasMovie && menuBlack == 0)

    // Down to HARD by the controller, and through the movie.
    try host.pad([.south])
    try host.pad([.down])
    try host.pad([.menu])
    try await host.waitForMovie()
    try host.pad([.menu])
    try await host.load()

    let started = host.session.game, hasTitle = host.session.title != nil
    let game = try #require(started), black = game.blackOpacity
    let location = game.map.location, difficulty = game.world.difficulty, isPractice = game.world.isPractice
    #expect(!hasTitle && location == .opening && black == 1 && difficulty == .hard && !isPractice)
    for _ in 0..<120 { game.tick(seconds: 1 / 60) }
    let blackAfter = game.blackOpacity
    #expect(blackAfter == 0)
}

@MainActor @Test(.needsDisc, .needsMetal)
func movieRunsToItsEnd() async throws {
    let host = try await TitleHost()
    for _ in 0..<8 where try host.title.front.movieFrame == nil { try host.key(kVK_Return) }
    try await host.waitForMovie()

    // Five seconds, which the pictures have to keep up with.
    let start = try #require(try host.title.front.movieFrame)
    for _ in 0..<2000 where try host.title.front.movieFrame ?? 0 < start + 75 {
        try host.run(1)
        try await Task.sleep(for: .milliseconds(1))
    }
    let frame = try host.title.front.movieFrame, hasPicture = try host.title.movieImage != nil
    #expect(frame == start + 75 && hasPicture)
}

@MainActor @Test(.needsDisc, .needsMetal)
func deathLeadsToTheMainMenu() async throws {
    let session = Session(defaults: MemoryDefaults(), isMuted: true, saveFile: .temporary)
    let school = try #require(Location(code: "1_01"))
    session.open(try #require(TestDisc.url), initial: school)
    while session.loading { try await Task.sleep(for: .milliseconds(10)) }
    let game = try #require(session.game)

    // The hint has been shown, and the picture is black.
    game.world.isOver = true
    game.world.seenTips = [3]
    for _ in 0..<5 where session.game != nil { game.tick(seconds: 1 / 60) }
    // A failed requirement would describe the whole session, which takes minutes.
    let opened = session.title, hasGame = session.game != nil
    let title = try #require(opened)
    #expect(!hasGame)
    guard case .title(let screen) = title.front.page else {
        Issue.record("No main menu after the end.")
        return
    }
    #expect(screen.entries == [.resume, .start, .options] && screen.choices.entry == .resume)

    // CONTINUE goes back to where Harry has started.
    for _ in 0..<60 { title.tick(seconds: 1 / 60) }
    session.press(.menu(.action), on: .keyboard)
    for _ in 0..<60 where session.title != nil && !session.loading { title.tick(seconds: 1 / 60) }
    while session.loading { try await Task.sleep(for: .milliseconds(10)) }
    let isBack = session.title == nil && session.game?.map.location == school, tips = session.game?.world.seenTips
    #expect(isBack && tips == [3])
}

@MainActor @Test(.needsDisc, .needsMetal)
func savesAreLoadedFromTheMainMenu() async throws {
    let file = SaveFile.temporary
    defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
    let school = try #require(Location(code: "1_01"))
    let entrance = try #require(try TestDisc.library().entrance(of: school.name))
    var card = SaveCard()
    card.write(
        SaveRecord(StorySave(visiting: entrance), in: school.name, at: 1), to: .init(file: 0, index: 0))
    try file.write(card)

    let host = try await TitleHost(saveFile: file)
    try await host.openMenu()
    try host.key(kVK_UpArrow)
    try host.key(kVK_Return)
    guard case .saves = try host.title.front.page else {
        Issue.record("LOAD shows no saves.")
        return
    }

    try host.key(kVK_Return)
    try await host.load()
    let hasTitle = host.session.title != nil, place = host.session.game?.map.location
    #expect(!hasTitle && place == school)
}

@MainActor @Test(.needsDisc, .needsMetal)
func optionsOpenTheSettings() async throws {
    let host = try await TitleHost()
    try await host.openMenu()
    try host.key(kVK_UpArrow)
    try host.key(kVK_Return)
    let isOpen = host.session.showsSettings, isPaused = try host.title.isPaused
    #expect(isOpen && isPaused)
    try host.pad([.east])
    try host.run()
    let isStillOpen = host.session.showsSettings, black = try host.title.blackOpacity
    #expect(!isStillOpen && black == 0)
}

/// MainLoop_ShouldWarmReset
@Test func buttonsLeadBackToTheMainMenu() {
    var held = ResetButtons(), updates = 0
    while updates < 100, !held.update([.options, .menu], seconds: 0.1) { updates += 1 }
    #expect((19...21).contains(updates))

    var pressed = ResetButtons()
    let steps: [Set<GamepadButton>] = [
        [.north, .west], [.menu, .north, .west], [.menu, .north, .west], [.menu, .north, .west, .south],
    ]
    let answers = steps.map { pressed.update($0, seconds: 0.1) }
    #expect(answers == [false, true, false, false])
}
