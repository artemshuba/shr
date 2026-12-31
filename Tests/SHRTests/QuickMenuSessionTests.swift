import Carbon.HIToolbox
import Foundation
import Mods
import SH1Assets
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Game
@testable import SH1Rendering
@testable import SHR

/// The list of all settings by way of the keys and the controller.
@MainActor @Suite(.needsDisc)
struct QuickMenuSessionTests {
    private static func session(at start: Location?, defaults: MemoryDefaults = MemoryDefaults()) async throws
        -> Session
    {
        // Nothing is there, but the menu has the entry for a texture pack.
        let mods = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let session = Session(
            defaults: defaults, isMuted: true, saveFile: .temporary, modFolder: mods, isDeveloper: true)
        session.open(try #require(TestDisc.url), initial: start)
        try await session.finishLoading()
        #expect(session.error == nil)
        return session
    }

    @discardableResult
    private static func press(_ session: Session, _ code: Int, _ text: String? = nil) -> Bool {
        session.pressQuickMenu(UInt16(code), text: text, hasShift: false, isRepeat: false)
    }

    private static func type(_ session: Session, _ text: String) {
        for character in text { press(session, kVK_ANSI_KeypadPlus, String(character)) }
    }

    private static func selection(_ session: Session) -> SettingsPage.Entry? {
        let menu = session.quickMenu?.menu
        return menu?.selected.flatMap { menu?.rows[$0].entry }
    }

    @Test(.needsMetal) func settingIsAWordAway() async throws {
        let defaults = MemoryDefaults(), session = try await Self.session(at: .cafe, defaults: defaults)
        let game = try #require(session.game)
        for _ in 0..<5 { game.tick(seconds: 1 / 60) }
        #expect(!Self.press(session, kVK_ANSI_B, "b") && session.quickMenu == nil)

        // The game waits, and keeps none of the keys.
        #expect(Self.press(session, kVK_ANSI_Grave, "`") && game.isPaused && session.quickMenu?.image != nil)
        #expect(!session.accepts(.pause) && !session.accepts(.menu(.up)))
        Self.type(session, "fog")
        #expect(Self.press(session, kVK_Return))
        #expect(session.graphics.fog == .layered && game.graphics.fog == .layered && session.quickMenu != nil)
        #expect(Self.selection(session)?.kind == .choice(["Original", "Layered", "Off"], selected: 1))
        Self.press(session, kVK_Escape)
        #expect(session.quickMenu == nil && !game.isPaused)

        // It is on top the next time, also after a start of SHR.
        Self.press(session, kVK_ANSI_Grave)
        #expect(session.quickMenu?.menu.selected == 1 && Self.selection(session)?.id == "fog")
        Self.press(session, kVK_ANSI_Grave)
        #expect(session.quickMenu == nil && Session(defaults: defaults, saveFile: .temporary).recentSettings == ["fog"])
    }

    @Test(.needsMetal) func optionsOfTheOriginalChange() async throws {
        let session = try await Self.session(at: .cafe), game = try #require(session.game)
        Self.press(session, kVK_ANSI_Grave)
        for id in session.originalSettings.map(\.entry.id) {
            let old = try #require(session.hostSetting(id)?.entry.kind)
            session.perform(.choose(id, 1))
            session.perform(.choose(id, 0))
            guard case .choice(_, let selected) = try #require(session.hostSetting(id)?.entry.kind) else { continue }

            #expect(selected == 0, "\(id) after \(old)")
        }
        let options = session.options
        #expect(options == game.world.options && options.brightness == 0 && options.musicVolume == 0)
        #expect(options.holdsToAim && !options.isMono && !options.vibrates)
    }

    /// The places are there from the first picture on, and a way out of the game is not kept.
    @Test(.needsMetal) func placeIsAWordAway() async throws {
        let session = try await Self.session(at: nil)
        #expect(session.title != nil && Self.press(session, kVK_ANSI_Grave))
        Self.type(session, "2_0")
        #expect(Self.selection(session)?.title == "2-0 Old Silent Hill")
        Self.press(session, kVK_Return)
        #expect(session.quickMenu == nil && session.loading)
        #expect(!Self.press(session, kVK_ANSI_Grave))
        try await session.finishLoading()
        #expect(session.game?.map.location == .town && session.title == nil && session.game?.isPaused == false)

        Self.press(session, kVK_ANSI_Grave)
        Self.type(session, "main menu")
        Self.press(session, kVK_Return)
        #expect(session.game == nil && session.title != nil && session.quickMenu == nil)
        #expect(session.recentSettings == ["location 2-0"])
    }

    @Test(.needsMetal) func controllerOpensAndSteers() async throws {
        let session = try await Self.session(at: .cafe)
        var state = GamepadState()
        func pad(_ buttons: Set<GamepadButton>) {
            let next = GamepadState(buttons: buttons), last = state
            state = next
            session.gamepad.onChange?(last, next)
        }

        pad([.leftStick])
        #expect(session.quickMenu == nil)
        pad([.leftStick, .rightStick])
        #expect(session.quickMenu != nil && Self.selection(session)?.id == "preset")
        pad([])
        pad([.rightShoulder])
        pad([])
        #expect(Self.selection(session)?.id == "mod \(try #require(EnabledMods.switches.first).id)")
        pad([.leftShoulder])
        pad([.south])
        #expect(session.graphics.preset == .enhanced)
        pad([.south, .east])
        #expect(session.quickMenu == nil)
    }

    /// HD Textures has nothing to show without its pack, so it stays off and says why.
    @Test func texturesNeedTheirPack() throws {
        let files = FileManager.default, mods = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: mods) }
        func textures(format: Int?) throws -> SettingsPage.Entry {
            if let format {
                let pack = mods.appending(path: "Pack")
                try files.createDirectory(at: pack, withIntermediateDirectories: true)
                let description = #"{"id": "hd-textures", "format": \#(format), "version": "0.1"}"#
                try Data(description.utf8).write(to: pack.appending(path: "mod.json"))
            }
            let session = Session(
                defaults: MemoryDefaults(), isMuted: true, saveFile: .temporary, modFolder: mods)
            session.choose(.enhanced)
            return try #require(session.hostSetting("mod Enhanced Textures")?.entry)
        }

        let missing = try textures(format: nil), other = try textures(format: 99), found = try textures(format: 1)
        #expect(!missing.isEnabled && !other.isEnabled && found.isEnabled)
        #expect(Set([missing, other, found].map(\.note)).count == 3)
        #expect(missing.kind == other.kind && missing.kind != found.kind)
    }

    /// Titles and values do not run into each other.
    @Test(.needsMetal) func everyEntryHasRoom() async throws {
        let session = try await Self.session(at: .town)
        let font = MenuFont(try TitleAssets(TestDisc.library()).font), gap = 6
        let entries = session.quickSections.flatMap(\.entries)
        #expect(entries.count > Location.all.count && Set(entries.map(\.id)).count == entries.count)
        for entry in entries {
            let values = if case .choice(let words, _) = entry.kind { words } else { [String]() }
            let width = font.width(of: entry.title) + (values.map { font.width(of: $0) + gap }.max() ?? 0)
            #expect(width <= QuickMenuPainter.entryWidth, "\(entry.title) takes \(width)")
        }

        // Every mod says what it does, below the lists of both menus, also with the reason why it is gray.
        let quick = QuickMenuPainter(font: try TitleAssets(TestDisc.library()).font)
        #expect(EnabledMods.switches.allSatisfy { !$0.summary.isEmpty })
        for note in entries.compactMap(\.note) {
            #expect(quick.noteLines(note).count < QuickMenuPainter.noteRows, "\(note)")
            let lines = font.lines(of: note, room: OptionListPainter.noteWidth).count
            #expect(lines <= OptionListPainter.noteRows, "\(note)")
        }
    }

    @Test func heldDirectionRepeats() {
        var steering = PadSteering()
        let down = GamepadState(leftStick: [0.1, -0.9])
        #expect(steering.update(down, seconds: 0) == .down)
        let early = (0..<4).compactMap { _ in steering.update(down, seconds: 0.1) }
        let later = (0..<10).compactMap { _ in steering.update(down, seconds: 0.1) }
        #expect(early.isEmpty && later.count >= 9 && steering.update(GamepadState(), seconds: 0.1) == nil)
        #expect(steering.update(GamepadState(buttons: [.up]), seconds: 0) == .up)
    }

    /// A keyboard that writes in another alphabet has the letters of the American one.
    @Test func keysWriteLatinLetters() {
        func key(_ code: Int, _ text: String) -> QuickMenuKey? {
            QuickMenuKey(keyCode: UInt16(code), text: text, hasShift: false)
        }
        #expect(key(kVK_ANSI_F, "а") == .type("f") && key(kVK_ANSI_Q, "a") == .type("a"))
        #expect(key(kVK_ANSI_Minus, "_") == .type("-") && key(kVK_F5, "\u{F708}") == nil)
        #expect(QuickMenuKey(keyCode: UInt16(kVK_Tab), text: "\t", hasShift: true) == .previousSection)
    }
}
