import SH1TestSupport
import SHCore
import simd
import Testing
@testable import SH1Assets
@testable import SH1Game

private func cafeWorld() throws -> World {
    var world = World(map: try TestDisc.map(.cafe), combatAssets: try TestDisc.combatAssets(), isPractice: false)
    world.fadeIn()
    return world
}

/// Everything that a talk shows and plays, second by second.
private struct TalkRecord {
    var voices = [Int]()
    var cues = [StorySounds.Cue]()
    var steps = 0
    var lines = [String]()
    var duration = 0.0
    /// The seconds without a text between two lines of the talk.
    var pauses = [Double]()
}

/// Runs the world until the scene gives control back.
private func watch(_ world: inout World) -> TalkRecord {
    var record = TalkRecord(), silence = 0.0
    for _ in 0..<(120 * 300) where world.activeEvent != nil {
        world.advance(seconds: 1 / 120, controls: [.forward], running: false)
        record.duration += 1 / 120
        if let voice = world.voiceCue { record.voices.append(voice) }
        record.cues += world.sceneSounds.map(\.cue)
        record.steps += world.footsteps.count
        if let line = world.subtitle {
            if record.lines.last != line {
                record.pauses.append(silence)
                record.lines.append(line)
            }
            silence = 0
        } else {
            silence += 1 / 120
        }
    }
    return record
}

// Rows 2 and 3: the movie, and the talk after it.
@Test(.needsDisc)
func cafeTalkRunsToItsEnd() throws {
    var world = try cafeWorld()
    #expect(world.movieFrame == 0 && world.activeEvent?.row == 2)
    for _ in 0..<(120 * 20) where world.movieFrame != nil {
        world.advance(seconds: 1 / 120, controls: [], running: false)
    }
    try #require(world.activeEvent?.row == 3)
    #expect(world.events.flags == [39] && world.blackOpacity == 1 && world.isFramed && world.figures.isEmpty)

    let record = watch(&world)
    // Every line has its voice, in the order of the script, and the shout comes before the line after it.
    #expect(record.voices == Array(0...27) + [43] + Array(28...42))
    #expect(record.lines.count == 44)
    // The slam, her pistol and his, the seat, the way up, the grip and the door.
    #expect(record.cues == [.seat, .rise, .slam, .pistol, .grip, .pistol, .cafeDoor])
    #expect(record.steps > 5)
    #expect((175...185).contains(record.duration), "\(record.duration)")
    // A line shows once the disc has its voice: after 0.72 to 0.76 seconds, and three pictures later if the last voice
    // has to fade first.
    let hasted = zip(record.lines, record.pauses).filter { $1 < 0.7 }.map(\.0)
    #expect(hasted.isEmpty, "\(hasted)")
    #expect(record.pauses.count { $0 < 0.95 } > 35)

    #expect(world.events.flags.isSuperset(of: [39, 40, 49]) && world.figures.isEmpty)
    let player = try #require(world.visiblePlayer)
    let end = SIMD3<Float>(489 / 256, 0, -69136 / 256)
    #expect(simd_distance(player.position, end) < 0.02)
    #expect(!world.isFramed && world.borderOpacity > 0.9)
}

@Test(.needsDisc)
func cafeTalkSkips() throws {
    var world = try cafeWorld()
    world.skipCutscene()
    #expect(world.movieFrame == nil && world.activeEvent?.row == 3)
    for _ in 0..<240 { world.advance(seconds: 1 / 120, controls: [], running: false) }
    #expect(world.blackOpacity == 0 && world.activeEvent != nil)

    world.skipCutscene()
    var stopped = false, darkest = 0.0
    for _ in 0..<240 where world.activeEvent != nil {
        world.advance(seconds: 1 / 120, controls: [], running: false)
        stopped = stopped || world.stopsVoice
        darkest = max(darkest, world.blackOpacity)
    }
    #expect(stopped && darkest == 1 && world.activeEvent == nil && world.events.flags.contains(49))

    for _ in 0..<60 { world.advance(seconds: 1 / 120, controls: [], running: false) }
    #expect(world.blackOpacity == 0)
}

// The debug camera leaves everything as the scene would.
@Test(.needsDisc)
func cafeTalkFinishesForExploration() throws {
    var world = try cafeWorld()
    world.finishForExploration()
    #expect(world.activeEvent == nil && world.events.flags.isSuperset(of: [39, 40, 49]) && world.blackOpacity == 0)
}

@Test(.needsDisc)
func cybilShowsHerPistolWhileSheOffersIt() {
    var cybil = Cybil()
    cybil.change(to: .offersPistol)
    var shown = [Set<Int>]()
    for _ in 0..<(120 * 11) {
        _ = cybil.advance(seconds: 1 / 120)
        if shown.last != cybil.hands { shown.append(cybil.hands) }
    }
    #expect(shown == [[18, 20], [18, 20, 21], [18, 19, 20]])
    cybil.change(to: .givesPistol)
    _ = cybil.advance(seconds: 1 / 120)
    #expect(cybil.hands == [18, 20])
}

@Test
func sceneFigurePlaysOnceAndLoops() {
    var figure = SceneFigure(SceneClip(keys: 10...12, rate: 1, contacts: .init(first: 12, second: 0)))
    // A contact that is always behind the figure sounds at once.
    #expect(figure.advance(seconds: 0.5).hasStepped)
    #expect(!figure.advance(seconds: 1).hasStepped && figure.key == 11 && figure.sample.fraction == 0.5)
    _ = figure.advance(seconds: 5)
    #expect(figure.isOver && figure.key == 12 && figure.advance(seconds: 1).hasStepped)

    figure.play(SceneClip(keys: 0...3, rate: 2, loops: true, blendRate: 10))
    #expect(!figure.isActive && figure.blend.previous?.frame == 12)
    _ = figure.advance(seconds: 0.1)
    #expect(figure.isActive && figure.key == 0)
    _ = figure.advance(seconds: 1.75)
    #expect(figure.sample.frame == 3 && figure.sample.next == 0 && !figure.isOver)
}

@Test
func blackScreenFades() {
    var screen = BlackScreen.black
    #expect(screen.isBlack && screen.opacity == 1)
    screen.start(.reveals)
    screen.advance(raw: 1000)
    #expect(!screen.isClear && !screen.isBlack)
    screen.advance(raw: 366)
    #expect(screen.isClear)
    screen.start(.covers)
    screen.advance(raw: 4096)
    #expect(screen.isBlack)
}

@Test
func sceneTimerJumpsToItsRange() {
    var timer = SceneTimer()
    #expect(!timer.advance(raw: 4096, rate: 4096, over: 5...6) && timer.time == 5 * 4096)
    #expect(!timer.advance(raw: 4096, rate: 4096, over: 5...6) && timer.time == 6 * 4096)
    #expect(timer.advance(raw: 4096, rate: 4096, over: 5...6) && timer.time == 6 * 4096)
}
