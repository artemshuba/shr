import SH1TestSupport
import Testing
@testable import SH1Assets
@testable import SH1Game
@testable import SH1Rendering

/// Pixels of PAL SLES-01514 while the names roll. The console shows a picture one step of the clock later.
@Suite(.needsDisc) @MainActor
struct StaffRollPictureTests {
    private struct Checkpoint {
        let clock: Int
        let place: SIMD2<Int>
        let light: Int
    }

    /// The original has 32 levels of every color, and mixes three layers of a letter.
    private static let tolerance = 16
    private static let checkpoints: [Checkpoint] = [
        .init(clock: 900, place: [93, 208], light: 164), .init(clock: 900, place: [411, 210], light: 255),
        .init(clock: 900, place: [216, 217], light: 115), .init(clock: 900, place: [276, 313], light: 213),
        .init(clock: 1500, place: [260, 131], light: 213), .init(clock: 1500, place: [323, 224], light: 180),
        .init(clock: 1500, place: [182, 234], light: 164), .init(clock: 3000, place: [182, 101], light: 213),
        .init(clock: 3000, place: [218, 200], light: 172), .init(clock: 3000, place: [198, 206], light: 131),
    ]

    @Test func namesStandWhereTheConsoleHasThem() throws {
        let roll = try TestDisc.library().staffRoll(), painter = StaffRollPainter(roll)
        var scene = StaffRollScene(roll, ending: roll.endings[1], isWhite: true)
        for point in Self.checkpoints {
            while scene.clock < point.clock {
                _ = scene.tick(raw: 4096 / 120, isPlaying: true, isCovered: false, skips: false)
            }
            let picture = painter.picture(of: scene)
            let start = (point.place.y * picture.width + point.place.x) * 4
            for channel in 0..<3 {
                let light = Int(picture.rgba[start + channel])
                #expect(abs(light - point.light) <= Self.tolerance, "\(point): \(light)")
            }
        }
    }
}
