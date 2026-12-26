import Testing
@testable import SH1Game

/// Anim_PlayOnce with a negative rate: it begins at the last key and ends at the first one.
@Test func clipRunsBackward() {
    var figure = SceneFigure(SceneClip(keys: 10...14, rate: 0))
    figure.play(SceneClip(keys: 20...24, rate: -10))
    #expect(figure.key == 24 && !figure.isOver)

    var keys = [Int]()
    for _ in 0..<5 {
        _ = figure.advance(seconds: 0.1)
        keys.append(figure.key)
    }
    #expect(keys == [23, 22, 21, 20, 20])
    #expect(figure.isOver)
}

/// The usual way still ends at the last key.
@Test func clipRunsForward() {
    var figure = SceneFigure(SceneClip(keys: 20...22, rate: 10))
    #expect(figure.key == 20 && !figure.isOver)
    for _ in 0..<2 { _ = figure.advance(seconds: 0.1) }
    #expect(figure.key == 22 && figure.isOver)
}
