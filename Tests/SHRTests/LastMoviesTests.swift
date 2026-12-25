import CoreGraphics
import Foundation
import Metal
import SH1TestSupport
import SHCore
import Testing
@testable import SH1Assets
@testable import SH1Game
@testable import SHR

/// The ends of the fights in MAP7_S03 are the only places where a movie follows another one at once.
@MainActor private struct NowhereHost {
    let session: Session
    var game: LocationSession { get throws { try #require(session.game) } }

    init(_ opponents: CombatOpponents = .monsterIncubator) async throws {
        session = Session(defaults: MemoryDefaults(), isMuted: true, saveFile: .temporary)
        session.open(
            try #require(TestDisc.url), initial: .nowhere, combat: true,
            rules: CombatRules(opponents: opponents))
        while session.loading { try await Task.sleep(for: .milliseconds(10)) }
        #expect(session.error == nil)
    }

    /// Takes all of its health from the boss, and goes on to the first picture of a movie.
    func beat() async throws -> CGImage {
        let game = try game
        for _ in 0..<(60 * 60) where !game.inCutscene {
            game.world.encounter?.scene.direct(MonsterIncubator.self) { $0.hit(300 * 4096) }
            game.world.encounter?.scene.direct(Incubus.self) { $0.hit(600 * 4096) }
            game.tick(seconds: 1 / 60)
        }
        return try await reachMovie()
    }

    /// Goes on to the first picture of the next movie.
    func reachMovie() async throws -> CGImage {
        let game = try game
        for _ in 0..<(60 * 120) where game.world.movieFrame == nil { game.tick(seconds: 1 / 60) }
        #expect(game.world.movieFrame == 0)
        return try await picture()
    }

    /// The picture of a movie, which may still be on its way.
    func picture() async throws -> CGImage {
        let game = try game
        for _ in 0..<1000 where game.movieImage == nil {
            game.tick(seconds: 1 / 60)
            try await Task.sleep(for: .milliseconds(5))
        }
        return try #require(game.movieImage)
    }
}

@MainActor @Test(.needsDisc, .enabled(if: MTLCreateSystemDefaultDevice() != nil))
func moviesFollowOneAnother() async throws {
    let host = try await NowhereHost(), game = try host.game
    let first = try await host.beat()
    #expect(game.world.movieNumber == 0 && first.width == 320)

    game.skipCutscene()
    game.tick(seconds: 1 / 60)
    #expect(game.world.movieNumber == LastMovie.ending.rawValue && game.movieImage !== first)
    let last = try await host.picture()
    #expect(last !== first && last.width == 320 && game.inCutscene)

    game.skipCutscene()
    for _ in 0..<120 { game.tick(seconds: 1 / 60) }
    #expect(game.movieImage == nil && !game.inCutscene && game.blackOpacity == 0)

    // The first movie is there again in a new fight.
    game.reset()
    _ = try await host.beat()
    #expect(game.world.movieNumber == 0)

    // So it is after a restart in the middle of a movie.
    game.reset()
    game.tick(seconds: 1 / 60)
    #expect(game.movieImage == nil && !game.inCutscene)
    _ = try await host.beat()
}

/// Three movies follow the scenes after the fight with the Incubus, the last two one after the other.
@MainActor @Test(.needsDisc, .enabled(if: MTLCreateSystemDefaultDevice() != nil))
func incubusHasThreeMovies() async throws {
    let host = try await NowhereHost(.incubus), game = try host.game
    var pictures = [try await host.beat()]
    #expect(game.world.movieNumber == LastMovie.ruin.rawValue)
    game.skipCutscene()
    game.tick(seconds: 1 / 60)
    #expect(game.world.movieFrame == nil && game.inCutscene)

    pictures.append(try await host.reachMovie())
    #expect(game.world.movieNumber == LastMovie.escape.rawValue)
    game.skipCutscene()
    game.tick(seconds: 1 / 60)
    #expect(game.world.movieNumber == LastMovie.ending.rawValue && game.movieImage !== pictures[1])
    pictures.append(try await host.picture())
    #expect(pictures.allSatisfy { $0.width == 320 } && pictures[0] !== pictures[1] && pictures[1] !== pictures[2])

    game.skipCutscene()
    for _ in 0..<120 { game.tick(seconds: 1 / 60) }
    #expect(game.movieImage == nil && !game.inCutscene && game.blackOpacity == 0)
}
