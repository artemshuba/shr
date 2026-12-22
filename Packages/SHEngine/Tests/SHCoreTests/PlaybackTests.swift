import Foundation
import Testing
import SHCore

@Test func fractionalPlaybackAndLoop() {
    var cursor = PlaybackCursor(frame: 23)
    let walk = 1...23
    cursor.advance(seconds: 1.0/48, rate: 24, range: walk)
    #expect(cursor.sample(range: walk, smooth: true, loopBlend: true)
            == PoseSample(frame: 23, next: 1, fraction: 0.5))
    #expect(cursor.sample(range: walk, smooth: false, loopBlend: true) == PoseSample(frame: 23))
    #expect(cursor.sample(range: walk, smooth: true, loopBlend: false) == PoseSample(frame: 23))
    cursor.advance(seconds: 1.0/48, rate: 24, range: walk)
    #expect(cursor.sample(range: walk, smooth: true, loopBlend: true) == PoseSample(frame: 1))
}

@Test func sameProgressAtDifferentRefreshRates() {
    for hz in [60, 120, 144] {
        let clip = 248...320
        var cursor = PlaybackCursor(frame: 248)
        for _ in 0..<(hz / 2) {
            cursor.advance(seconds: 1.0 / Double(hz), rate: 7, range: clip)
        }
        let sample = cursor.sample(range: clip, smooth: true, loopBlend: true)
        #expect(sample.frame == 251)
        #expect(sample.next == 252)
        #expect(abs(sample.fraction - 0.5) < 0.00001)
    }
}

@Test func timelineChangesRateAndHoldsTheLastKey() {
    var timeline = Timeline(segments: [
        .init(start: 0, firstFrame: 0, rate: 8),
        .init(start: 1, firstFrame: 8, rate: 4)
    ], lastFrame: 10, duration: 2)
    var finished = timeline.advance(0.5)
    #expect(!finished)
    #expect(timeline.frame == 4)
    finished = timeline.advance(0.75)
    #expect(!finished)
    #expect(timeline.frame == 9)
    finished = timeline.advance(0.5)
    #expect(!finished)
    #expect(timeline.frame == 10)
    finished = timeline.advance(0.5)
    #expect(finished)
    #expect(timeline.frame == 10 && timeline.time == 2)
}
