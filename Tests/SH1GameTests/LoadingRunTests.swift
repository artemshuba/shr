import SHCore
import Testing
import simd
@testable import SH1Game

struct LoadingRunTests {
    /// The key and its share as the running original has them, by the vertical blanks since the start.
    @Test(arguments: [(10, 27, 0.6), (100, 42, 0.0), (115, 44, 0.4), (118, 44, 0.88), (120, 26, 0.2)])
    func keysFollowEachOther(blanks: Int, key: Int, share: Float) {
        var run = LoadingRun()
        for _ in 0..<blanks { run.advance(seconds: 1 / 50) }
        let sample = run.sample, next = key == 44 ? 26 : key + 1
        // A share of almost 1 is the next key.
        let place = Float(sample.frame) + sample.fraction
        #expect(abs(place - Float(key) - share) < 0.01)
        #expect(sample.next == next || abs(sample.fraction - 1) < 0.01)
    }

    @Test func blackGoesAway() {
        var run = LoadingRun()
        #expect(run.blackness == 1 && !run.isLongEnough)
        run.advance(seconds: 0.625)
        #expect(abs(run.blackness - 0.5) < 0.001)
        run.advance(seconds: 0.625)
        #expect(run.blackness == 0 && !run.isLongEnough)
        run.advance(seconds: 1.125)
        #expect(run.isLongEnough)
    }

    /// The camera looks at a place over his feet. PAL stretches the picture, so it is a little below the middle.
    @Test func cameraLooksAtHim() {
        let middle = LoadingRun.place(of: [0, 0.8, 0], height: 0)
        #expect(abs(middle.point.x) < 0.01 && (0...10).contains(middle.point.y) && middle.depth > 2)

        // He faces away from it, so his left hand is on the left.
        let left = LoadingRun.place(of: [-0.3, 0.8, 0], height: 0)
        #expect(left.point.x < -20)
    }
}
