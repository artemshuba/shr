import SH1TestSupport
import Testing
@testable import SH1Game

// Gfx_MapMsg_Draw in the European version: 60 characters per second, spaces and line breaks not counted.
@Test func pagesTypeThemselvesOut() {
    var rollout = TextRollout("ab c\nd_e")
    #expect(rollout.length == 1 && !rollout.isComplete)
    rollout.advance(raw: 137)
    #expect(rollout.length == 2)
    // The page counts as complete one character after its last one.
    rollout.advance(raw: 4096 * 5 / 60 - 137 + 1)
    #expect(rollout.length == 5 && !rollout.isComplete)
    rollout.advance(raw: 69)
    #expect(rollout.length == 6 && rollout.isComplete)

    var pressed = TextRollout("abcdef")
    pressed.complete()
    #expect(pressed.isComplete)
    pressed.advance(raw: 1)
    #expect(pressed.isComplete)
}

// A press shows the rest of a voiced line, which still ends with its own time.
@Test(.needsDisc)
func pagesWithVoicesOnlyComplete() throws {
    var world = World(map: try TestDisc.map(.opening))
    func ticks(_ world: inout World, while condition: (World) -> Bool) -> Int {
        var count = 0
        while condition(world), count < 3600 {
            world.advance(seconds: 1 / 120, controls: [], running: false)
            count += 1
        }
        return count
    }

    _ = ticks(&world) { $0.subtitle == nil }
    let line = try #require(world.subtitle)
    #expect(world.subtitleLength == 1)
    var pressed = world
    pressed.interact()
    #expect(pressed.subtitle == line && pressed.subtitleLength > line.utf8.count)
    #expect(ticks(&pressed) { $0.subtitle == line } == ticks(&world) { $0.subtitle == line })
}
