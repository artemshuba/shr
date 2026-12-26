import Carbon.HIToolbox
import Foundation
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Game
@testable import SHR

/// The menus by way of the window, the controller and the file with the saves.
@MainActor private struct MenuHost {
    let session: Session
    var game: LocationSession { get throws { try #require(session.game) } }

    init(_ location: Location = .cafe, saveFile: SaveFile = .temporary) async throws {
        session = Session(defaults: MemoryDefaults(), isMuted: true, saveFile: saveFile)
        session.open(try #require(TestDisc.url), initial: location)
        try await load()
        #expect(session.error == nil)
        try play()
    }

    func load() async throws {
        while session.loading { try await Task.sleep(for: .milliseconds(10)) }
    }

    /// Skips what a map begins with.
    func play() throws {
        for _ in 0..<30 where try game.inCutscene {
            try game.skipCutscene()
            try run(20)
        }
        #expect(try !game.inCutscene)
    }

    func run(_ updates: Int = 40) throws {
        for _ in 0..<updates { try game.tick(seconds: 1 / 60) }
    }

    /// Like the window: the first action that is of use, and every one of them on the way up.
    func key(_ code: Int) throws {
        let actions = KeyBindings.actions(for: UInt16(code))
        let accepted = actions.filter(session.accepts)
        try #require(!accepted.isEmpty)
        session.press(accepted, on: .keyboard)
        try run(2)
        for action in actions { session.release(action, on: .keyboard) }
        try run()
    }

    func pad(_ button: GamepadButton) throws {
        session.gamepad.onChange?(GamepadState(), GamepadState(buttons: [button]))
        try run(2)
        session.gamepad.onChange?(GamepadState(buttons: [button]), GamepadState())
        try run()
    }
}

@MainActor @Test(.needsDisc, .needsMetal)
func keysOpenAndCloseTheInventory() async throws {
    let host = try await MenuHost()
    try host.key(kVK_ANSI_I)
    let game = try host.game, picture = try #require(game.screen?.picture)
    #expect(game.showsMenu && picture.height == (game.preset == .original ? 480 : 960))
    #expect(!host.session.accepts(.pause) && !game.accepts(.attack) && !game.accepts(.skip))

    // Down goes to the exit, and the same button leaves from there.
    try host.key(kVK_DownArrow)
    #expect(game.screen?.picture !== picture)
    try host.key(kVK_Return)
    #expect(!game.showsMenu && game.screen == nil && game.accepts(.attack))
}

@MainActor @Test(.needsDisc, .needsMetal)
func padOpensTheMenus() async throws {
    let host = try await MenuHost()
    let game = try host.game
    try host.pad(.options)
    #expect(game.showsMenu)
    try host.pad(.options)
    #expect(!game.showsMenu)

    // Down to the exit and left to the options, over which the world still waits.
    try host.pad(.options)
    try host.pad(.down)
    try host.pad(.left)
    try host.pad(.south)
    let page = game.world.optionsScreen?.page, height = game.screen?.picture?.height
    #expect(page == .main && height == (game.preset == .original ? 256 : 1024))
    try host.pad(.east)
    let isBack = game.world.optionsScreen == nil && game.world.inventoryScreen != nil
    #expect(isBack && game.showsMenu)
}

@MainActor @Test(.needsDisc, .needsMetal)
func savedGameIsLoadedFromItsFile() async throws {
    let file = SaveFile.temporary
    defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
    #expect(try file.read() == SaveCard())

    // The streets take long to load with the pictures of a mod.
    let school = try #require(Location(code: "1_01"))
    let entrance = try #require(try TestDisc.library().entrance(of: school.name))
    var card = SaveCard()
    card.write(
        SaveRecord(StorySave(visiting: entrance), in: school.name, at: 1), to: .init(file: 0, index: 0))
    try file.write(card)
    #expect(try file.read() == card)

    let host = try await MenuHost(saveFile: file)
    let old = try host.game
    host.session.openSavedGames()
    try host.run()
    #expect(old.showsMenu && !old.world.canOpenSavedGames)
    try host.key(kVK_Return)
    for _ in 0..<20 where host.session.loading == false && host.session.game === old { try host.run(10) }
    try await host.load()
    #expect(try host.game !== old && host.game.map.location == school)
}

/// A file that cannot be read stays as it is.
@MainActor @Test func damagedSavesAreKept() throws {
    let file = SaveFile.temporary
    defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
    try FileManager.default.createDirectory(
        at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let damaged = Data("{".utf8)
    try damaged.write(to: file.url)
    #expect(Session(defaults: MemoryDefaults(), isMuted: true, saveFile: file).error != nil)
    #expect(try Data(contentsOf: file.url) == damaged)
}
