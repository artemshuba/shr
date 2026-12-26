import SH1Assets
import SH1TestSupport
import Testing
@testable import SH1Game
@testable import SHR

/// The pages of the options that take the place of a menu bar.
@MainActor @Suite(.needsDisc)
struct DeveloperPagesTests {
    private static func session(at start: Location, combat: Bool = false, isDeveloper: Bool = true) async throws
        -> Session
    {
        let session = Session(
            defaults: MemoryDefaults(), isMuted: true, saveFile: .temporary, isDeveloper: isDeveloper)
        session.open(try #require(TestDisc.url), initial: start, combat: combat)
        try await load(session)
        return session
    }

    private static func load(_ session: Session) async throws {
        while session.loading { try await Task.sleep(for: .milliseconds(10)) }
        #expect(session.error == nil)
    }

    private static func run(_ session: Session, _ updates: Int = 30) {
        for _ in 0..<updates { session.game?.tick(seconds: 1 / 60) }
    }

    private static func entries(_ session: Session, on page: HostPage.ID) -> [SettingsPage.Entry] {
        session.settingsPages.first { $0.id == page }?.page.entries ?? []
    }

    @Test(.needsMetal) func onlyDevelopersSeeThem() async throws {
        let session = try await Self.session(at: .boilerRoom, combat: true, isDeveloper: false)
        #expect(session.settingsPages.map(\.id) == [.rebuild, .mods, .graphics])
        #expect(!Self.entries(session, on: .rebuild).contains { $0.title == "Developer" })
    }

    @Test(.needsMetal) func optionsOfAFightLeadToTheNextOne() async throws {
        let session = try await Self.session(at: .boilerRoom, combat: true)
        let first = try #require(session.game)
        Self.run(session)
        session.press(.menu(.options), on: .keyboard)
        session.release(.menu(.options), on: .keyboard)
        Self.run(session)
        #expect(first.showsMenu && first.world.optionsScreen != nil && first.screen?.picture != nil)

        // The rules wait for the next fight.
        session.perform(.choose("difficulty", 2))
        session.perform(.choose("ammunition", 0))
        #expect(first.world.combatStatus?.rules.difficulty == .normal && first.world.combatStatus?.unlimited == false)
        session.perform(.perform("restart"))
        #expect(session.game === first && !first.world.isMenuOpen)
        #expect(first.world.combatStatus?.rules.difficulty == .hard && first.world.combatStatus?.unlimited == false)

        session.perform(.perform("fight \(CombatOpponents.floatstinger.title)"))
        try await Self.load(session)
        let status = try #require(session.game?.world.combatStatus)
        #expect(session.game?.map.location == .roof && status.rules.opponents == .floatstinger)
        #expect(status.rules.difficulty == .hard && !status.unlimited)
    }

    @Test(.needsMetal) func freeCameraEndsWithTheButtonOfThePause() async throws {
        let session = try await Self.session(at: .boilerRoom, combat: true)
        let game = try #require(session.game)
        Self.run(session)
        session.press(.menu(.options), on: .keyboard)
        session.release(.menu(.options), on: .keyboard)
        Self.run(session)
        session.perform(.perform("free camera"))
        Self.run(session, 2)
        #expect(!game.controlling && !game.showsMenu)

        session.press(.pause, on: .keyboard)
        session.release(.pause, on: .keyboard)
        Self.run(session, 2)
        #expect(game.controlling && !session.isPaused)
    }

    @Test(.needsMetal) func placesAreOneChoiceAway() async throws {
        let session = try await Self.session(at: .boilerRoom, combat: true)
        let places = Self.entries(session, on: .locations)
        #expect(places.count == Location.all.count && Set(places.map(\.id)).count == places.count)
        #expect(!Location.all.contains { $0.title == "Map" })
        #expect(places.filter(\.isEnabled).count == places.count)

        session.perform(.perform("location \(Location.nowhere.code)"))
        try await Self.load(session)
        #expect(session.game?.map.location == .nowhere && session.game?.combatStatus == nil)
        let current = Self.entries(session, on: .locations).filter { !$0.isEnabled }
        #expect(current.map(\.title) == ["7-3 Nowhere, last room"])
    }

    @Test(.needsMetal) func gameCanBeLeftForTheMainMenu() async throws {
        let session = try await Self.session(at: .boilerRoom, combat: true, isDeveloper: false)
        #expect(Self.entries(session, on: .rebuild).suffix(2).map(\.title) == ["Load Game", "Main Menu"])
        session.perform(.perform("title"))
        #expect(session.game == nil && session.title != nil)
        #expect(!Self.entries(session, on: .rebuild).contains { $0.title == "Main Menu" })
    }
}
