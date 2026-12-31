import AtomicBase
import Foundation
import Mods
import SH1Assets
import SH1TestSupport
import Testing
@testable import SH1Game
@testable import SH1Rendering
@testable import SHR

/// The texture pack by way of the Mods page.
@MainActor @Suite(.needsDisc)
struct TexturePackSessionTests {
    private static let textures = "mod Enhanced Textures", entry = "texture pack"

    private let files = FileManager.default
    private let home: URL
    private let session: Session

    init() {
        home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        session = Session(
            defaults: MemoryDefaults(), isMuted: true, saveFile: .temporary, modFolder: home.appending(path: "Mods"))
    }

    private func open(at start: Location?) async throws {
        session.open(try #require(TestDisc.url), initial: start)
        try await session.finishLoading()
        #expect(session.error == nil)
    }

    /// Without any pictures, so that nothing looks different.
    private func makePack(format: Int = 1) throws -> URL {
        let pack = home.appending(path: "Pack \(format)")
        try files.createDirectory(at: pack.appending(path: "Streets"), withIntermediateDirectories: true)
        let description = #"{"id": "hd-textures", "format": \#(format), "version": "0.1"}"#
        try Data(description.utf8).write(to: pack.appending(path: "mod.json"))
        return pack
    }

    private func isOn(_ setting: SettingsPage.Entry.ID) throws -> Bool {
        let entry = try #require(session.hostSetting(setting)?.entry)
        return entry.isEnabled && entry.kind == .choice(["Off", "On"], selected: 1)
    }

    /// The mod is on at once, and a bad file afterwards changes nothing.
    @Test(.needsMetal) func packTurnsItsModOn() async throws {
        defer { try? files.removeItem(at: home) }
        try await open(at: nil)
        let before = try #require(session.hostSetting(Self.entry)?.entry)
        #expect(try before.isEnabled && !isOn(Self.textures))

        session.installTexturePack(from: try makePack())
        #expect(session.loading && session.isReadingFiles && !session.accepts(.menu(.enter)))
        try await session.finishLoading()
        let after = try #require(session.hostSetting(Self.entry)?.entry)
        #expect(session.error == nil && !session.isReadingFiles && session.title?.isPaused == false)
        #expect(try isOn(Self.textures) && after.note != before.note)
        // Both menus have two lines for it.
        let font = MenuFont(try TitleAssets(TestDisc.library()).font)
        for note in [before, after].compactMap(\.note) {
            #expect(font.lines(of: note, room: OptionListPainter.noteWidth).count <= OptionListPainter.noteRows)
        }

        session.installTexturePack(from: try makePack(format: 99))
        try await session.finishLoading()
        #expect(try session.error != nil && isOn(Self.textures) && session.texturePack.pack != nil)
    }

    /// The game goes on in the same place, with the same graphics.
    @Test(.needsMetal, arguments: [Location.opening, .cafe, .town, .boilerRoom], [LightingMode.original, .enhanced])
    func gameGoesOnWithThePack(location: Location, lighting: LightingMode) async throws {
        defer { try? files.removeItem(at: home) }
        session.graphics.lighting = lighting
        try await open(at: location)
        let game = try #require(session.game)
        for _ in 0..<90 { game.tick(seconds: 1 / 60) }
        let place = game.world.presentation.camera.position, graphics = game.graphics
        let picture = try await pixels(of: game)

        session.installTexturePack(from: try makePack())
        try await session.finishLoading()
        let now = try #require(session.game)
        #expect(session.error == nil && now === game && !game.isPaused)
        #expect(game.world.presentation.camera.position == place && game.graphics.lighting == graphics.lighting)
        #expect(game.graphics.fog == graphics.fog)
        let isSame = try await pixels(of: game) == picture
        #expect(isSame)
    }

    private func pixels(of game: LocationSession) async throws -> [UInt8] {
        game.render()
        let size = CGSize(width: 320, height: 180)
        return try #require(await game.stage.output.renderImage(size: size, shaderTime: 0)).rgba8Pixels
    }
}
