import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

@Suite(.needsDisc)
struct StaffRollSceneTests {
    /// Q12: a tick of the game.
    private static let tick = 4096 / 120

    private let roll: StaffRoll
    private let ending: StaffRoll.Ending

    init() throws {
        roll = try TestDisc.library().staffRoll()
        // e_GameEnding: the bad one.
        ending = roll.endings[4]
    }

    /// Plays until the scene asks for something.
    private func run(
        _ scene: inout StaffRollScene, isPlaying: Bool, isCovered: Bool = false, seconds: Int
    ) -> [StaffRollScene.Effect] {
        for _ in 0..<(seconds * 120) {
            let effects = scene.tick(raw: Self.tick, isPlaying: isPlaying, isCovered: isCovered, skips: false)
            if !effects.isEmpty { return effects }
        }
        return []
    }

    @Test func namesRollUnderTheSongAndLeaveAfterIt() {
        var scene = StaffRollScene(roll, ending: ending, isWhite: false)
        #expect(run(&scene, isPlaying: true, seconds: 1) == [.stopMusic])
        #expect(!scene.showsNames)
        #expect(run(&scene, isPlaying: true, seconds: 3) == [.reveal])
        #expect(scene.showsNames)

        // The name of the studio waits in the middle until the song is over.
        #expect(run(&scene, isPlaying: true, seconds: 600) == [])
        #expect(scene.studio == -24)
        #expect(run(&scene, isPlaying: false, seconds: 5) == [.cover])
        #expect(run(&scene, isPlaying: false, isCovered: true, seconds: 2) == [.end])
    }

    @Test func aKnownEndingCanBeSkipped() {
        var scene = StaffRollScene(roll, ending: ending, isWhite: true)
        _ = run(&scene, isPlaying: true, seconds: 1)
        _ = run(&scene, isPlaying: true, seconds: 3)
        #expect(scene.studio == nil)
        let effects = scene.tick(raw: Self.tick, isPlaying: true, isCovered: false, skips: true)
        #expect(effects == [.stopSong])
        #expect(run(&scene, isPlaying: false, seconds: 5) == [.cover])
        #expect(scene.studio == -24)
    }

    /// Two lines of the picture go by with every picture.
    @Test func namesComeFromBelow() throws {
        var scene = StaffRollScene(roll, ending: ending, isWhite: false)
        while scene.clock < 200 { _ = scene.tick(raw: Self.tick, isPlaying: true, isCovered: false, skips: false) }
        let first = try #require(scene.lines.first)
        #expect(first.line == 0 && first.top == 240 - 2 * scene.clock)
    }
}
