import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game

/// Playing one scene of a map from its start to its end, picture by picture.
extension StoryWalker {
    static let scenePicture = 1.0 / 25
    /// No flag of the game. It starts a scene by itself.
    private static let starter = 1600
    /// Pictures before the scene, between two presses and until it counts as endless.
    private static let pause = 30, pagePictures = 25, longest = 5000

    mutating func wait(pictures: Int) {
        for _ in 0..<pictures { world.advance(seconds: Self.scenePicture, controls: [], running: false) }
    }

    /// Starts the scene of a function as soon as the world goes on.
    ///
    /// - Parameter number: The row of the event table, if the first one with the function is not meant.
    mutating func start(slot: Int, row number: Int? = nil) throws {
        wait(pictures: Self.pause)
        let row = try #require(
            world.visit?.story.events.first { $0.slot == slot && $0.row == number ?? $0.row })
        let event = MapEvent(
            row: row.row, requiredFlag: Self.starter, completeFlag: row.completeFlag,
            transitionFlags: row.transitionFlags, target: row.target, trigger: .tick, activation: .automatic,
            sound: row.sound, song: row.song)
        // A scene that has been seen would not begin.
        let flags = world.events.flags.subtracting([row.completeFlag])
        world.play([event], flags: flags.union([Self.starter]))
    }

    /// Plays the scene to its end, and turns its pages.
    mutating func playScene(watch: (World, Int) -> Void) {
        var hasBegun = false
        for picture in 0..<Self.longest {
            if hasBegun && picture.isMultiple(of: Self.pagePictures) { world.interact() }
            world.advance(seconds: Self.scenePicture, controls: [], running: false)
            if world.script != nil {
                hasBegun = true
                world.events.clearFlag(Self.starter)
            }
            watch(world, picture)
            if hasBegun && world.script == nil { return }
        }
        Issue.record("The scene does not end.")
    }
}
